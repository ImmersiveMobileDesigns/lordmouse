import AppKit
import Carbon.HIToolbox
import Combine
import LordMouseCore
import ServiceManagement
import SwiftUI
import UserNotifications

struct Line: Identifiable {
    let id = UUID(), outcome: Outcome; let text: String, icon: String, color: Color, spoken: String
    var needsAI = false      // not understood, because there's no AI
    init(_ o: Outcome) {
        outcome = o; text = o.message
        switch o {
        case .worked: (icon, color, spoken) = ("checkmark.circle.fill", .green, String(localized: "Done"))
        case .nothingChanged: (icon, color, spoken) = ("questionmark.circle.fill", .orange, String(localized: "Not sure"))
        case .failed: (icon, color, spoken) = ("xmark.circle.fill", .red, String(localized: "Didn’t work"))
        case .answer: (icon, color, spoken) = ("text.bubble.fill", .accentColor, String(localized: "Answer"))
        }
    }
}

@MainActor final class Model: ObservableObject {
    enum Phase: Equatable {
        case typing, listening, working, finished, asking(Engine.Question)
        static func == (a: Phase, b: Phase) -> Bool {
            switch (a, b) { case (.typing, .typing), (.listening, .listening), (.working, .working), (.finished, .finished), (.asking, .asking): true; default: false }
        }
    }
    @Published var phase: Phase = .typing { didSet { quietWake(); phoneSync() } }
    @Published var text = ""
    @Published var level: Float = 0
    @Published var lines: [Line] = [] { didSet { phoneSync() } }
    @Published var current = "" { didSet { phoneSync() } }
    @Published var appName = "this app"
    @Published var practice = UserDefaults.standard.bool(forKey: "practice") { didSet { UserDefaults.standard.set(practice, forKey: "practice") } }
    /// The request that is running, for what the panel shows. What it may do goes by its own copy: `Run.current`.
    @Published fileprivate(set) var run: Run?
    /// Guide Mode, or a request that asked only to be shown.
    private var guides: Bool { practice || Run.current.shows }
    /// Something else was asked while a task runs: the panel says why that didn't start.
    @Published var stillBusy = false
    // What was asked lately and how it ended, so the next request can go on from it.
    /// A workflow waits for what goes in its next blank: from the person here, or from the phone that started it.
    private struct Filling { var call: Workflows.Call, phone: String?, unchecked: Bool, free: Bool, at = Date() }
    private var filling: Filling?
    private var recent = Recent(), inWorkflow = false, usedCloud = false, fixAI = false, noAI = false, wentTo: pid_t = 0
    /// The panel stays open under a result: what is asked there goes on from it.
    @Published var thread = false
    /// LordMouse asked something and waits for the answer.
    @Published var waiting = false
    /// A next step the last answer offered: the button's words, and the request it stands for.
    @Published var offer: (label: String, request: String)?
    /// What "undo that" would take back now, when LordMouse is sure it can, and which request did it.
    @Published var undo: (run: UUID, what: String)? { didSet { phoneSync() } }
    /// The request whose result is on screen.
    @Published private(set) var lastRun: UUID?
    var canTakeBack: Bool { phase == .finished && undo != nil && undo?.run == lastRun }
    /// The window it is about, when its name says more than the app's.
    @Published var windowName = ""
    /// Counts the times the person turned to the reply box, so the view puts the cursor in it.
    @Published var replies = 0
    /// This request only shows where: Guide Mode, or "how do I…".
    var showing: Bool {
        // Guide Mode turned on or off in the middle of a task is for the next one.
        guard let run, job != nil else { return practice }
        return run.guide || run.shows
    }
    var canTalk: Bool { canHear && hasSpeech && hasMicrophone && !talking }
    private let pointer = Pointer()
    private var marksOff: Task<Void, Never>?
    // A conversation: one ear stays open the whole time, also while LordMouse works or talks.
    private var ear: Task<Void, Never>?, partial = "", patience = Talk.Patience(), unclear = false
    /// What the last spoken request was heard as, shown above its answer.
    @Published var said = ""
    /// The microphone gave nothing, or hardly anything: the result has a button to Sound settings.
    @Published var checkSound = false
    /// Their words come through, but only just.
    @Published var tooQuiet = false
    /// A yes was heard, but not one that is enough to go ahead with something risky: what to do instead.
    @Published var yesHint: Talk.Hint?
    /// In a conversation the panel is only a strip in the corner, until there is something to read or answer.
    @Published var small = false
    private var shrinking: Task<Void, Never>?, unfolding: Task<Void, Never>?
    var strip: Bool { talking && small && !paused && !steering && [.listening, .working, .finished].contains(phase) }
    @Published var canControl = false
    @Published var canHear = false { didSet { if canHear != oldValue { wakeAgain() } } }
    @Published var hasMicrophone = true
    @Published var hasSpeech = false { didSet { if hasSpeech != oldValue { wakeAgain() } } }
    /// The person held the keys to talk, but voice isn't turned on. The bar says so, and offers it.
    @Published var voiceOff = false
    @Published var modelProblem: Brain.NotReady?
    /// Live voice is on: see `LiveVoice`. Nothing else starts until it is over.
    @Published private(set) var inLive = false { didSet { quietWake() } }
    private(set) lazy var live = LiveVoice(self)
    @Published var talking = false { didSet { quietWake() } }      // conversation mode: listen, act, answer, listen again
    @Published var minutesToAnswer = 1   // for the question on screen
    @Published var asker: String?        // "Claude Code" when another agent asked
    @Published var paused = false        // the person is using the Mac, or said "wait"
    /// Heard in a conversation, and maybe not for LordMouse. `asks`: a spoken yes settles it too, and not only the button.
    /// `afterStop`: said right after a stop, so it may be something to do instead.
    struct Doubt: Equatable {
        let text: String; var how: Talk.Wonder, afterStop = false, id = UUID(), at = Date()
        /// When it asked for the first time, if this isn't that.
        var first: Date?
        var asks: Bool { how != .leaves }
        var note: String {
            switch how {
            case .leaves: String(localized: "I left that alone.")
            case .asks: afterStop ? String(localized: "Do that instead? Say yes or no.") : String(localized: "Was that for me? Say yes or no.")
            case .byName: String(localized: "Was that for me? Say “\(Wake.byName), yes”.", comment: "While people talk to each other. The name is what LordMouse listens to.")
            case .again: String(localized: "I’m not sure I heard a yes. Say it again.")
            }
        }
        /// What it asks out loud. There is no yes and no "no" in it: the microphone may hear it, and LordMouse doesn't answer itself.
        /// While others talk it only shows: the yes to that takes its name, and it doesn't talk into what they say.
        var aloud: String? {
            switch how {
            case .asks: afterStop ? String(localized: "Is that what you want instead?", comment: "Said out loud. No word in it may mean yes, no or stop.") : String(localized: "Was that for me?", comment: "Said out loud. No word in it may mean yes, no or stop.")
            case .again: String(localized: "Please say that again.", comment: "Said out loud. No word in it may mean yes, no or stop.")
            case .leaves, .byName: nil
            }
        }
    }
    @Published var doubt: Doubt?
    /// Which question it is just asking out loud, what it last asked so, and until when. When they began to say the phrase that is being looked at.
    private var askingAloud: UUID?, askedWords = "", askedAloud: Date?, phraseFrom = Date.distantPast
    private var asksAloud: Bool { askingAloud != nil }
    /// How much is still to be read out of what tasks came to.
    private var toTell = 0
    /// The keys are up, and what was said with them held is being worked out.
    private var ending = false
    /// What of it waits for the end of that question, and of the answer.
    private var untold = ""
    /// When something was last for LordMouse, whether people talk to each other, and when a task was last told to stop.
    private var attention = Attention()
    /// Asked for while a task ran or was stopping, and to be done once that has stopped.
    private var instead: (text: String, spoken: Bool)?
    /// The task only waits to hear whether "Wait, the other one" was for LordMouse.
    private var heldForDoubt = false
    /// Until when at most.
    private var holdUntil = Date.distantFuture
    /// When that question last went without a yes, and what they last said yes to: a "no" or "never mind" just after is still about that.
    private var settled: Date?, taken: (text: String, at: Date)?
    /// Other requests they said yes to while a task runs. That one is finished first, whatever comes of it. Only a stop takes them away.
    @Published var upNext: [String] = []
    /// What the task before this one came to: it stays on the panel.
    private var earlier: [Line] = []
    /// What is still being read out about it.
    private var telling: Task<Void, Never>?
    /// Its panel was put away while it was still stopping: nothing more is shown of it.
    private var leaving = false
    /// The screen is locked, or somebody else is using the Mac.
    private var away = false
    private var askedAt = Date.distantPast, spokeAt = Date.distantPast, pausedAt = Date.distantPast, unclearAt = Date.distantPast, wasSurely = false
    /// The task was told to stop and still needs a moment to end.
    var stopping: Bool { job?.isCancelled == true }
    /// What was left when LordMouse closed in the middle of it, and whether that is being carried on now.
    private(set) var left = LeftTasks()
    private var carryingOn: Unfinished?, unfinished: Unfinished?
    /// Several steps are done one by one, see `oneByOne`.
    private var inSteps = false
    /// The one that was picked, in the menu or with the button, and the steps of it that were done before.
    private var chosen: Unfinished?, stepsBefore: [String] = []
    /// The person said no to the last thing it asked.
    private var saidNo = false
    /// It was asked for by name, maybe from across the room: then the panel goes by itself again. Nothing on it was touched since.
    private var byName = false
    /// The shortcut, held in a conversation: what is said meanwhile is surely for LordMouse, whatever else can be heard.
    private struct Press {
        /// Shorter than this is a tap.
        static let short: TimeInterval = 0.25
        let at = Date(), spoke: Bool
        /// The phrase that is heard now is what they say with it held. `up`: when they let go. `gone`: Esc, so nothing of it counts.
        var began = false, up: Date?, gone = false
        var isHold: Bool { (up ?? Date()).timeIntervalSince(at) >= Self.short }
    }
    private var press: Press?, turning = false
    /// People let go of the keys on their last word, so it listens on for a moment. Pressed again by then, it is one and the same.
    private static let tail: TimeInterval = 0.25
    private var presses = 0, findingMicrophone = false, lostEar: Said?
    @Published var thinking = false      // the AI is deciding, rather than doing something
    @Published var reading = false       // a result is being read out loud, as its loudspeaker was pressed
    @Published var steering = false      // typing a change of plan mid-task
    @Published var steer = ""
    @Published var heard = ""            // words spoken mid-task while holding the shortcut
    @Published var queued: [String] = [] // for on-device runs: what to do after this
    @Published var shortcutTitle = Shortcut.current.title

    static var quiet = false            // debug self-test: never take the keyboard
    let engine = Engine(), voice = Voice(), ring = Ring(), bridge = Bridge()
    let mouth = Mouth()
    fileprivate(set) lazy var panel = FloatingPanel(PanelView(m: self))
    lazy var guide = SetupModel()
    let check = PressCheck()
    let voiceSetup = VoiceSetup()
    private(set) var setup: NSWindow?, settings: NSWindow?, history: NSWindow?
    private var looking: Task<Void, Never>?
    private var agent: Agent?, agentFor = ""
    private var visitors = Visitors()
    private var escape: HotKey?
    var target: pid_t = 0
    fileprivate(set) var job: Task<[Outcome], Never>?      // the tests at the end of this file run a pretend one
    private var hiding: Task<Void, Never>?
    private var reply: CheckedContinuation<Bool, Never>?, asking = false, calming: Task<Void, Never>?
    private var pressedAt = Date.distantPast, held = false
    private var starting: Task<Void, Never>? { didSet { starts += 1 } }
    /// Tells one start of listening from the next: pressed again while it is still being made ready, it is the same one.
    private var starts = 0
    private var running: Agent?
    private let touch = TouchWatch()
    private let beside = Beside()
    private var arrowSet: AnyCancellable?, keysHere: Any?
    private func showArrows() { beside.say(besideLabel, rests: Self.arrowRests); ring.arrow.say(arrowLabel) }
    private var watching: AnyCancellable?
    private var pausedBy: String?, resuming: Task<Void, Never>?
    private var midHeld = false, midTyping = false, midStart: Task<Void, Never>?, midFrom = Date.distantPast
    @Published private var midListening = false { didSet { quietWake() } }
    let wake = Wake()
    let relay = Relay()
    @Published var phoneLink = Relay.Link.off
    private var phoneSeen = Date.distantPast, phoneSyncing: Task<Void, Never>?, questionID = PhoneTalk.firstQuestion()
    private(set) lazy var door = PhoneDoor(self)
    /// The phone that waits to be let in, until the question about it can be seen.
    @Published var phoneWaits: String?
    /// The line for AI agents couldn't be opened.
    @Published private(set) var agentsProblem = false
    static var wakeOn: Bool { get { UserDefaults.standard.bool(forKey: "wake.on") } set { UserDefaults.standard.set(newValue, forKey: "wake.on") } }
    private var timeout: Task<Void, Never>?
    // For history: how the request came, what it did, which AI.
    var via = "typed"
    private(set) var trail: [String] = []
    private var lastRequest = "", request = "", usedAI = "This Mac", lastPid: pid_t = 0, lastDone = Date.distantPast
    @Published var sendingTo: Cloud.Provider?
    @Published var area: PickedArea?      // the part of the screen the person pointed at
    private var areaIn: Area?             // the same, with the words in it
    @Published var watches: [Watching] = []
    let badges = Badges(), areas = AreaPicker(), drawings = Marks()
    private var lastFrame = CGRect.zero
    struct Watching: Identifiable { let id = UUID(); let what: String, app: String, forAgent: Bool; var task: Task<Void, Never>? }
    static var panelWidth: CGFloat { [440, 520, 680][min(max(UserDefaults.standard.integer(forKey: "panel.size"), 0), 2)] }
    static let stripWidth: CGFloat = 400
    private var placing = false
    /// Where the panel's lower left corner belongs. It is only elsewhere while the panel is too high or too wide for that place.
    private var seat: CGPoint?
    /// How high the panel may get on this screen.
    @Published private(set) var highest: CGFloat = 700
    /// The question is about something another app's window is over.
    @Published var behind = false
    private var hiddenApp: pid_t?
    /// Opens LordMouse's menu at a point in a view: the one in the menu bar.
    var popMenu: (NSPoint, NSView) -> Void = { _, _ in }

    init() {
        engine.onStep = { s, keep in Task { @MainActor in self.doing(s, keep) } }
        engine.onTarget = { f in let pid = self.engine.at; Task { @MainActor in self.mark(f, in: pid, caption: Run.current.guide ? String(localized: "Here: \(self.current)") : nil) } }
        engine.aside = { hide in await self.stepAside(hide) }
        Hands.aside = { hide in await self.stepAside(hide) }
        Hands.ownPanelAt = { p in await self.inTheWay(p) }
        Finder_.showOwn = { [unowned self] page in showSettings(tab: page) }
        // LordMouse's pointer comes out of the bar, or from the person's own pointer while the bar is closed.
        // Both arrows are one to the person: the small one steps aside while the big one flies.
        beside.busy = { [unowned self] in ring.arrow.showing }
        watching = objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in MainActor.assumeIsolated { if let self { self.showArrows() } } }
        arrowSet = NotificationCenter.default.publisher(for: .arrowChanged).receive(on: DispatchQueue.main).sink { [weak self] _ in MainActor.assumeIsolated { self?.showArrows() } }
        DispatchQueue.main.async { MainActor.assumeIsolated { self.showArrows() } }
        ring.arrow.home = { self.beside.tip ?? (self.panel.isVisible ? CGPoint(x: self.panel.frame.midX, y: self.panel.frame.midY) : NSEvent.mouseLocation) }
        engine.onNumbers = { cs in Task { @MainActor in self.badges.show(cs) } }
        engine.onDraw = { d in await self.draw(d) }
        drawings.avoid = { self.panel.isVisible && (self.panel.alphaValue > 0 || Unseen.on) ? Ring.cocoa(self.panel.frame) : self.live.sign.flatMap { Ring.cocoa($0.frame) } }      // it turns either way round
        drawings.makeRoom = { self.makeRoom($0) }
        engine.onWatch = { what, pid in Task { @MainActor in self.watch(what, pid) } }
        engine.onRecall = { q in Task { @MainActor in self.showRecall(q) } }
        engine.confirm = { q in await self.ask(q, in: self.engine.at) }
        keysHere = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in PersonTyping.isForLordMouse(); return e }
        if !Unseen.on { engine.quick = { [quick] q, said, pid in await quick.run(q, said: said, pid: pid, lasting: false).map { ($0.outcome, $0.pid) } } }
        quick.confirm = { q in await self.ask(q) }
        quick.covers = { p in await self.covers(p) }
        quick.listens = { await self.usesMicrophone }
        quick.onHold = { keys in Task { @MainActor in self.holding(keys) } }
        voice.onLost = { Task { @MainActor in self.lostMicrophone() } }
        voice.onText = { t in Task { @MainActor in
            if self.talking { self.partial = t } else if self.phase == .listening { self.text = t } else if self.midListening { self.heard = t }
            let quiet = Talk.speaksQuietly(t, peak: self.voice.peak) && (self.press != nil || !self.talking && (self.phase == .listening || self.midListening))
            if quiet != self.tooQuiet { self.tooQuiet = quiet }
        } }
        touch.onTouch = { [unowned self] in self.touched() }
        NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.shortcutTitle = Shortcut.working.title } }
        NotificationCenter.default.addObserver(forName: .phonesChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.stopForGonePhones() } }
        Power.failed = { why in Task { @MainActor in
            let n = UNMutableNotificationContent(); n.title = "LordMouse"
            n.body = String(localized: "macOS didn’t do that. You can do it from the Apple menu, or allow LordMouse under System Settings > Privacy & Security > Automation.")
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "power", content: n, trigger: nil))
        } }
        voice.onLevel = { l in Task { @MainActor in self.level = l } }
        wake.onWake = { rest, sure, began in Task { @MainActor in self.hearsEnglish = await Voice.listeningFor() == "en"; self.woke(rest, sure: sure, from: began) } }
        wake.onStop = { began in Task { @MainActor in self.toldToStop(began) } }
        wake.onOther = { heard in Task { @MainActor in self.heardAnotherName(heard) } }
        mouth.onSpeaking = { [weak self] _ in self?.quietWake() }
    }

    // MARK: shortcut — tap to type, hold to talk
    /// The keys went down while what was said before was still being written down. Letting go, however soon, isn't the tap that stops what came of it.
    private var handedOn = false
    func shortcut(down: Bool) {
        // The person is choosing new keys and pressed the old ones: they keep them.
        if let r = KeyRecorder.waiting { if down { r.stop() }; return }
        noticeKeys(down)
        if inLive { if down { live.end() }; return }
        if down { handedOn = false }
        // Whatever it was saying, it falls silent at once. Its own voice would be written down as theirs.
        let spoke = mouth.speaking
        if down { fallSilent(); byName = false }
        if talking { if !down { held = false }; pressed(down, spoke: spoke); return }
        if case .asking = phase, panel.isVisible, isOwnTask { if !down, held { held = false } else { midTask(down: down) }; return }
        // What they said it to may have ended while they held the keys.
        if !down, midHeld { midTask(down: false); return }
        // Pressed again on their last word.
        if down, phase == .listening, !held, starting != nil { held = true; presses += 1; return }
        if phase == .working, job != nil {
            if !down, held { held = false; return }      // pressed before this task began: letting go isn't the tap that stops it
            midTask(down: down); return
        }
        if down {
            if case .asking = phase, panel.isVisible { return }
            guard mayStart() else { return }
            refresh()      // the bar opens without the permission too: opening things works, see submit()
            // Under a result, the shortcut goes on from it: a tap turns to the box, holding it says the next thing.
            let goesOn = phase == .finished && thread && panel.isVisible
            guard !panel.isVisible || !(phase == .typing || (goesOn && panel.isKeyWindow)) else { close(); return }
            if goesOn { hiding?.cancel(); retarget() } else { begin() }
            pressedAt = Date(); held = true; voiceOff = false; presses += 1
            let press = presses
            starting = Task {
                let mine = starts
                await ear?.value
                await listenEarly { self.held }
                guard press == presses else { return }
                guard held, mayStart() else { if !talking { await voice.cancel() }; return }
                guard canHear, hasSpeech else { sayVoiceIsOff(); return }
                text = ""; phase = .listening; ending = false; show(keys: false)
                do { try await voice.begin(hints: hints(), keeps: OwnKey.inUse != nil); if held, mine == starts { try voice.startMicrophone() } }
                catch { if mine == starts { await voice.cancel(); finish([.failed(error)]) } }
            }
        } else if held {
            held = false
            let press = presses, up = Date()
            Task {
                await starting?.value
                guard turn.allows(.person) else { return }      // an agent or a schedule began meanwhile
                guard phase == .listening else { if phase != .finished { show(keys: true) } else if thread { turnToReply() }; return }
                await Self.waitOut(up)
                guard press == presses, phase == .listening else { return }      // pressed again, or Esc
                ending = true
                let here = (try? await voice.finish()) ?? ""
                guard phase == .listening else { return }
                level = 0; tooQuiet = false
                hearsEnglish = await voice.heardIn() == "en"
                // Pressed again meanwhile, it no longer waits, and what this Mac heard is done. `starting` still stands until here, so that such a press begins nothing.
                let theirs = await wordsFromOwnKey(since: pressedAt) { [self] in press == presses && phase == .listening }
                starting = nil
                guard phase == .listening else { return }      // Esc
                // Pressed again by now, and nothing came of what was said before: it begins anew for what they say next.
                @MainActor func again() { if held, job == nil, !talking { held = false; shortcut(down: true) } }
                let whole = theirs ?? here, trouble = theirs == nil ? trouble(here) : nil, said = mended(Self.unnamed(whole))
                if Preferences.keepsListening, trouble != .dead {
                    listenOn(trouble == nil ? said : "", but: trouble)
                    // Pressed again by now, and still held: what they say goes on from here.
                    if held { held = false; if talking { handedOn = true; pressed(true, spoke: false) } }
                    return
                }
                if Wake.closesIt(whole) { closeAsAsked(); again(); return }
                if !said.isEmpty, asksForNothing(said), !aboutASong(said) { close(); again(); return }
                if let trouble { say(trouble); again(); return }
                text = asksForNothing(said) ? songWords(said) : said; Usage.count(.spoken); via = "spoken"; self.said = said; submit()
                if held, phase == .working, job != nil { held = false; handedOn = true; midTask(down: true) } else { again() }
            }
        }
    }

    // MARK: "Hey LordMouse" (off unless turned on)

    func updateWake() {
        if Self.wakeOn, canHear, hasSpeech { do { try startWake(false) } catch { Self.wakeOn = false } } else { wake.stop() }
        quietWake()
        if Self.wakeOn { Task { hearsEnglish = await Voice.listeningFor() == "en" } }
    }
    /// LordMouse only knows a moment after it opens that it may listen. If the person had turned the phrase on, it goes on then.
    /// Their choice stays as it was when there is no microphone yet, such as headphones that connect later.
    private func wakeAgain() {
        guard Self.wakeOn else { return }
        if canHear, hasSpeech { try? startWake(true) } else { wake.stop() }
        quietWake()
    }
    /// Tests put their own here, and never turn on a microphone.
    lazy var startWake: (_ waits: Bool) throws -> Void = { [wake] in if !Unseen.on { try wake.start(waits: $0) } }
    /// Not while LordMouse listens or speaks itself, nor on the lock screen, where anybody could be talking to it.
    func quietWake() { wake.pause(phase == .listening || talking || inLive || midListening || mouth.speaking || away) }

    /// `sure`: how sure the recogniser was, 0 when it doesn't tell. `from`: when they began to say it.
    func woke(_ rest: String, sure: Float = 0, from: Date = Date()) {
        if isTryingName { nameWorked(); return }
        if away { return }
        var r = mended(rest.trimmingCharacters(in: .whitespacesAndNewlines))
        fallSilent()
        if Wake.closesIt(r) { closeAsAsked(); return }
        if job != nil, phase == .working || stopping {
            if r.isEmpty { current = String(localized: "Say “\(Wake.phrase), stop”, or what to change.") } else { change(r, sure: sure, from: from) }
            return
        }
        if case .asking(let q) = phase {               // "Hey LordMouse, yes" answers a question it asked
            if job != nil, askedAfterStop(r) != nil { change(r, sure: sure, from: from); return }
            settle(reply(r, q, sure: sure, own: false, surely: true, from: from), r, from)
            return
        }
        // "Stop", to a task that was done before the word was out: what it says stays there to read.
        if phase == .finished, !waiting, Talk.holdsBack(r), from < lastDone || Date().timeIntervalSince(lastDone) < 2 { mouth.stop(); return }
        guard !typed, mayStart(.outside), refresh() else { return }      // words begun in the bar stay
        // "Hey LordMouse, stop" with nothing under way is about the song that plays, and else asks for nothing. The same for "thank you".
        if !r.isEmpty, asksForNothing(r) {
            guard aboutASong(r) else { mouth.stop(); close(); return }
            r = songWords(r)
        } else if waiting, phase == .finished, [.leave, .end].contains(Talk.route(.idle, r, speaking: "", own: false, sure: 1, question: "")) { mouth.stop(); close(); return }
        Usage.count(.spoken)
        if r.isEmpty { startTalking(aloud: true); return }
        if phase == .finished, thread { retarget() } else { begin() }
        text = waiting ? r : askedAfterStop(r, stopped: true) ?? r; via = "spoken"; said = text; byName = true; submit()
    }

    /// What was said to LordMouse without its name around it: "stop" for "Hey LordMouse, stop".
    private static func unnamed(_ said: String) -> String {
        let t = said.trimmingCharacters(in: .whitespacesAndNewlines)
        return Wake.called(t, busy: true).flatMap { $0.isEmpty ? nil : $0 } ?? t
    }
    /// Whether words that were surely for LordMouse ask for nothing all the same: "stop" and "no" with nothing under way, "thank you", and the
    /// rest of "Stop … not that one" once it has stopped. After a question of its own any words can be the answer.
    private func asksForNothing(_ t: String) -> Bool {
        if waiting || (left.latest() != nil && Unfinished.asks(t) != nil) { return false }
        return Talk.asksNothing(t) || (attention.justCut(ending: stopping) && (Talk.holdsBack(t) || Meant.leftOfAStop(t)))
            || (Meant.byWords(t, english: hearsEnglish ?? false) == .nothing && !Meant.greets(t))
    }
    private func aboutASong(_ t: String) -> Bool { Media.asked(t, alone: true).map(Media.can) ?? false }
    private func songWords(_ t: String) -> String { Media.asked(t, alone: true)?.words ?? t }

    // MARK: the lock screen

    /// Whoever talks while the screen is locked may not be the person. macOS says when it is, and when somebody else uses the Mac.
    func watchLock() {
        guard !Unseen.on else { return }
        away = Screen.locked
        func on(_ c: NotificationCenter, _ name: String, _ now: @escaping @MainActor () -> Bool) {
            c.addObserver(forName: .init(name), object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.isAway(now()) } }
        }
        on(DistributedNotificationCenter.default(), "com.apple.screenIsLocked") { true }
        on(DistributedNotificationCenter.default(), "com.apple.screenIsUnlocked") { false }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidResignActiveNotification.rawValue) { true }
        on(NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidBecomeActiveNotification.rawValue) { Screen.locked }
        quietWake()
    }
    private func isAway(_ yes: Bool) { away = yes; if yes { stopsListening() }; quietWake() }
    /// Nothing more is listened to, whatever was being said. A task under way goes on.
    private func stopsListening() {
        guard !inLive else { return }
        if talking {
            letGo(); hangUp()
            if job != nil { show(keys: false) } else { close() }
        } else {
            held = false
            if phase == .listening { starting = nil; Task { await voice.cancel() }; close() }
            // Letting go of the keys later must not count as the tap that stops it.
            if midHeld || midListening { midHeld = false; midTyping = true; if midListening { midListening = false; heard = ""; Task { await voice.cancel() }; change("") } }
        }
    }

    // MARK: while it works — tap the shortcut to stop, hold it to say what to change

    private func midTask(down: Bool) {
        if down {
            presses += 1; midHeld = true
            if midListening { return }      // again, on their last word
            midTyping = false
            let from = Date()
            midFrom = from
            let press = presses
            midStart = Task {
                await listenEarly { self.midHeld }
                guard press == presses else { return }
                guard midHeld, phase == .working || isAsking else { await voice.cancel(); return }
                guard canHear, hasSpeech else { if isAsking { midTyping = true; yesHint = .button } else { typeTheChange() }; return }
                midListening = true; heard = ""
                if phase == .working, !paused { pause(String(localized: "Listening…")) }
                do {
                    try await voice.begin(hints: Talk.mustHear)
                    guard midListening else { await voice.cancel(); return }      // Esc, meanwhile
                    if midHeld { try voice.startMicrophone() }
                }
                catch { await voice.cancel(); midListening = false; if isAsking { midTyping = true; yesHint = .button } else { typeTheChange() } }
            }
        } else {
            // They were pressed for something that has ended since, such as a conversation: this is no tap.
            guard midHeld || midTyping else { return }
            midHeld = false
            let press = presses, up = Date(), mayStop = !handedOn
            Task {
                await midStart?.value
                if midTyping { midTyping = false; if steering { show(keys: true) }; return }
                guard midListening else { if steering { closeTheChange() } else if mayStop, !talking, phase == .working || isAsking { stop() }; return }          // a tap stops
                await Self.waitOut(up)
                guard press == presses, midListening else { return }
                midListening = false
                let whole = ((try? await voice.finish()) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                heard = ""; tooQuiet = false
                hearsEnglish = await voice.heardIn() == "en"
                if case .asking(let q) = phase { answerHeld(whole, q); return }
                // What they said, or why nothing came of it. The task goes on as it was then.
                if let t = trouble(whole) { change(""); if job != nil { current = t.said.text }; announce(t.said.text); return }
                if Wake.closesIt(whole) { closeAsAsked(); return }
                change(mended(whole), sure: voice.sure, from: midFrom)
            }
        }
    }
    /// A question, answered with the shortcut held: surely theirs. A no always counts, and a yes only if it was plainly heard and begun after
    /// the question. When it was neither, the panel says so.
    private func answerHeld(_ said: String, _ q: Engine.Question) {
        yesHint = nil
        if trouble(said) == nil { settle(reply(Self.unnamed(said), q, sure: Talk.wavered(voice.wasOnTheWay, to: said) ? Talk.unsure : voice.sure, own: false, surely: true, from: midFrom), said, midFrom) }
        if isAsking, reply != nil, yesHint == nil { yesHint = .unsure }
    }

    /// Held to say a change, but LordMouse can't listen: the task waits, and there's a box to type it in. Letting go puts the cursor there.
    private func typeTheChange() {
        guard phase == .working else { return }
        midTyping = true
        if !steering { steer = ""; steering = true }
        let why = String(localized: "Voice is off. Type the change instead.")
        pause(why); show(keys: false); announce(why)
    }

    // MARK: plain commands

    /// Does what `Quick` understands, at once and without an AI.
    let quick = QuickHands()
    /// What a plain command left out and was asked back: "move the window" where to. The next words may be only the answer.
    private var asked: (what: Quick.Unsure, at: Date, phone: String?)?
    /// Esc with the held keys down is another shortcut than Esc.
    private var heldEscape: HotKey?
    /// The request was a plain command, so nothing of it is kept for the next one. Unless it came after a question of LordMouse's own: that is over then.
    private var wasQuick = false, endsQuestion = false
    /// A step closed its window, so the ones after it must say where they go.
    private var closedWindow = false
    private func hasNowhereToGo(_ next: String) -> Bool {
        guard closedWindow else { return false }
        if Quick.leadsToAWindow(next) { closedWindow = false; return false }
        return !Quick.needsNoWindow(next)
    }

    /// Names speech recognition is told to expect: the apps that are open, and what is on screen.
    private func hints() async -> [String] {
        let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }.compactMap(\.localizedName)
        return Names.openApps(Array(open.prefix(30))) + (await engine.controlNames())
    }
    private var usesMicrophone: Bool { talking || inLive || midListening || Self.wakeOn || via == "spoken" }

    /// A plain command, like "next tab" or "volume to 40": done here by fixed rules, without an AI. Nil for everything else, and for what
    /// isn't sure: nothing was done then, and it goes the ordinary way.
    private func atOnce(_ request: String, _ pid: pid_t, _ route: Recent.Route) async -> [Outcome]? {
        let before = asked
        asked = nil
        guard !Unseen.on else { return nil }
        let phone = Run.current.phone
        let left = before.flatMap { $0.phone == phone && Date().timeIntervalSince($0.at) < 30 ? $0.what : nil }
        // An AI has asked something, or didn't finish. Without an AI there is nobody to answer.
        let ai = before == nil && Preferences.using != .onDevice && Preferences.problem() == nil
        let after: Quick.Before = !ai ? .nothing : route.answering ? .question : route.carrying ? .unfinished : .nothing
        guard let q = Quick.order(request, asked: left, after: after) else { return nil }
        if Quick.wantsABrowser(request, q, in: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "") { return nil }
        // A button that is called this comes first.
        if left == nil, Quick.mayBeAButton(request) {
            if after != .nothing { return nil }
            if await engine.names(request, pid: pid) { return nil }
        }
        guard !Task.isCancelled, let done = await quick.run(q, said: request, pid: pid, lasting: !inWorkflow) else { return nil }
        wentTo = done.pid
        if done.closed { closedWindow = true }
        // What was asked back is kept, also for the AI: it gets the answer if that isn't a plain command.
        if case .which(let u) = q.act { asked = (u, Date(), phone); waiting = true } else { wasQuick = before == nil; endsQuestion = !wasQuick }
        return [done.outcome]
    }
    /// "Close this window and scroll down": one step after the other, so that nothing lands in the window that was behind it.
    private func oneByOne(_ steps: [String], _ start: pid_t, _ route: Recent.Route, follows: Bool) async -> [Outcome] {
        var all: [Outcome] = [], pid = start, tried = false
        if steps.count > 1 { keepTrack(request, pid, route, rest: steps); inSteps = true }
        defer { inSteps = false }
        for (i, step) in steps.enumerated() {
            if unfinished != nil, unfinished?.rest.count != steps.count - i || unfinished?.ai != "" { unfinished?.rest = Array(steps[i...]); unfinished?.ai = ""; unfinished?.keep() }
            if Task.isCancelled { all.append(.stopped); break }
            if hasNowhereToGo(step) { all.append(Engine.windowIsGone); break }
            if i > 0 { engine.prepare(pid: pid); await Policy.beat() }
            // The app asked something first, or the next step leads somewhere else: the rest is an ordinary request.
            if tried, !closedWindow { all += await doRequest(steps[i...].joined(separator: " and then "), pid, route, follows: follows, mine: true); break }
            let window = Quick.closesWindow(step) ? Screen.window(pid) : nil
            current = step
            all += await doRequest(step, pid, route, follows: follows, mine: true)
            pid = wentTo
            if let window { tried = true; if Screen.attribute(window, "AXRole") == nil { closedWindow = true } }
            if waiting { break }
            if case .failed? = all.last { break }
        }
        wasQuick = false
        return all
    }
    /// While something scrolls by itself or is held, words may be about that, or be done beside it. Anything else ends it and comes next.
    private func heardMeanwhile(_ said: String) -> Bool {
        switch quick.hear(said) {
        case .taken: return true
        case .next: return false
        case .also(let q):
            let pid = wentTo == 0 ? target : wentTo
            let was = run
            Task {
                guard let was, let done = await Run.$current.withValue(was, operation: { await self.quick.run(q, said: said, pid: pid, lasting: false) }) else { return }
                if self.job != nil, self.phase == .working { self.current = done.outcome.message }
            }
            return true
        }
    }
    private func holding(_ keys: [String]) {
        let known = ["shift": shiftKey, "ctrl": controlKey, "alt": optionKey]
        let with = keys.reduce(0) { $0 | (known[$1] ?? 0) }
        heldEscape = with == 0 || !quick.holds ? nil : HotKey(kVK_Escape, with) { down in if down { Task { @MainActor in self.stop() } } }
    }
    /// LordMouse's own panel, or its sign in live voice, is at this point.
    private func covers(_ p: CGPoint) -> Bool {
        let at = Ring.cocoa(CGRect(x: p.x, y: p.y, width: 1, height: 1))
        return [panel, live.sign].contains { w in w?.isVisible == true && at.map { w!.frame.intersects($0) } == true }
    }
    /// The same, unless it has made room already.
    private func inTheWay(_ p: CGPoint) -> Bool { !isAside && covers(p) }

    /// Words the person said or typed while a task runs. `sure`: how sure the recogniser was of them, and nil when they were typed.
    /// `from`: when they began to say them.
    func change(_ all: String, sure: Float? = nil, from: Date = Date()) {
        let said = Self.unnamed(all), goesOn = { [self] in if pausedBy == String(localized: "Listening…") { resume() } }
        if Language.norm(said).isEmpty { goesOn(); return }
        // "Stop! Open Calculator."
        if let rest = askedAfterStop(said) { stopAnd(from) { change(rest, sure: sure, from: from) }; return }
        // The task ended while they were saying it, so it is the next request.
        guard job != nil else { if !asking, !Talk.holdsBack(said), !asksForNothing(said), mayStart() { next(said, spoken: sure != nil) }; return }
        let order = Talk.order(said, sure: sure)
        // It is stopping already. A plain "stop" once more puts all of it away, and what they ask for now comes after it.
        if stopping {
            if order == .stop { if Talk.stopsAll(said) { stopHere(from) } }
            else if order == nil, !Talk.holdsBack(said), !Meant.leftOfAStop(said), !asksForNothing(said) { doNext(said, spoken: sure != nil) }
            return
        }
        switch order {
        case .stop: stopHere(from); return
        case .pause: hold(); return
        case .resume: resume(); return
        default: break
        }
        if quick.goesOn, heardMeanwhile(said) { resume(); return }
        // "Don't send it", while plain steps are under way: nobody is there to tell, so the only way to do as they say is to stop.
        if running == nil, Talk.refuses(said) { stopHere(from); return }
        if sure != nil, Meant.byWords(said, english: hearsEnglish ?? false) == .nothing, !Meant.greets(said) { goesOn(); return }      // "thank you"
        // "Hey LordMouse, open Calculator", or the same with the shortcut held, while an AI is at something else for them. What is typed is a change of plan.
        if sure != nil, !talking, takesOver(said, heard: said) { stopAnd(from) { doNext(said, spoken: true) }; return }
        queuedAloud = sure != nil
        if let a = running { a.steer(said); current = String(localized: "Got it: \(said)") }
        else { queued.append(said); current = String(localized: "After this: \(said)") }
        resume()
    }

    /// What is asked for after a stop that is said first: "Open Calculator" of "Stop! Open Calculator." An AI at work is told all of "Stop, use
    /// the blue one", as a change of plan, unless it has been stopped by then.
    private func askedAfterStop(_ said: String, stopped: Bool = false) -> String? {
        guard !Talk.stopsAll(said), let rest = Talk.pastTheStop(said) else { return nil }
        if running != nil, !stopped, !stopping, !Meant.beginsAnew(rest) || Meant.byWords(rest) < .likely { return nil }
        return rest
    }
    /// Said as an AI's step ended, so it never read it.
    func tooLate(_ more: String) {
        guard let first = instead else { instead = (more, queuedAloud); saidFirst = queued.count; return }
        // What was said between the two goes between them.
        let since = queued.dropFirst(saidFirst)
        instead = (([first.text] + since + [more]).joined(separator: " and then "), queuedAloud); queued.removeLast(since.count)
    }
    /// All of what they asked for and that isn't done yet, in the order they said it.
    private var allTheirs: [String] {
        let n = instead == nil ? 0 : min(saidFirst, queued.count)
        return queued.prefix(n) + [instead?.text].compactMap { $0 } + queued.dropFirst(n)
    }
    /// While it is still stopping, what they ask for next comes after what they asked for just now. The panel shows what is queued.
    private func doNext(_ said: String, spoken: Bool) {
        if stopping, let first = instead { instead = (first.text + " and then " + said, spoken); queued.append(said) } else { instead = (said, spoken); queued = [said] }
    }
    /// The words that wait were said, not typed.
    private var queuedAloud = false
    /// How many of them were said before what `instead` begins with.
    private var saidFirst = 0
    private func next(_ said: String, spoken: Bool) {
        if talking { take(said, surely: true); return }
        let named = byName
        if phase == .finished, thread { retarget() } else { begin() }
        asker = nil; text = said; via = spoken ? "spoken" : "typed"; self.said = spoken ? said : ""; byName = named && spoken
        submit()
    }
    /// Like saying "stop": the task and not the conversation.
    private func stopHere(_ from: Date) { if talking { halt(from) } else { stop(from) } }
    /// A stop with more said after it. Told a second time the panel goes, unless they ask for something that comes next.
    private func stopAnd(_ from: Date, _ then: () -> Void) {
        let again = stopping && !attention.sameBreath(from)
        if again { instead = nil; queued = []; upNext = []; doubt = nil } else { stopHere(from) }
        // An agent or a link that was asked about begins nothing by itself, and closes the panel when it hears the no.
        guard job != nil || !asking else { return }
        then()
        if again, instead == nil, doubt == nil { putAway() }
    }
    /// The task was told to stop: that shows at once, since an AI in the middle of a thought needs a moment.
    private func showStopping(again: Bool = false) {
        guard job != nil, !inLive else { return }
        if !again { attention.stopped() }      // counted from the first time: told on and on, it goes
        if case .asking = phase { phase = .working }
        thinking = false; doubt = nil; current = Self.isStopping
        announce(Self.isStopping)
    }
    private static let isStopping = String(localized: "Stopping…")
    /// Told to stop again: they want to see and hear no more of it. The task ends by itself.
    private func putAway() {
        instead = nil; queued = []; upNext = []; earlier = []; leaving = job != nil
        hangUp(); mouth.stop(); close()
    }

    func beginSteer() { steer = ""; steering = true; pause(String(localized: "Paused while you type")); show(keys: true) }
    func sendSteer() {
        let t = steer.trimmingCharacters(in: .whitespacesAndNewlines)
        steering = false; steer = ""; show(keys: false)
        if t.isEmpty { resume() } else { change(t) }
    }

    /// why: the line shown while paused, in the person's language.
    func pause(_ why: String) {
        if !paused { pausedAt = Date() }
        heldForDoubt = false
        Hold.shared.paused = true; paused = true; pausedBy = why; current = why
        // In live voice the panel only comes up when the person has to say that it may go on.
        if inLive, phase == .working, why != Self.usingTheMac { show(keys: false) }
    }
    func resume() {
        resuming?.cancel(); resuming = nil; heldForDoubt = false
        let shown = pausedBy
        Hold.shared.paused = false; paused = false; pausedBy = nil
        if phase == .working, shown != nil, current == shown { current = String(localized: "Carrying on…") }
        if inLive, phase == .working { panel.orderOut(nil) }
    }
    /// It waits because they said so.
    private func hold() { if !stopping { pause(String(localized: "Paused. Say “carry on” when ready.")) } }
    /// Nobody said that the "wait" was for LordMouse, so the task goes on.
    private func letGo() { if heldForDoubt { resume() } }
    private static let usingTheMac = String(localized: "Paused while you use the Mac"), usedTheMac = String(localized: "Paused because you used the Mac")

    /// The person used the mouse or keyboard while LordMouse was working.
    private func touched() {
        if inLive, phase != .working { live.touched(); return }
        // Keys are held for the person to use with the mouse.
        guard job != nil, phase == .working, !steering, !midListening, !quick.holds, Preferences.touch != .ignore else { return }
        if run?.behind == true, !usesTheSameApp { return }
        giveWay()
    }
    /// While a task works behind other windows, using those doesn't pause it. ⌘Tab only leads away from here.
    private var usesTheSameApp: Bool {
        if CGEventSource.keyState(.combinedSessionState, key: CGKeyCode(kVK_Tab)), NSEvent.modifierFlags.contains(.command) { return false }
        return Behind.counts(under: NSEvent.pressedMouseButtons == 0 ? nil : CGEvent(source: nil).flatMap { Self.app(at: $0.location) })
    }
    /// A task is done behind other windows now, and this spot of its app is covered by them: a ring there would be on top of what the person is using.
    private func isCovered(_ f: CGRect) -> Bool {
        guard run?.behind == true, let t = Behind.target, f.width > 1 else { return false }
        return Self.app(at: CGPoint(x: f.midX, y: f.midY)) != t
    }
    /// Waits for the person who is using the Mac.
    private func giveWay() {
        if !paused { pause(Preferences.touch == .resume ? Self.usingTheMac : Self.usedTheMac) }
        guard Preferences.touch == .resume, resuming == nil else { return }
        resuming = Task {
            while !Task.isCancelled, paused, touch.idle < 2 { try? await Task.sleep(for: .milliseconds(250)) }
            if !Task.isCancelled, paused, pausedBy == Self.usingTheMac { resuming = nil; resume() }
        }
    }

    /// What the person had typed when a link, Siri or a phone asked for something: it is theirs, and comes back after that.
    private var draft = ""
    private func beginOutside() {
        let typed = panel.isVisible && (phase == .typing || (phase == .finished && thread)) ? text.trimmingCharacters(in: .whitespacesAndNewlines) : draft
        begin(); draft = typed
    }
    private func closeOutside() {
        let typed = draft
        close()
        if !typed.isEmpty { begin(); text = typed; show(keys: true) }
    }
    func begin() {
        draft = ""
        hiding?.cancel(); clearMarks(drawings: false)      // "what does that one do?" is about what is drawn
        if let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != ProcessInfo.processInfo.processIdentifier { target = f.processIdentifier; appName = f.localizedName ?? String(localized: "this app") }
        else if target == 0, setup != nil, let a = appBeforeSetup() { target = a.processIdentifier; appName = a.localizedName ?? String(localized: "this app") }      // Setup is in front
        text = ""; lines = []; current = ""; phase = .typing; asker = nil; voiceOff = false; said = ""; checkSound = false; byName = false
        thread = false; offer = nil; via = "typed"; filling = nil
        engine.prepare(pid: target); warmUp()
    }
    /// The AI's own start-up is the slowest part of a first step with a Claude plan, so it begins while the person is still saying what they want.
    private func warmUp() {
        guard Preferences.using == .claudeCode, let c = Preferences.cloud(.claudeCode) else { return }
        let pid = target, a = Agent(c)
        a.sees = Preferences.sees && Eyes.allowed
        Task.detached { await a.warm(for: pid) }
    }

    /// The app the person is using now is the one the next request is about.
    private func retarget() {
        guard let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != ProcessInfo.processInfo.processIdentifier, f.processIdentifier != target else { return }
        target = f.processIdentifier; appName = f.localizedName ?? String(localized: "this app")
        engine.prepare(pid: target)
    }

    /// The person turns to the box under a result, to reply or to ask for the next thing. The result stays on screen.
    func turnToReply() {
        guard phase == .finished, thread else { return }
        hiding?.cancel(); byName = false; via = "typed"; asker = nil; retarget(); show(keys: true); replies += 1
    }
    /// Held to talk without voice: the bar opens while they still hold the keys, so nobody talks to nothing. Letting go puts the cursor in it.
    private func sayVoiceIsOff() {
        voiceOff = true; show(keys: false); announce(String(localized: "Voice is off. Turn it on, or type."))
    }
    /// For VoiceOver.
    func announce(_ words: String) {
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
    /// The button beside that. Setup explains what macOS will ask, and turns it on there.
    /// After a no, macOS doesn't ask again: then it's straight to System Settings, and Setup comes back once that has changed.
    func setUpVoice() {
        close(); showVoiceStep()
        Task { await lookAtVoice(); if [.microphoneRefused, .speechRefused].contains(voiceSetup.state) { openVoiceSettings() } }
    }

    /// The microphone in that box, or in the empty bar: talk instead of typing.
    func talkInstead() { startTalking() }

    /// The button for what the answer offered: do it, as if the person had typed that request.
    func acceptOffer() {
        guard let o = offer, mayStart() else { return }
        if o.label == Self.finishSetup { close(); showSetup(.permissions); guide.step = .permissions; return }
        if o.label == Self.letLookBack { Preferences.pastTasks = true; offer = nil; via = "typed"; finish([.worked("The AI can look up your past tasks now. Ask again, or turn this off in Settings > Memory.")]); return }
        byName = false
        if o.label == Self.carryOn { carryOnLeft(); return }
        // It is about the app the answer came from, wherever the person has clicked since.
        if let a = NSRunningApplication(processIdentifier: lastPid), !a.isTerminated { target = lastPid; appName = a.localizedName ?? appName; if !Preferences.behind { a.activate() } }
        text = o.request; via = "typed"; offered = submit() != nil
    }

    /// What the Undo buttons ask for. LordMouse understands it in every language it speaks.
    static let undoThat = String(localized: "Undo that", comment: "Said or typed to LordMouse. It must be one of the phrases LordMouse understands in this language.")
    /// The Undo button: the same as asking for it.
    func takeBack() {
        guard undo != nil, mayStart() else { return }
        if canTakeBack, NSRunningApplication(processIdentifier: target)?.isTerminated == false { offer = nil; thread = true; asker = nil } else { begin() }
        text = Self.undoThat; via = "typed"; submit()
    }
    /// A moment after a request: apps bring their own Undo up to date only once a second.
    private func lookForUndo() {
        undoing?.cancel()
        undoing = Task { let o = await Journal.shared.offers(); if !Task.isCancelled { undo = o } }
    }
    /// Deleted from History: what it would take to undo it goes too.
    func forgetUndo(_ run: UUID) { Journal.shared.drop(group: run); if undo?.run == run { undo = nil; lookForUndo() } }
    private var undoing: Task<Void, Never>?
    #if DEBUG
    func pretendTask(_ r: Run, _ work: @escaping @MainActor () async -> [Outcome]) { phase = .working; start(r, work) }
    func pretendUndo() { let id = UUID(); lastRun = id; undo = (id, "") }
    #endif

    /// The button under a request that wasn't understood because there's no AI. Setup explains the choice.
    /// With an AI picked that isn't ready, Settings shows what it still needs.
    func chooseAI() {
        if talking { endTalking() } else { close() }
        // Settings may have opened by itself already: that window comes forward as it is, with what was typed in it.
        guard Preferences.using == .onDevice else { showSettings(tab: settings?.isVisible == true ? nil : 1, fix: Preferences.missing()); return }
        guide.step = .ai      // also when Setup is already open at another step
        showSetup(.ai)
    }

    // MARK: one request at a time

    var turn: Turn {
        // The person is typing here, or was just asked something: an agent's or a scheduled request would wipe it off the panel.
        Turn(working: job != nil || inLive, asking: asking, listening: talking || phase == .listening,
             typing: panel.isKeyWindow || (phase == .finished && waiting && Date().timeIntervalSince(lastDone) < 120))
    }
    var busy: Bool { !turn.allows(.outside) }
    /// Nobody would miss LordMouse for a moment: no task, no half-typed request, no question just asked, and no agent that waits for something.
    var isIdle: Bool { turn.allows(.background) && !typed && idling.isEmpty }
    /// A conversation is open and nobody is saying anything. With "Keep listening" on it stays like that until somebody ends it.
    var onlyListens: Bool { talking && job == nil && !asking && !typed && idling.isEmpty && heard.isEmpty && partial.isEmpty && press == nil && doubt == nil && upNext.isEmpty && isTaken }
    /// Nobody answered its question, and something they said yes to waits behind that. In a conversation that keeps listening nothing else begins it.
    func goesOnUnanswered() {
        guard talking, job == nil, waiting, !upNext.isEmpty, doubt == nil, press == nil, heard.isEmpty, partial.isEmpty, isTaken else { return }
        attention.heed(); beginNext()
    }
    /// What it said last has been heard and read, and a question of its own has had its time.
    private var isTaken: Bool {
        !mouth.speaking && toTell == 0 && !(phase == .finished && panel.isVisible && Date().timeIntervalSince(lastDone) < Reading.time(lastOutcomes, waiting: waiting, offer: offer != nil))
    }
    /// An update may restart it now.
    var canRestart: Bool { isIdle && isTaken }

    /// The one check every way in passes before it changes anything: typing, talking, the menu, Run Again, workflows, the Dock,
    /// links, Siri, the phone, agents and schedules. After every wait it is asked again, because something else may have begun.
    func mayStart(_ from: Turn.From = .person) -> Bool {
        if turn.allows(from) { return true }
        if from == .person { sayBusy() }
        return false
    }
    /// The panel comes forward with what is running, its Stop button, and why nothing else started.
    private func sayBusy() {
        if inLive { live.sayBusy(); return }
        stillBusy = true
        show(keys: steering || (asking && !talking))
        announce(Self.oneAtATime)
        calming?.cancel()
        calming = Task { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { stillBusy = false } }
    }
    static let oneAtATime = String(localized: "LordMouse does one thing at a time. Let this finish, or stop it first.")

    /// The only place a task begins. `mayStart` comes first, with no wait in between.
    @discardableResult
    fileprivate func start(_ r: Run, _ work: @escaping @MainActor () async -> [Outcome]) -> Task<[Outcome], Never> {
        hiding?.cancel(); checkSound = false
        run = r; run?.guide = guides || r.shows; saidNo = false; stepsBefore = []; if via != "spoken" || asker != nil { said = "" }
        wake.mind(via == "spoken" && asker == nil ? .aloud : .itsName)
        filling = nil; undoing?.cancel(); undo = nil; closedWindow = false; leaving = false; attention.took()
        hush = nil; clearedAt = History.shared.timesCleared
        touch.start()
        let t = Run.$current.withValue(r) { Task { let out = await work(); finish(out); return out } }
        job = t
        return t
    }

    /// unchecked: a link runs it, and the person hasn't seen its words.
    @discardableResult
    func submit(unchecked: Bool = false) -> Task<[Outcome], Never>? {
        var request = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let picked = chosen
        chosen = nil
        if stopping, !unchecked, !request.isEmpty { doNext(request, spoken: via == "spoken"); return nil }
        guard !request.isEmpty, mayStart() else { return nil }
        voiceOff = false; reading = false; mouth.stop()
        #if DEBUG
        if let work = Self.pretendWork {
            offer = nil; wentTo = target; phase = .working; current = request; lines = []; self.request = request; trail = []; usedAI = "This Mac"; show(keys: false)
            return start(Run()) { await work(request) }
        }
        #endif
        if let f = filling {
            filling = nil
            if f.phone == nil, waiting, thread || Date().timeIntervalSince(lastDone) < 120 {
                waiting = false
                if Talk.answer(request) == false { finish([.failed("Cancelled.")]); return nil }
                return Policy.$unconfirmedLink.withValue(f.free) { run(f.call.answered(request), unchecked: f.unchecked) }
            }
        }
        // With numbers showing, a number on its own picks one.
        if badges.showing, request.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil { request = "number " + request }
        // Until macOS allows LordMouse to press buttons, it opens things, by the same rules as ever. The rest has to wait.
        if !refresh() {
            switch FirstTry.understand(request, apps: Finder_.installed()) {
            case .open: break
            case .refused(let why): finish([.failed(why)]); return nil
            case .later:
                finish([.failed("LordMouse needs your permission to press buttons first. For now it can open apps, folders and websites, like “open Notes”.")])
                offer = (Self.finishSetup, String(localized: "allow LordMouse in System Settings", comment: "Shown after “Next:”, beside a Finish Setup button"))
                return nil
            }
        }
        if picked == nil, let c = Workflows.called(request) { return run(c, unchecked: unchecked) }
        engine.clearNumbers(before: Language.steps(request))
        if target != 0, NSRunningApplication(processIdentifier: target)?.isTerminated != false {
            // Only the answer to a question may go to the same app opened again: anything else was about the one that has gone.
            // What needs no window goes on without one, from the Finder, which is always there.
            guard let a = waiting ? NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && $0.localizedName == appName })
                    : Engine.needsNoWindow(request, apps: Finder_.installed()) ? NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first : nil else {
                finish([.failed("That app has closed. Click the app you want, then try again.")]); return nil
            }
            target = a.processIdentifier
        }
        newMarks(); offer = nil; wentTo = target
        phase = .working; current = request; lines = []
        self.request = request; trail = []; usedAI = "This Mac"
        show(keys: false)
        let pid = target
        engine.region = area == nil ? nil : areaIn?.now(in: pid) ?? area?.now(); engine.area = area == nil ? nil : areaIn
        // "How do I…", "show me how to…": the person wants to learn it, so this one request is shown on screen, not done for them.
        return start(Run(unchecked: unchecked, shows: Language.teaches(request))) { [self] in
            var request = request, pid = pid
            var u = picked
            if u == nil, !unchecked { u = await meansLeft(request, pid) }
            if let u {
                switch await takeUp(u, pid) { case .success(let now): (request, pid) = now; case .failure(let no): return [no.why] }
            }
            var all = await perform(request, pid: pid)
            // Things said mid-task to an on-device run happen next, in order.
            // Up to what an AI heard too late: that and what was said after it comes when this has ended.
            while !Task.isCancelled, !queued.isEmpty, instead == nil || saidFirst > 0, all.allSatisfy(\.ok) {
                let next = queued.removeFirst(); saidFirst = max(0, saidFirst - 1)
                if hasNowhereToGo(next) { all.append(Engine.windowIsGone); break }
                let at = wentTo == 0 ? pid : wentTo
                current = next; engine.prepare(pid: at)
                all += await perform(next, pid: at)
            }
            if !Task.isCancelled, instead == nil { all += queued.map { .failed(Said("Not done, as what came before it didn’t work: “\($0)”")) }; queued = [] }
            return all
        }
    }

    /// Plain commands and exact names run here at once. Everything else goes to the AI the person chose.
    func perform(_ request: String, pid: pid_t) async -> [Outcome] {
        Usage.count(.request); if guides { Usage.count(.guide) }
        UserDefaults.standard.set(UserDefaults.standard.integer(forKey: "requests") + 1, forKey: "requests")
        let r = await carryOut(request, pid: pid)
        for o in r {
            switch o { case .worked: Usage.count(.worked); case .nothingChanged: Usage.count(.unsure); case .failed: Usage.count(.failed); case .answer: Usage.count(.answered) }
        }
        return r
    }

    /// Carries out a request, and keeps how it ended so the person's next one can go on from it.
    private func carryOut(_ request: String, pid: pid_t) async -> [Outcome] {
        // An AI agent's request neither carries on from the person's last one nor leaves anything behind for their next.
        let mine = Run.current.fromPerson
        // In a conversation, and under a result that is still on screen, every request carries on from the last,
        // so "now the next one" works. So does a quick next request in the same app.
        let follows = follows(pid)
        let route = mine && !inWorkflow ? Recent.route(recent.open(), follows: follows, followUps: Preferences.followUps, guide: guides || carryingOn?.guide == true) : .init(guide: guides)
        waiting = false; unclear = false; offer = nil; usedCloud = false; fixAI = false; noAI = false; wentTo = pid; wasQuick = false; endsQuestion = false; goesOnOpen = false
        spentTokens = nil; spentDollars = nil; usedAI = "This Mac"; doneFirst = false
        var step = Run.current
        if PrivateWindows.surely(pid) { hush = .privateWindow } else if route.answering, ([recent.question()] + [lastOutcomes.last?.message, lastOutcomes.last?.english]).contains(where: { $0.map(Secrets.asked) ?? false }) { hush = .secret }
        step.guide = route.guide      // what was only shown stays only shown when it goes on
        let (request, behind) = Behind.plan(request, goesOn: route.answering || route.carrying)
        step.behind = behind
        run?.guide = route.guide; run?.behind = step.behind
        let out = await Run.$current.withValue(step) { Behind.aim(pid); return await doRequest(request, pid, route, follows: follows, mine: mine) }
        if wentTo != pid, wentTo != 0, PrivateWindows.surely(wentTo) { hush = .privateWindow }
        if mine, clearedAt == History.shared.timesCleared, !overheard {
            let end = Recent.ending(out, waiting: waiting, stopped: Task.isCancelled && !doneFirst)
            // Plain commands done on this Mac, like "scroll down" or "undo", leave no trace: a question that is waiting
            // for its answer stays the last thing that was asked.
            var e = Recent.Ended(request: request, app: NSRunningApplication(processIdentifier: wentTo)?.localizedName ?? "an app that has closed", outcomes: out.map(Apps.short), end: end,
                                     local: !usedCloud, remembered: usedCloud && agent?.remembers == true, ai: Preferences.provider.rawValue, guide: route.guide,
                                     continues: route.answering || route.carrying)
            e.secret = hush == .secret
            // What was done on this Mac in a private window is told to no AI later.
            let secretly = hush == .privateWindow && !usedCloud
            goesOnOpen = false
            if secretly { goesOnOpen = recent.open() != nil }
            else if !wasQuick, usedCloud || end != .done || endsQuestion || !Self.allPlain(request) {
                e.traces = usedCloud ? cameTo ?? Traces.now(wentTo, files: agent?.filesMade ?? []) : Traces()
                traces = e.traces
                recent.add(e)
            } else { goesOnOpen = recent.open() != nil; if end == .done { e.quick = true; e.continues = false; recent.add(e) } }
            offerPastTasks(request)
        }
        return out
    }
    /// The task from before still waits for the person: this request was a small one beside it, or couldn't go on with it yet.
    private var goesOnOpen = false
    /// Where the AI's task ended, if that was the last part of the request, and whether it had ended before the person said stop.
    private var cameTo: Traces?, doneFirst = false
    /// Where the latest request ended, for History.
    private var traces = Traces()
    /// "The same as last week", while the AI may not look that up: it is offered, once. It stays off until they say so.
    private func offerPastTasks(_ request: String) {
        guard usedCloud, offer == nil, !waiting, asker == nil, Run.current.phone == nil, !Preferences.pastTasks, History.keepDays > 0, !UserDefaults.standard.bool(forKey: "past.offered"), Recent.looksBack(request) else { return }
        UserDefaults.standard.set(true, forKey: "past.offered")
        offer = (Self.letLookBack, String(localized: "let the AI you chose look up your past requests", comment: "Shown after “Next:”, beside a Look Up Past Tasks button"))
    }
    static let letLookBack = String(localized: "Look Up Past Tasks")
    private func follows(_ pid: pid_t) -> Bool { talking || thread || (pid == lastPid && Date().timeIntervalSince(lastDone) < 120) }
    /// Every step is a plain command that is understood without an AI, like "scroll down" or "open Notes".
    /// `answering`: an AI has asked something, and then "the second tab" may be the answer.
    static func allPlain(_ request: String, answering: Bool = false) -> Bool {
        let steps = Language.steps(request)
        return !steps.isEmpty && steps.allSatisfy { (Language.instant($0) != nil && !(answering && Media.starts($0))) || (!answering && Quick.find($0) != nil && !Quick.mayBeAButton($0)) }
    }
    /// Cleared history or memory: nothing asked lately is told to the AI again either.
    func forgetRecent() { clearedAt = job == nil ? History.shared.timesCleared : -1; unfinished = nil; recent.clear(); OpenTabs.forget(); NewFiles.forget(); traces = Traces(); left.clear(); Unfinished.forget(); agent?.forget(); Journal.shared.clear(); undo = nil }

    /// One request is deleted from History: then it isn't offered or told to an AI any more either.
    func forget(_ e: History.Entry) { History.shared.delete(e.id); forgetUndo(e.id); left.drop(e.request); recent.forget(e.request) }

    /// Why nothing of this request's words is written down: it was in a private window, or the answer to a question for a password.
    private var hush: History.Entry.Kept?
    /// How often History had been cleared when this request began. If it was cleared since, nothing of the request is kept.
    private var clearedAt = 0
    /// Nothing says for certain that the last spoken request was for LordMouse. If the AI could make nothing of it either, it was most
    /// likely said to somebody else, and isn't kept: not in History, and not for later requests.
    private var overheard: Bool { talking && via == "spoken" && asker == nil && !wasSurely && unclear }

    /// Plain commands and exact names run here at once. Everything else goes to the AI the person chose,
    /// and so does the rest of a request that gets stuck here.
    private func doRequest(_ request: String, _ start: pid_t, _ route: Recent.Route, follows: Bool, mine: Bool) async -> [Outcome] {
        cameTo = nil
        let dry = route.guide, spoken = mine && asker == nil && via == "spoken", english = spoken ? await Voice.listeningFor() == "en" : false
        // "OpenClaude", as speech recognition writes it now and then.
        let request = english ? Names.apartAgain(request) : request
        engine.spoken = spoken; engine.heardEnglish = english
        // "Pause the music", given for "which task should I add?", is the task. What an offer's button does is a request, whatever was asked beside it.
        let wanted = mine && route.answering && !offered && Preferences.using != .onDevice && Preferences.problem() == nil ? recent.wantedWords() : nil
        offered = false
        // Guide Mode presses nothing, an AI agent gets no more than before, and a part of the screen that was picked is for the ordinary way.
        if mine, !dry, canControl, area == nil, wanted == nil {
            if let done = await atOnce(request, start, route) { return done }
            if !route.answering, let steps = Quick.closing(request) { return await oneByOne(steps, start, route, follows: follows) }
        }
        if Task.isCancelled { return [.stopped] }
        engine.dryRun = dry; engine.fromPerson = mine
        engine.sees = Preferences.readsWords && Eyes.allowed
        let onDevice = Preferences.using == .onDevice, problem = onDevice ? nil : Preferences.problem()
        // Without the permission only plain openings get here, and those never go to an AI.
        let ready = canControl && !onDevice && problem == nil && currentAgent() != nil
        engine.canHandOver = ready
        // The answer to a question goes back to whoever asked it, even if it is also the name of something on screen.
        // So does what comes right after a request that was left unfinished. A plain command is never either.
        let forAI = ready && (route.answering || route.carrying || (mine && carryingOn?.rest.isEmpty == true)) && (wanted != nil || (mine && carryingOn?.rest.isEmpty == true) || !Self.allPlain(request, answering: route.answering))
        var pid = start, done: [Outcome] = []
        var alone = onDevice || !canControl
        if !alone, !forAI { alone = await engine.handlesAlone(request, pid: pid) }
        let steps = Language.steps(request), several = mine && !dry && (steps.count > 1 || carryingOn?.rest.isEmpty == false)
        if several, alone { keepTrack(request, pid, route, rest: steps) }
        if alone {
            let r = await engine.run(request, pid: pid)
            wentTo = r.pid; noAI = engine.needsAI
            if several { unfinished?.rest = Unfinished.left(of: steps, after: r.steps.map(\.outcome)) }
            guard ready, engine.stuck || engine.interrupted, !Task.isCancelled else { return r.steps.map(\.outcome) }
            // The app wasn't where this expected it, like Chrome asking which profile to use: the AI goes on from here.
            // In Guide Mode nothing was really done, so it starts from the beginning.
            if !dry { pid = r.pid; done = r.steps.map(\.outcome); if !engine.interrupted { _ = done.popLast() } }
        }
        guard ready, let a = currentAgent() else {
            // The AI isn't ready: what is understood without it still runs, and the person learns what to fix.
            if several, !alone { keepTrack(request, pid, route, rest: steps) }
            let r = await engine.run(request, pid: pid)
            wentTo = r.pid; noAI = engine.needsAI
            if several { unfinished?.rest = Unfinished.left(of: steps, after: r.steps.map(\.outcome)) }
            let out = r.steps.map(\.outcome)
            if out.allSatisfy(\.ok) || Task.isCancelled { return out }
            fixAI = mine
            let why = problem ?? Said("Check the AI in LordMouse Settings.")
            return out.filter(\.ok) + [.failed("That needs the AI, and it isn’t ready: \(why.words)")]
        }
        a.dryRun = dry
        a.fromPerson = mine
        a.away = Run.current.phone != nil
        a.asksBack = !inWorkflow && run?.scheduled != true
        a.sees = Preferences.sees && Eyes.allowed; a.reads = Preferences.readsWords && Eyes.allowed; a.seesWhole = Preferences.seesWhole
        a.maxTurns = Preferences.maxSteps
        a.area = area == nil ? nil : areaIn
        a.spoken = spoken
        if a.spoken { a.listened = byName ? await Voice.listeningFor() : await voice.heardIn() }
        // An AI agent's request starts with nothing of the person's, and leaves nothing behind for them.
        let goesOn = mine && ((follows && (Preferences.followUps || talking)) || route.answering)
        a.earlier = mine && (Preferences.followUps || talking || route.answering) ? recent.note(remembers: goesOn && a.remembers, ai: Preferences.provider.rawValue, quick: Preferences.pastTasks) : ""
        a.background = a.earlier.isEmpty ? "" : recent.note(remembers: false, ai: Preferences.provider.rawValue, quick: Preferences.pastTasks)
        // Older ones that look like it, if the AI may know of them. An answer isn't about anything new.
        if mine, Preferences.pastTasks, !route.answering, area == nil, case let old = History.shared.related(request, for: Preferences.provider), !old.isEmpty { a.background = old + (a.background.isEmpty ? a.earlier : a.background); a.earlier = old + a.earlier }
        // Words of the task this one answers or carries on still count as said. No other earlier words do.
        a.saidBefore = route.answering || route.carrying ? recent.said() : ""
        a.wanted = wanted
        if !done.isEmpty { a.earlier += Agent.alreadyDid(done) }
        // Plain steps were told to no AI, so it only gets those that are left.
        if mine, let c = carryingOn {
            if c.rest.isEmpty { a.earlier += c.note; a.carriesOn = c }
            for s in [c.said] + c.since where !s.isEmpty && !a.saidBefore.contains(s) { a.saidBefore += (a.saidBefore.isEmpty ? "" : "\n") + s }
        }
        if mine { keepTrack(request, pid, route, ai: Preferences.toldTo, goesOn: !done.isEmpty, said: a.saidBefore); carryingOn = nil }
        Usage.count(.cloud)
        let kept = mine ? nil : a.setAside()
        usedCloud = true
        running = a
        let r = await a.run(request, pid: pid, continuing: goesOn)
        // Which page it ended on can take a while to find out in a browser. Until then it still counts as running, so what they say is heard.
        // A stop comes too late for what it did.
        if mine {
            let stopped = Task.isCancelled
            async let t = Traces.now(a.endedIn, files: a.filesMade)
            cameTo = await t; doneFirst = !stopped && Task.isCancelled
        }
        // Said just as it ended, so it never read that: it comes next. Only a stop takes it back. After an agent's task it is the person's own request.
        if !Task.isCancelled, let more = a.toldTooLate() { tooLate(more) }
        running = nil
        wentTo = a.endedIn
        // Its button counts as the person's own words, so one that is too long to show whole gets none: they can still reply.
        if mine { waiting = a.waiting; unclear = a.unclear; offer = a.offer.flatMap { Offer.fits($0.request) ? $0 : nil } }
        if let kept { a.restore(kept) }
        // History was cleared meanwhile. The conversation it was in the middle of goes too.
        if clearedAt != History.shared.timesCleared { a.forget(); NewFiles.forget(); OpenTabs.forget() }
        usedAI = "\(a.cloud.config.provider.short) \(a.cloud.config.model)"
        spentTokens = a.spent; spentDollars = a.dollars
        return done + r
    }
    /// The next request comes from the button beside an answer.
    private var offered = false
    private var spentTokens: Cloud.Tokens?, spentDollars: Double?

    /// Shows what it is doing, and keeps the meaningful steps for history.
    func doing(_ s: Said, _ keep: Bool) {
        if stopping { return }      // it says that it is stopping, and no more steps
        let step = s.text
        current = step; currentEnglish = s.english
        if thinking == keep { thinking = !keep }
        guard keep, phase == .working, trail.last != step else { return }
        trail.append(step); saidNo = false
        // Plain steps tell of no progress. They are done in the app in front.
        if running == nil, hush == nil, Run.current.fromPerson, let f = NSWorkspace.shared.frontmostApplication, f.processIdentifier != getpid(), PrivateWindows.surely(f.processIdentifier) { hush = .privateWindow }
        if unfinished != nil { follow(step, s) }
        if trail.count > 200 { trail.removeFirst() }
    }

    /// How far the running task has got. Once it is in a private window, nothing of it is kept any more.
    private func gotTo(_ p: Agent.Progress) {
        if PrivateWindows.surely(p.pid) { hush = .privateWindow }
        guard var u = unfinished else { return }
        if PrivateWindows.hides(nil, pid: p.pid) { unfinished = nil; Unfinished.forget(); return }
        u.now(p); u.steps = Array((stepsBefore + trail).suffix(200)); u.at = Date(); u.keep()
        unfinished = u
    }

    /// `agentID` is the AI agent that asked, if one did.
    func record(_ outcomes: [Outcome], agentID: String?, run: UUID?) {
        guard !request.isEmpty else { return }
        lastRequest = request
        let t = spentTokens.map { $0.input + $0.output + $0.cacheRead + $0.cacheWrite }
        var e = History.Entry(app: appName, request: request, via: asker ?? via, agentID: agentID, ai: usedAI, outcomes: outcomes, steps: trail,
                              tokens: t.flatMap { $0 > 0 ? $0 : nil }, dollars: spentDollars)
        if agentID == nil { e.keep(traces, provider: Preferences.provider) }
        traces = Traces()
        if let run { e.id = run }      // so History knows which one Undo is about
        if clearedAt == History.shared.timesCleared, !overheard { History.shared.add(hush.map(e.without) ?? e) }
        request = ""; via = "typed"; hush = nil; clearedAt = History.shared.timesCleared
    }

    func currentAgent() -> Agent? {
        guard let cloud = Preferences.cloud() else { return nil }
        let c = cloud.config, id = [c.provider.rawValue, c.model, c.baseURL, String(c.key.hashValue), c.effort.rawValue, Preferences.backup.rawValue].joined(separator: "|")
        if let agent, agentFor == id { return agent }
        let a = Agent(cloud)
        a.backup = Preferences.backupCloud()
        connect(a)
        a.onProgress = { p in await self.gotTo(p) }
        agent = a; agentFor = id
        return a
    }
    /// What an AI does, shows and asks goes through here, also in live voice.
    func connect(_ a: Agent) {
        a.onStep = { s, keep in Task { @MainActor in self.doing(s, keep) } }
        a.onTarget = { [weak a] f in let pid = a?.at; Task { @MainActor in self.mark(f, in: pid, more: true) } }
        a.arrive = { await self.ring.arrow.arrive() }
        a.onDraw = { d in await self.draw(d) }
        a.onNote = { f, t in Task { @MainActor in self.marksOff?.cancel(); if t.isEmpty { self.pointer.clear() } else { self.pointer.show(f, t) } } }
        a.covers = { p in await self.covers(p) }
        a.confirm = { [weak a] q in await self.ask(q, in: a?.at) }
        a.onSay = { s in Task { @MainActor in
            self.current = s
            if Preferences.speaks, self.run?.agent == nil { await self.tell(s) }
        } }
        // A click by position must not land on LordMouse's own panel.
        a.aside = { hide in await self.stepAside(hide) }
    }

    /// It has made room. In a check clicks always go through the panel, so the window itself can't tell.
    private(set) var isAside = false
    #if DEBUG
    /// Whether it last made room, as a person would have seen it.
    private(set) var madeRoom: Bool?
    /// How visible the panel would be now, and whether clicks go through it, before a check hides it again.
    var onAside: ((_ alpha: Double, _ through: Bool) -> Void)?
    #endif
    private func stepAside(_ hide: Bool) async {
        isAside = hide; panel.alphaValue = hide ? 0 : 1; panel.ignoresMouseEvents = hide
        #if DEBUG
        onAside?(panel.alphaValue, panel.ignoresMouseEvents)
        madeRoom = panel.alphaValue == 0 && panel.ignoresMouseEvents
        #endif
        Unseen.hide(panel); live.aside(hide)
        if hide { try? await Task.sleep(for: .milliseconds(80)) }
    }

    /// The ring around what is about to be used. In Guide Mode it stays until the step is done.
    /// Not where another app's window is over it: the ring would be around something of the person's.
    private func mark(_ f: CGRect, in pid: pid_t? = nil, caption: String? = nil, more: Bool = false) {
        lastFrame = f; marksOff?.cancel()
        if f.width <= 1 || isCovered(f) { ring.clear(); return }
        let guide = Run.current.guide
        guard let pid, Drawing.isCovered(f, pid) else { ring.show(f, hold: guide, caption: caption, more: more); return }
        ring.clear()
        // In Guide Mode the person needs to see it, so their app comes forward, as it does for a drawing.
        guard guide, Run.current.fromPerson, !Unseen.on else { return }
        NSRunningApplication(processIdentifier: pid)?.activate()
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            if job != nil, !Task.isCancelled, lastFrame == f, !Drawing.isCovered(f, pid) { ring.show(f, hold: true, caption: caption, more: more) }
        }
    }
    /// `drawings`: what was drawn to show something stays longer than the ring, for as long as the person may still be reading about it.
    private func clearMarks(drawings too: Bool = true) { marksOff?.cancel(); marksOff = nil; ring.clear(); pointer.clear(); if too { drawings.clear() } }
    /// A new request takes what was drawn away, and may be about that: "clear the drawing", "undo that".
    private func newMarks() {
        engine.hadDrawing = drawings.showing; engine.drewLast = drawings.showing && drew == lastRun && undo?.run != lastRun
        clearMarks()
    }
    private func draw(_ d: Drawing?) {
        guard let d else { drawings.clear(); return }
        if run != nil, !Task.isCancelled { drawings.add(d); drew = run?.id }
    }
    /// The request that drew something last.
    private var drew: UUID?
    /// The bar goes to the other end of the screen when it is over what is being shown. Where the person put it stays remembered.
    private func makeRoom(_ things: [CGRect]) {
        let f = panel.frame, busy = things.compactMap(Ring.cocoa).map { $0.insetBy(dx: -12, dy: -12) }
        guard panel.isVisible, busy.contains(where: f.intersects), let s = panel.screen?.visibleFrame else { return }
        let free = [s.minY + 24, s.maxY - f.height - 24].map { NSPoint(x: f.minX, y: $0) }.first { p in !busy.contains { $0.intersects(NSRect(origin: p, size: f.size)) } }
        guard let free else { return }
        seat = free
        placing = true; panel.setFrameOrigin(free); placing = false
    }

    func finish(_ results: [Outcome]) {
        var outcomes = results
        // Only the running task can end itself. If anything else could, Stop would no longer reach it, and a second one could start.
        guard job == nil || Run.current.id == run?.id else { return }
        let scheduled = run?.scheduled == true, agentID = run?.agentID, forAgent = run?.agent != nil
        lastRun = run?.id
        keepWhatIsLeft(outcomes); wake.mind(.nothing)
        Behind.end()
        // "After this, open Notes", said to a workflow or to what a phone or an agent asked for. The person's own request has done them by now.
        if !queued.isEmpty, !Task.isCancelled, !outcomes.isEmpty {
            // What they said while an agent's task ran is theirs: it is done however that ended, and isn't in what the agent can read.
            // What an AI step heard too late is done in any case, and the rest along with it, in the order they said it.
            if forAgent || instead != nil || outcomes.allSatisfy(\.ok) {
                instead = (allTheirs.joined(separator: " and then "), queuedAloud)
            }
            else { outcomes += queued.map { .failed(Said("Not done, as what came before it didn’t work: “\($0)”")) } }
        }
        job = nil; run = nil; touch.stop(); resume(); queued = []; steering = false; inWorkflow = false; stillBusy = false
        // The person started this themselves, here at the Mac: not an agent, a phone, Siri, a link or a schedule.
        let person = asker == nil && !scheduled && ["typed", "spoken", "workflow"].contains(via)
        if wentTo != 0, let a = NSRunningApplication(processIdentifier: wentTo), !a.isTerminated { target = wentTo; appName = a.localizedName ?? appName }
        wentTo = 0
        record(outcomes, agentID: agentID, run: lastRun); lookForUndo(); lastPid = target; lastDone = Date(); lastOutcomes = outcomes
        // It ends with a question of its own, so what is said next is the answer to that, and not to "Was that for me?".
        if waiting, doubt?.asks == true { doubt = nil; settled = Date() }
        area = nil; areaIn = nil; engine.region = nil; engine.area = nil
        if scheduled, outcomes.isEmpty { via = "typed"; close(); return }      // its countdown was called off
        // The ring and note point at one moment of the screen, so they go when the task ends. If its last step was left
        // undone they stay half a minute more, so the person can still find the thing, then go by themselves.
        if outcomes.last?.onlyShown == true {
            marksOff = Task { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled { clearMarks(drawings: false) } }
        } else { clearMarks(drawings: false); ring.arrow.end(Ending(outcomes, waiting: waiting)) }
        // Longer beside a long answer. After something that didn't work it would only be puzzling.
        if outcomes.last?.ok == true { drawings.leave(after: min(90, max(Marks.stays, Double(outcomes.map(\.message).joined().count) / 12))) } else { drawings.clear() }
        var shown = outcomes.map(Line.init)
        if noAI, asker == nil, !shown.isEmpty { shown[shown.count - 1].needsAI = true }      // not for a phone or another AI: they can't press it
        noAI = false
        if let why = lostEar { shown.append(Line(.failed(why))); lostEar = nil }      // why it no longer listens
        lines = earlier + shown; earlier = []; current = ""
        let next = instead; instead = nil
        // The task asks them something, so it isn't finished yet, and what they said yes to waits on.
        let after = next == nil && !waiting && !upNext.isEmpty
        if leaving, next == nil, !after { leaving = false; lines = []; waiting = false; offer = nil; drawings.clear(); return }
        leaving = false
        // The panel stays, with a box to reply or ask for the next thing. With that setting off, or after an agent's
        // request, it closes by itself once a step has worked.
        thread = !talking && person && (Preferences.stayOpen || waiting)
        if thread { text = "" }
        if !draft.isEmpty, !talking { thread = true; text = draft }      // their own words wait in the box again
        draft = ""
        phase = .finished
        show(keys: false)
        let words = Self.spoken(outcomes.map(Apps.short))
        reading = false
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: outcomes.map(\.message).joined(separator: ". "), .priority: NSAccessibilityPriorityLevel.high.rawValue])
        if fixAI, person, !Self.quiet { fixAI = false; showSettings(tab: 1, fix: Preferences.missing()) }
        if talking {
            if !unclear || wasSurely { attention.heed() }
            if let next { take(next.text, surely: true); return }
            if after { beginNext(after: outcomes, words); return }
            if forAgent { small = outcomes.allSatisfy(\.ok); return }
            answerAloud(outcomes, words); return
        }
        if let next { retarget(); self.next(next.text, spoken: next.spoken); return }
        if after { beginNext(after: outcomes, words); return }
        // What an agent asked for isn't read out: the person asked for nothing, and may not even look.
        if Preferences.speaks, !forAgent { Task { await tell(words) } }
        if byName, person { leave(after: Reading.time(outcomes, waiting: waiting, offer: offer != nil)); return }
        let answered = outcomes.contains { if case .answer = $0 { return true }; return false }
        if !thread, outcomes.allSatisfy(\.ok), !answered, offer == nil { hiding = Task { try? await Task.sleep(for: .seconds(2.5)); if !Task.isCancelled { close(drawings: false) } } }
    }

    /// Begins with what they said yes to while the task before it ran. What that came to stays on the panel, and is read out as it would have been.
    private func beginNext(after outcomes: [Outcome] = [], _ words: String = "") {
        guard !upNext.isEmpty else { return }
        let t = upNext.removeFirst(), before = lines, asks = doubt
        // A "never mind" from now on is about the task, and ends it.
        if taken?.text == t { taken = nil }
        waiting = false; filling = nil
        if talking { take(t, surely: true) } else { retarget(); next(t, spoken: true) }
        if job != nil { earlier = before; lines = before; if talking, doubt == nil { doubt = asks } } else { lines = before + lines }
        let done = outcomes.allSatisfy { if case .worked = $0 { return true }; return false }
        if outcomes.isEmpty || words.isEmpty { return }
        if !done, talking { small = false; shrink(after: 9) }
        if Preferences.speaks || (talking && !done) { telling = Task { await tell(words) } }
    }

    /// What to say out loud: the answer, else what went wrong, else what was done last.
    static func spoken(_ o: [Outcome]) -> String {
        let answers = o.compactMap { if case .answer(let s) = $0 { return s.text }; return nil }
        if !answers.isEmpty { return answers.joined(separator: " ") }
        if let bad = o.first(where: { !$0.ok }) { return bad.message }
        return o.last?.message ?? ""
    }

    /// The loudspeaker beside a result: reads it out loud, also when "Play responses out loud" is off. Again: stops.
    func readAloud() {
        if reading { reading = false; mouth.stop(); return }
        let words = Self.spoken(lastOutcomes.map(Apps.short))
        guard !words.isEmpty else { return }
        reading = true
        Task { await mouth.say(words); reading = false }
    }

    // MARK: conversation
    /// The shortcut was let go and LordMouse is to go on listening: what was said is the first request of a conversation.
    private func listenOn(_ said: String, but trouble: Talk.Trouble? = nil) {
        close(); startTalking()
        if talking, let trouble { current = trouble.said.text }
        guard talking, !said.isEmpty else { return }
        understood(said, sure: 1, own: false, held: true)
    }

    /// Listens, acts on each phrase as soon as the person pauses, answers out loud, and listens on. The microphone stays
    /// on until it ends, so "stop" gets through while LordMouse is working or talking.
    /// `aloud`: it was asked for from across the room, so it says that it listens.
    func startTalking(aloud: Bool = false) {
        let joins = canJoin
        guard !talking, joins || mayStart() else { return }
        guard refresh() else { showSetup(); return }
        guard canHear, hasSpeech else { showVoiceStep(); return }
        hiding?.cancel(); mouth.stop(); byName = false
        if joins { join(); return }
        let goesOn = phase == .finished && thread
        if goesOn { retarget() } else { begin(); if recent.open() == nil { agent?.forget() } }
        talking = true; doubt = nil; settled = nil; taken = nil; upNext = []; earlier = []; attention = Attention(); instead = nil; patience = .init(); heard = ""; partial = ""; text = ""; level = 0; said = ""; small = false
        shrink(after: 4)
        phase = .listening; show(keys: false)
        Usage.count(.conversation)
        openEar()
        if aloud { Task { await mouth.say(String(localized: "Listening.", comment: "Said out loud when a conversation begins")) } }
    }
    private func openEar() { let before = ear; press = nil; turning = false; ear = Task { await before?.value; await listen() } }

    /// Half a sentence, as when the person stopped to think: "open Chrome and". It waits a moment for its other half.
    private struct Half { let said: String, sure: Float, from: Date; let until = Date().addingTimeInterval(2.5) }
    private func listen() async {
        hearsEnglish = await Voice.listeningFor() == "en"
        turning = true
        do { try await voice.begin(hints: [Wake.name] + Talk.mustHear + hints(), keeps: OwnKey.inUse != nil); try voice.startMicrophone() }
        catch {
            await voice.cancel()
            if talking { stopHearing(error) }
            return
        }
        turning = false
        // `already`: what was heard of the next phrase while the one before was with somebody else's server.
        // `early`: a press from while it turned to this phrase, so nothing had to be cut off for it. Any later one gets a phrase of its own.
        var half: Half?, already = "", early = press?.at
        while talking, !Task.isCancelled {
            var last = "", since = Date(), own = false, halted = false, began = Date(), breaths = Talk.Breaths(), ticks = 0, over = "", quick = false, cut = false, answered = "", near = ""
            partial = already; already = ""
            if let early, press?.at == early { press?.began = true }
            while talking, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                let now = partial, saying = mouth.saying, new = now != last
                if new {
                    // A phrase that begins while LordMouse talks, or just after, may be its own voice in the microphone.
                    if last.isEmpty { own = press == nil && mouth.overOwnVoice; began = voice.began(); if job == nil, !own { retarget(); warmUp() } }
                    last = now; since = Date(); heard = own ? "" : (half.map { $0.said + " " } ?? "") + now
                    // Only words that mean stop or wait cut LordMouse off while it talks.
                    let words = Wake.called(now, busy: job != nil) ?? now
                    quick = Quick.atOnce(words)
                    // Before the answers below: a "stop" ends all it was about to say, and not only the question.
                    if mouth.speaking, Talk.interrupts(words) || Talk.halts(words, over: saying) { mouth.stop() }
                    // They don't wait for the end of an answer: enough words that aren't its own are theirs. A yes over its voice never counts.
                    if own, !isAsking, !saying.isEmpty, Talk.theirs(words, over: saying) != nil { own = false; over = saying; quietForThem() }
                    // Nor do they wait for the end of a question. Before something risky a no counts, and a yes only makes it quiet: it has to be said again.
                    else if own, !saying.isEmpty, case let by = mouth.near(since: began), Talk.cutsIn(words, over: saying, near: by) {
                        if answered.isEmpty { answered = saying; near = by }
                        if isAsking, Talk.firstAnswer(words) == true || Talk.yesOver(now, saying) { yesHint = .unsure }
                        quietForThem()
                    }
                    // "Stop" counts at once, without waiting for the pause after it. So does "Stop! Open Calculator."
                    // A "never mind" to "Was that for me?" isn't one.
                    if !halted, job != nil, own || !isForTheQuestion(words, from: began), Talk.halts(words, over: own ? saying : "") || (!own && askedAfterStop(words) != nil) { halted = true; stopNow(began) }
                }
                // With other people talking the phrase goes on and on, so what they say is looked at breath by breath: "He told me. Stop! And then …"
                if !halted, job != nil, !own, !last.isEmpty, press == nil, !isForTheQuestion(last, from: began) {
                    let quiet = Date().timeIntervalSince(since) > 0.25 && voice.phraseOver(pause: 0.3, sinceWords: 0)
                    if new || quiet {
                        if breaths.stops(last, quiet: quiet) { halted = true; stopNow(began) } else if quiet { breaths.breath(last) }
                    }
                }
                // "Was that for me?" says nothing about whether what comes next is for it.
                if mouth.speaking, !asksAloud { attention.goesOn(); spokeAt = Date() }
                if heldForDoubt, doubt == nil || Date() > holdUntil { letGo() }
                ticks += 1
                // macOS tells when the screen locks. This is for when it doesn't.
                if ticks % 10 == 0, !Unseen.on, Screen.locked { stopsListening(); break }
                // Who wants it to keep listening ends it themselves.
                if !Preferences.keepsListening, press == nil, let why = attention.over(state, hearing: !last.isEmpty || half != nil) { partWays(why); break }
                // With the shortcut held they say when it is over, and what they said before that is no part of it.
                if let p = press {
                    if p.gone || (!p.began && p.isHold) { half = nil; cut = true; break }
                    if p.isHold, job != nil, !paused, !stopping, !isAsking { pause(String(localized: "Listening…")) }
                    if let up = p.up, Date().timeIntervalSince(up) >= Self.tail { break }
                    if p.isHold { continue }
                }
                // The other half of the sentence didn't come. In a room that is never quiet it doesn't wait for that.
                if last.isEmpty, let h = half, Date() > h.until, voice.phraseOver(pause: 0.5, sinceWords: Date().timeIntervalSince(h.until)) {
                    half = nil; heard = ""
                    understood(h.said, sure: h.sure, own: false, from: h.from)
                }
                // A pause ends what you're saying. Its own voice ends sooner, so the person's next words start afresh. So does a stop with nothing after it.
                // "Scroll down" is done as soon as they are quiet, as long as nobody else can be heard.
                let sure = quick && !own && job == nil && half == nil && Date().timeIntervalSince(since) > 0.3 && !attention.peopleAbout() && !Media.playing
                let pause = halted && !saysMore(last) ? 0.2 : sure ? 0.4 : own && !mouth.speaking ? 0.5 : 1.2
                if !last.isEmpty, voice.phraseOver(pause: pause, sinceWords: Date().timeIntervalSince(since)) { break }
            }
            guard talking, !Task.isCancelled else { break }
            do {
                turning = true
                let (words, how) = try await voice.next(hints: [Wake.name] + Talk.mustHear + hints(), keeps: OwnKey.inUse != nil)
                turning = false; early = press?.at; heard = ""
                let onTheWay = voice.wasOnTheWay
                hearsEnglish = await voice.heardIn() == "en"
                guard talking, !Task.isCancelled else { break }
                // Esc, or what was said before the keys went down. What comes now is what counts.
                if cut { if press?.gone == true { press = nil; goOnAfterHold() }; continue }
                if let p = press, p.began, p.up != nil {
                    press = nil; partial = ""; heard = words
                    let theirs = halted ? nil : await wordsFromOwnKey(since: p.at) { [self] in talking && press == nil }
                    guard talking, !Task.isCancelled else { break }
                    already = partial; heard = ""
                    heldWords(theirs ?? words, theirs != nil ? 0.9 : isAsking && Talk.wavered(onTheWay, to: words) ? Talk.unsure : how, p, halted: halted); continue
                }
                var said = words.trimmingCharacters(in: .whitespacesAndNewlines), sure = how
                if !over.isEmpty { said = Talk.theirs(said, over: over) ?? said }
                // "Yeset", and then "yes": before something risky that has to be said again.
                if isAsking, Talk.wavered(onTheWay, to: said) { sure = Talk.unsure }
                // A voice from far away that it isn't sure of: it shows what it caught, and does nothing.
                if !own, !halted, !isAsking, Wake.called(said, busy: job != nil) == nil, Talk.tooFaint(said, peak: voice.lastPeak, sure: how) {
                    if job == nil { current = Talk.Trouble.unsure(said).said.text }
                    continue
                }
                // An answer that didn't wait for the end of the question. Anything risky that comes of it is asked about by itself.
                var answers = false
                if own, case let says = answered.isEmpty ? mouth.saying : answered, !says.isEmpty,
                   let t = Talk.answerOver(said, over: says, near: near.isEmpty ? mouth.near(since: began) : near), Talk.beginsWithAnAnswer(t) {
                    if isAsking { if !Talk.holdsBack(said), Talk.firstAnswer(t) == false { said = "no" } }
                    else if doubt.map({ $0.asks && began >= $0.at }) == true || (waiting && phase == .finished && began >= lastDone) {
                        if Talk.unsureAnswer(t, sure: sure) {
                            if let d = doubt, d.asks, d.how != .byName { asksAnew(d, .again) } else { current = String(localized: "I’m not sure I heard a yes. Say it again.") }
                            continue
                        }
                        said = t; own = false; answers = true
                    }
                }
                // "Send it to … no, stop" takes the first half back. Its own voice, or a sound that was no words, isn't the other half.
                if let h = half, !own, !said.isEmpty {
                    half = nil
                    let back = halted || Talk.takesBack(h.said, said)
                    // Nothing was begun yet, so that was all there is to stop.
                    if back, job == nil, !saysMore(said), !Talk.endsListening(said) { attention.heed(); continue }
                    if !back { said = h.said + " " + said; sure = min(sure, h.sure); began = h.from }
                }
                if hearsEnglish == true, !own, !halted, !isAsking, !answers, Talk.dangling(said) { half = Half(said: said, sure: sure, from: began); heard = said + " …"; continue }
                understood(said, sure: sure, own: own, from: began, halted: halted, answers: answers)
                if let h = half { heard = h.said + " …" }
            } catch {
                guard talking else { break }
                if await hearsAgain() { turning = false; early = press?.at; half = nil; continue }
                if talking { stopHearing(error) }
                break
            }
        }
        await voice.cancel()
        level = 0; heard = ""; turning = false
    }

    private var isAsking: Bool { if case .asking = phase { return true }; return false }
    /// A stop that counts before they are done talking.
    private func stopNow(_ from: Date) { attention.goesOn(); if job != nil { halt(from) } else { answer(false) } }
    /// Whether more was said after the stop: then that is heard out.
    private func saysMore(_ said: String) -> Bool { (Talk.pastTheStop(said) ?? Talk.stopInside(said))?.contains { $0.isLetter || $0.isNumber } ?? false }

    /// What the conversation is waiting for, for when it ends by itself.
    private var state: Attention.State {
        if isAsking { return .busy }
        if job != nil { return paused && !stopping && !heldForDoubt && pausedBy != Self.usingTheMac ? .paused(since: pausedAt) : .busy }
        return waiting ? .answering : .waiting
    }
    /// It stops listening by itself, and says why.
    private func partWays(_ why: Attention.End) {
        switch why {
        // Nobody answers its question, so what they said yes to before that is done now.
        case .nobody where waiting && !upNext.isEmpty: attention.heed(); beginNext()
        case .nobody: endTalking(String(localized: "Nobody spoke for a while, so I’ve stopped listening. Start a conversation to talk again."), stays: true)
        case .notForMe: endTalking(String(localized: "I’ve stopped listening: that wasn’t for me."), stays: true)
        // The task goes on waiting, with its buttons, and the microphone doesn't.
        case .stillPaused:
            hangUp()
            pausedBy = String(localized: "Still paused. I’ve stopped listening."); current = pausedBy!
            show(keys: false); announce(current)
        }
    }

    /// What is left to look at of a phrase with a stop in it, or a no to "Was that for me?".
    private struct Rest { let surely: Bool; var first = false, stop = true }

    /// A finished phrase acts at once, by what LordMouse is doing. `from`: when they began to say it. `halted`: a stop in it has counted
    /// already. `held`: it was said with the shortcut held. `rest`: it is what was said after a stop.
    /// `answers`: they answered while LordMouse was still reading its question out.
    private func understood(_ whole: String, sure: Float, own: Bool, from: Date = Date(), halted: Bool = false, held: Bool = false, rest: Rest? = nil, answers now: Bool = false) {
        // What is left of an answer to that question can't be its own voice any more.
        phraseFrom = now || rest != nil ? .distantFuture : from
        let saying = held || now ? "" : mouth.saying
        var mode = Talk.Mode.idle
        if isAsking { mode = .asking } else if job != nil { mode = .working } else if !saying.isEmpty { mode = .speaking }
        let busy = mode == .asking || mode == .working
        // "Hey LordMouse, stop" and "stop, LordMouse" are "stop", and surely for LordMouse, whoever else is talking.
        let called = own ? nil : Wake.called(whole, busy: busy)
        let surely = held || called != nil || rest?.surely == true
        let said = mended(called ?? whole)
        if surely, !said.contains(where: { $0.isLetter || $0.isNumber }) { mouth.stop(); heed(surely: true); return }      // its name and nothing more: they want it to listen
        if !own, Wake.closesIt(whole) || (called != nil && Wake.closesIt(said)) { closeAsAsked(); return }
        // Its own "Was that for me?", written down after it went on to say something else.
        if !held, let at = askedAloud, phraseFrom < at.addingTimeInterval(0.7), Talk.wasForMe(said) == nil, Talk.isEcho(said, of: askedWords) {
            // "Was that for me? Yes", all in one: the last of it is theirs.
            if let t = Talk.answerOver(said, over: askedWords, near: askedWords), Talk.beginsWithAnAnswer(t) { understood(t, sure: sure, own: false, from: from, answers: true) }
            return
        }
        // While a password is being typed, what is said is nobody's business: only a yes, a no and a stop count.
        if Policy.secureInput, Agent.cursorInPassword(target), Talk.answer(said) == nil, Talk.order(said) == nil, Talk.stopInside(said) == nil { return }

        // The no to "Was that for me?", or a "never mind" to what a yes to it was about. The task goes on. What comes after it is heard by itself.
        if !own, !halted, !held, let about = notTheTask(from, surely: surely, said), let left = Talk.turnsAway(said) {
            switch about { case .question: itWasnt(); case .yes(let t): takeBack(t); case .gone: break }
            // "No, carry on." A task that was told to wait goes on then, unless somebody else can have said so.
            if surely || !attention.peopleAbout(), paused, pausedBy != Self.usingTheMac, Talk.saysGoOn(said) { resume() }
            if left.contains(where: { $0.isLetter || $0.isNumber }) { understood(left, sure: sure, own: false, from: from, rest: Rest(surely: surely, stop: false)) }
            return
        }

        // "He told me yesterday. Stop! And then we went home." and "Stop! Open Calculator." What comes after the stop is something said after one.
        let cut = attention.justCut(ending: stopping), inTime = halted || (cut && from <= attention.stoppedAt)
        if !own, !held, rest?.stop != true, busy || inTime {
            let inside = Talk.stopInside(said), first = inside == nil && !(waiting && phase == .finished) ? askedAfterStop(said, stopped: halted) : nil
            if let more = inside ?? first {
                let then = { [self] in if more.contains(where: { $0.isLetter || $0.isNumber }) { understood(more, sure: sure, own: false, from: from, rest: Rest(surely: surely, first: first != nil)) } }
                if busy, !inTime { heed(surely: surely); stopAnd(from, then) } else { then() }
                return
            }
        }
        if halted, Talk.halts(said, over: saying) || Talk.stopsAll(said), !Talk.ends(said) { return }

        if case .asking(let q) = phase { settle(reply(said, q, sure: sure, own: own, surely: surely, from: from, saying: saying), said, from); return }
        if !own {
            // "Pause" by itself is about what is playing, unless LordMouse is the one talking or working.
            if mode == .idle, !(waiting && recent.wantedWords() != nil), surely || sure == 0 || sure >= 0.45, let a = Media.asked(said, alone: true), Media.can(a) {
                attention.heed(surely: surely)
                lines = []; via = "spoken"; self.said = said; Usage.count(.spoken); wasSurely = surely
                text = Media.asked(said) != nil ? said : a.words; submit()
                return
            }
            if !surely, Talk.fromSound(said, sure: sure), Media.playing { return }
        }
        // When LordMouse has just asked something, a single word can be the whole answer.
        let question = waiting && phase == .finished ? lastOutcomes.reversed().compactMap { o -> String? in if case .answer(let s) = o { return s.text }; return nil }.first : nil
        if !own, let d = doubt, answers(d, said, mode: mode, sure: sure, surely: surely, from: from) { return }

        let about = attention.peopleAbout(), intent = Talk.route(mode, said, speaking: saying, own: own, sure: surely ? 1 : sure, question: question)
        // "Wait." And after a breath: "What are you doing?" It has stopped for them to look, and waits on.
        if mode == .working, !own, !surely, paused, pausedBy != Self.usingTheMac, !(about && heldForDoubt), Talk.wonders(said) { heldForDoubt = false; heed(); return }
        switch intent {
        case .request(let t), .steer(let t):
            // "LordMouse, thank you": there is nothing to do.
            if surely, !held, question == nil, Meant.byWords(t, english: hearsEnglish ?? false) == .nothing, !Meant.greets(t) { mouth.stop(); heed(surely: true); return }
            // "Stop … don't do that": it has stopped. And "cancel that", for a task that was done before the word was out.
            if question == nil, cut || from < lastDone, Talk.holdsBack(t) || Meant.turnsDown(t) || (cut && Meant.leftOfAStop(t)) { heed(surely: surely); return }
            if !own, !surely, !isForMe(t, heard: said, mode: mode, sure: sure, asked: question != nil, from: from, cut: cut, first: rest?.first == true) { return }
            if surely { heed(surely: true) }
        case .ignore, .end, .leave, .yes, .no: break
        // "I changed my mind" and "go on" may be for whoever else is talking.
        case .stop where !surely && about && (Talk.onlyNo(said) || Talk.mildlyStops(said)): break
        case .pause where !surely && about && !Talk.plainlyWaits(said): break
        case .resume where !surely && about: break
        case .pause: heldForDoubt = false; heed(surely: surely)      // it goes on waiting, for them now
        default: heed(surely: surely)
        }
        switch intent {
        case .yes, .no: break      // only to a question, see `settle`
        // One phrase is one stop, and it doesn't end the conversation as well, unless it says so.
        case .stop where rest?.stop == true, .leave where rest?.stop == true: break
        case .end where rest?.stop == true && !surely && !Talk.endsListening(said): break
        // "Bye" and "that's it" may be about anything that goes on in the room. That is no reason to give up a task: it asks.
        case .end where mode == .working && !surely && !(about ? Talk.endsListening(said) : Talk.endsPlainly(said)): wonder(said, about ? .byName : .asks)
        case .end: endTalking(String(localized: "Okay, I stopped listening.")); sayBye()
        case .stop where !surely && about && Talk.onlyNo(said): if Talk.beginsWithAWait(said) { hold() }
        case .stop where !surely && about && Talk.mildlyStops(said): wonder(said, .byName)
        case .stop where stopping && !Talk.stopsAll(said): break      // a "no" says nothing new
        case .stop: halt(from)
        case .quiet: mouth.stop()
        case .leave where from < lastDone: heed(surely: surely); mouth.stop()
        // "Which Rosa do you mean?" "Never mind." What they said yes to before that is still done.
        case .leave where waiting && !upNext.isEmpty && Talk.letsItBe(said): beginNext()
        case .leave: endTalking(); sayBye()
        case .pause where !surely && about && !Talk.plainlyWaits(said): if !paused { wonder(said, .byName) }
        case .pause: hold()
        case .resume where !surely && about: if paused { wonder(said, .byName) }
        case .resume: if !surely, !paused, Talk.answer(said) == true { attention.saidYes() }; resume()
        case .steer(let t):
            // "Open Calculator", while an AI does something else for them: nobody should have to say "stop" first.
            // Said once more, it still comes after this one.
            if upNext.contains(where: { Language.norm($0) == Language.norm(t) }) { comesAfter(t); return }
            if !own, surely || !(attention.among(Date(), 1) || Media.playing), takesOver(t, heard: said) {
                // What they had said yes to before comes after this one. Only a stop takes that away.
                let kept = upNext
                stopAnd(from) { doNext(t, spoken: true) }; upNext = kept; return
            }
            change(t, sure: sure, from: from)
        case .request(let t): take(t, surely: surely)
        case .ignore:
            // Too little to go on, and not its own voice: say what was caught instead of guessing or asking the AI.
            if !own, mode == .idle, !said.isEmpty, !Talk.holdsBack(said) { current = String(localized: "I only caught “\(said)”. Say the whole request, like “open Calculator”.") }
        }
    }

    private func heed(surely: Bool = false) { attention.heed(surely: surely); doubt = nil; settled = nil; taken = nil }

    private func takesOver(_ t: String, heard: String) -> Bool { running != nil && isAnother(t, heard: heard) }
    /// Whether it is another request altogether, and no change of the one under way.
    private func isAnother(_ t: String, heard: String) -> Bool {
        guard !stopping, let english = hearsEnglish else { return false }
        return Meant.beginsAnew(Meant.withNow(t, heard: heard), english: english) && Meant.byWords(t, english: english) >= .likely && !Meant.holds(request, t)
    }

    /// What words come to while a question waits. The rules are in `Talk.reply`: only a plain yes that can only be the person's says yes.
    private func reply(_ said: String, _ q: Engine.Question, sure: Float, own: Bool, surely: Bool, from: Date, saying: String = "") -> Talk.Reply {
        var m = Talk.Asked()
        // LordMouse reads its question out first. A yes from before the question was about something else.
        m.after = from < askedAt ? -1 : max(0, from.timeIntervalSince(max(askedAt, spokeAt)))
        m.sure = sure; m.own = own; m.surely = surely; m.needsButton = q.needsButton
        m.playing = !surely && Media.playing; m.people = attention.peopleAbout(); m.yesBefore = attention.yesBefore()
        return Talk.reply(said, Talk.route(.asking, said, speaking: saying, own: own, sure: sure), asked: [q.said.english, q.action], m)
    }
    private func settle(_ r: Talk.Reply, _ said: String, _ from: Date) {
        switch r {
        case .yes: heed(); answer(true)
        case .no: heed(); answer(false)
        // "Stop" is meant for the whole task, and not only for what was asked.
        case .stopAll: heed(); if job != nil { stopHere(from) } else { answer(false) }
        case .end: if talking { endTalking() } else { stop(from) }
        case .hint(let h): yesHint = h
        case .talk: attention.peopleSpoke(); if Talk.yesToSomebody(said) { yesHint = .plainly }
        case .nothing: break
        }
    }

    private func take(_ t: String, surely: Bool = false) {
        mouth.stop(); retarget(); wasSurely = surely; asker = nil
        lines = []; text = waiting ? t : askedAfterStop(t, stopped: true) ?? t; said = text; via = "spoken"; Usage.count(.spoken); submit()
    }
    /// Nil until the microphone has begun: then nothing is taken for another request.
    private var hearsEnglish: Bool?

    /// Whether words in a conversation were for LordMouse. If that is doubtful it asks, and if they weren't it shows that it left them alone.
    /// `cut`: a task was stopped a moment ago. `first`: these words came right after that stop, in the same breath.
    private func isForMe(_ t: String, heard: String, mode: Talk.Mode, sure: Float, asked: Bool, from: Date, cut: Bool, first: Bool) -> Bool {
        guard Preferences.tellsPeople, let english = hearsEnglish else { heed(); return true }
        var m = Meant.Moment()
        m.asked = asked; m.justNow = first || (!cut && from.timeIntervalSince(attention.heeded) < 15); m.more = Meant.goesOn(t)
        m.told = lines.contains { $0.icon == "text.bubble.fill" }
        m.people = attention.among(Date(), 1); m.among = attention.among()
        let atWork = mode == .working && !cut
        m.atWork = atWork ? running != nil && !paused : nil
        m.waits = mode == .working && paused && pausedBy != Self.usingTheMac
        m.sure = sure == 0 ? 1 : sure      // 0: this recognizer doesn't tell
        // A workflow by its name, or a number that is on screen, can only be for LordMouse. Right after a stop, a thing by itself may be the rest of that sentence.
        var words = badges.showing && Int(t) != nil || Workflows.named(t) != nil || (left.latest() != nil && Unfinished.asks(t) == .named) ? .sure : Meant.byWords(t, english: english)
        if cut { words = Meant.afterAStop(t, words) }
        var verdict = Meant.weigh(words, m)
        // "No, the other one" is against what it does, and so is "don't touch it" as long as nobody else is talking. "No, I don't" is what people
        // say to each other. Plain steps only stop, whoever else is talking: holding back does no harm. An AI at work is told.
        if atWork, verdict != .act, Talk.refuses(t), words >= .unsure || (!m.people && Talk.notToDo(t)) {
            let tell = running == nil || (m.more && !m.people) || (!m.among && Talk.notToDo(t))
            verdict = tell && !m.waits ? .act : m.people ? .press : .ask
        }
        // It could make nothing of what they said last, so this is most likely the same in other words. Once: what goes on and on is a film, or people.
        if verdict == .ask, mode != .working, !cut, m.more, !m.people, Date().timeIntervalSince(unclearAt) < 20, !Media.playing { unclearAt = .distantPast; verdict = .act }
        // "Don't tell her" and "Wait, the other one" are most likely for somebody else. If they were about the task, nobody should have to wonder.
        if verdict == .leave, atWork, !m.among, Talk.tellsNotTo(t) || Meant.complains(t) || (words >= .unsure && Talk.beginsWithAWait(t)) { verdict = .press }
        let kept = Meant.withNow(t, heard: heard)
        switch verdict {
        case .act: heed(); if words == .unsure, !atWork, !asked { attention.saidYes() }; return true
        case .pass: if Talk.answer(t) == true { attention.saidYes() }; return Meant.greets(t) && mode == .idle
        // A yes to "Can you hear me?" is most likely somebody else's.
        case .ask: wonder(kept, Meant.yesOrNo(heard) ? .byName : .asks, afterStop: cut)
        case .press: wonder(kept, cut ? .leaves : .byName)
        case .leave: if words <= .about { attention.peopleSpoke() }; wonder(kept, .leaves)
        }
        return false
    }
    private func wonder(_ t: String, _ how: Talk.Wonder, afterStop: Bool = false) {
        // A song's words never end, and nobody is to be asked about each line of it.
        if Media.playing { return }
        // Words from while it asked that out loud may be its own, however they were written down. They don't take the place of what it asks about,
        // and it doesn't ask about them again and again.
        if let at = askedAloud, phraseFrom < at.addingTimeInterval(0.7), doubt?.asks == true || settled.map({ Date().timeIntervalSince($0) < 6 }) == true { return }
        if job == nil { attention.stray(asks: how != .leaves) }
        if how == .leaves, job != nil { return }
        let d = Doubt(text: t, how: how, afterStop: afterStop)
        doubt = d; settled = nil
        if how == .asks { small = false; shrink(after: 12) }
        // The task goes on while it asks. But a "wait" may be about what it does right now, so it waits a moment for the answer, and longer for
        // "Wait, don't send it". With others talking only when more of it sounds like that.
        if job != nil, !paused || heldForDoubt, !stopping, Talk.beginsWithAWait(t), !attention.peopleAbout() || Talk.waitsAndRefuses(t) {
            let long = Talk.notToDo(t), before = heldForDoubt ? holdUntil : .distantFuture
            pause(String(localized: "Waiting a moment…")); heldForDoubt = true
            holdUntil = long ? Date().addingTimeInterval(Self.doubtFor) : min(before, Date().addingTimeInterval(4))
        }
        goes(d)
    }
    /// The question doesn't stay for ever. The time to answer begins when it has been asked.
    private func goes(_ d: Doubt) { Task { await askAloud(d); try? await Task.sleep(for: .seconds(d.asks ? Self.doubtFor : 8)); if doubt?.id == d.id { if d.asks { itWasnt() } else { doubt = nil; letGo() } } } }
    private static let doubtFor = Attention.toAnswer

    /// Whether it asks out loud now: with responses read out, and not into what others say, a song, live voice or the question before a risky step.
    private var mayAskAloud: Bool { Preferences.speaks && talking && !isAsking && !inLive && !away && !attention.peopleAbout() && !Media.playing }
    /// Asks out loud what the panel asks. What is being read out just now is heard to its end first, and so is the person. Returns when that has been
    /// said, or at once when it isn't.
    private func askAloud(_ d: Doubt) async {
        guard let words = d.aloud else { return }
        func stands() -> Bool { talking && doubt?.id == d.id }
        var waited = 0
        while stands(), mayAskAloud, mouth.speaking || asksAloud || !heard.isEmpty || press != nil {
            // In a room that is never quiet it isn't asked minutes later: then it only shows.
            if mouth.speaking { stillAsks() } else { waited += 1; if waited > 100 { return } }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard stands(), mayAskAloud else { return }
        if d.how == .asks { small = false; shrink(after: 12) }
        let id = d.id, began = Date()
        askingAloud = id; askedWords = words; askedAloud = began
        Task { await mouth.say(words); if askingAloud == id { askingAloud = nil } }
        while askingAloud == id {
            // It has its answer, or something else took its place: nobody needs to hear the rest. Nor does it wait for a voice that never ends.
            if !stands() || Date().timeIntervalSince(began) > 10 { askingAloud = nil; mouth.skip(); return }
            askedAloud = Date(); stillAsks()
            try? await Task.sleep(for: .milliseconds(50))
        }
        // What waited for the end of it is read out now, and they may listen to that before they answer.
        try? await Task.sleep(for: .milliseconds(200))
        while stands(), mouth.speaking || toTell > 0 { stillAsks(); try? await Task.sleep(for: .milliseconds(100)) }
    }
    /// Nothing ends before they had the time to answer. "Wait, don't send it" keeps the task waiting for as long as it asks.
    private func stillAsks() {
        attention.asksAloud()
        if heldForDoubt, holdUntil > Date().addingTimeInterval(5) { holdUntil = Date().addingTimeInterval(Self.doubtFor) }
    }
    /// Says something that came of a task. "Was that for me?" is short, and is heard to its end first.
    private func tell(_ words: String) async {
        let stops = mouth.stops
        toTell += 1; defer { toTell -= 1 }
        if asksAloud {
            untold = words; defer { untold = "" }
            while asksAloud, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            // Nor into their answer: it would be written down as part of it. The words come up to two seconds after the sound, so it goes by both.
            let asked = Date(), until = asked.addingTimeInterval(8)
            func answering() -> Bool { !partial.isEmpty || !heard.isEmpty || (voice.isOpen && (Date().timeIntervalSince(asked) < Self.toBegin || !voice.phraseOver(pause: Self.toBegin, sinceWords: 0))) }
            while answering(), Date() < until, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
        }
        // Told to be quiet meanwhile, or busy with something new.
        if mouth.stops == stops { await mouth.say(words) }
    }
    /// So long it is quiet after the question before anything else is read out.
    private static let toBegin: TimeInterval = 1.5
    /// Somebody answers while it still talks. What a task came to meanwhile is read out after that question all the same, also when the words
    /// of the answer only come in once the question is over.
    private func quietForThem() { if asksAloud || !untold.isEmpty { mouth.skip() } else { mouth.stop() } }
    /// It heard something like a yes. It asks anew, and listens for as long as that takes.
    private func asksAnew(_ d: Doubt, _ how: Talk.Wonder) {
        let now = Doubt(text: d.text, how: how, afterStop: d.afterStop, first: d.first ?? d.at)
        doubt = now; attention.asksAgain(); goes(now)
        if heldForDoubt { holdUntil = Date().addingTimeInterval(Self.doubtFor) }
    }

    /// What a "never mind" is about, when that isn't the task under way: the question that shows, the same a moment after it has gone, or what a
    /// yes to it was about.
    private enum About { case question, gone, yes(String) }
    private func notTheTask(_ from: Date, surely: Bool = false, _ said: String) -> About? {
        // To something risky a no counts, unless they began to say it before that was asked.
        if isAsking, from >= askedAt { return nil }
        func just(_ at: Date) -> Bool { from.timeIntervalSince(at) < 6 }
        if let d = doubt { return d.asks && from.timeIntervalSince(d.at) > -3 ? .question : nil }
        if let s = settled, just(s) {
            if Talk.corrects(said) || (surely && Talk.letsItBe(said)) || (job == nil && waiting && from >= s) { return nil }
            return .gone
        }
        // Among people a "no" can be for one of them, and then it does nothing at all.
        if job != nil, let t = taken, just(t.at), !attention.peopleAbout() || surely || Talk.letsItBe(said) { return .yes(t.text) }
        return nil
    }
    private func isForTheQuestion(_ said: String, from: Date) -> Bool {
        guard doubt != nil || settled != nil || taken != nil, let left = Talk.turnsAway(said), notTheTask(from, said) != nil else { return false }
        return left.isEmpty || !(Talk.halts(left) || askedAfterStop(left) != nil)
    }
    /// It wasn't for LordMouse, or nobody said so: what was heard is dropped, and the task goes on.
    private func itWasnt() { doubt = nil; settled = Date(); letGo() }
    #if DEBUG
    /// For the app's own checks: a conversation without a microphone, and a phrase in it.
    func pretendTalking(_ on: Bool = true) { talking = on; hearsEnglish = on ? true : nil; attention = Attention(); doubt = nil; settled = nil; taken = nil; upNext = []; earlier = []; lines = []; waiting = false; askedAloud = nil }
    func pretendAsked(_ s: String, by who: String) { asker = who; via = who; text = s; request = s; lines = []; trail = []; current = s; phase = .working }
    /// A while has passed since anything was for LordMouse, so what comes next isn't taken to be for it because of that.
    func pretendLater() { attention = Attention(Date().addingTimeInterval(-20)) }
    /// This AI is at work on the task.
    func pretendRunning(_ a: Agent?) { running = a }
    func hears(_ said: String, ago: TimeInterval = 0) { understood(said, sure: 0.9, own: false, from: Date().addingTimeInterval(-ago)) }
    func wonders(_ said: String, ago: TimeInterval = 1) { askedAloud = nil; wonder(said, .asks); if let d = doubt { doubt = Doubt(text: d.text, how: d.how, id: d.id, at: Date().addingTimeInterval(-ago)) } }
    #endif
    /// The button for that. Not in the moment it comes up: that press was meant for what was there before.
    func leaveItAlone() { if let d = doubt, Date().timeIntervalSince(d.at) > 0.5 { itWasnt() } }
    private static func next(_ t: String) -> String { String(localized: "Next: \(t)") }

    /// Does this once the task under way has ended, whether or not that worked out: the two have nothing to do with each other.
    private func comesAfter(_ t: String) {
        letGo()
        if !upNext.contains(where: { Language.norm($0) == Language.norm(t) }) { upNext.append(t) }
        taken = (upNext.first { Language.norm($0) == Language.norm(t) } ?? t, Date())
        if !paused, phase == .working { current = Self.next(t) }
    }
    /// "Oh, never mind", right after a yes: what that was about isn't done after all.
    private func takeBack(_ t: String) {
        taken = nil; settled = Date()
        if [Self.next(t), String(localized: "Got it: \(t)"), String(localized: "After this: \(t)")].contains(current) { current = String(localized: "Carrying on…") }
        if let i = upNext.lastIndex(of: t) { upNext.remove(at: i) }
        else if let i = queued.lastIndex(of: t) { queued.remove(at: i) }
        else if !stopping { running?.takeBack(t) }
    }
    /// The answer to "Was that for me?". Only that question takes a yes said out loud, and not one that may be somebody else's.
    private func answers(_ d: Doubt, _ said: String, mode: Talk.Mode, sure: Float, surely: Bool, from: Date) -> Bool {
        var m = Talk.Aside()
        m.sure = sure; m.surely = surely; m.people = attention.peopleAbout(); m.playing = Media.playing; m.after = from >= d.at
        m.yesBefore = attention.yesBefore(); m.working = mode == .working; m.waits = mode == .working && paused
        switch Talk.isMine(said, about: d.text, d.how, m) {
        case .yes: itWasForMe(); return true
        case .no: itWasnt(); return true
        case .ask(let how):
            if how == .byName { attention.saidYes() }
            // Not for every "okay" of people who go on talking.
            if d.how != .byName { asksAnew(d, how) }
            return true
        case .nothing: return false
        }
    }
    /// The button beside those words.
    func itWasForMe() { if let d = doubt { doubt = nil; itWas(d.text, since: d.first ?? d.at) } }
    /// `since`: when it asked.
    private func itWas(_ t: String, since: Date) {
        attention.heed(surely: true); settled = nil; taken = nil
        guard job != nil else {
            // The task it was said to may have ended since. "I'm done" ends the conversation all the same.
            switch Talk.route(.idle, t, speaking: "", own: false, sure: 1) {
            case .end, .leave: endTalking()
            case .ignore, .quiet: break
            // What that task came to was to be read out after the question. It is, and stays on the panel, though this begins meanwhile.
            default:
                let before = lines, words = untold, came = lastDone > since
                take(t, surely: true)
                if came || !words.isEmpty { if job != nil { earlier = before; lines = before } else { lines = before + lines } }
                if !words.isEmpty { telling = Task { await tell(words) } }
            }
            return
        }
        if Talk.ends(t) { endTalking(); return }
        // It had to ask, so the task doesn't make way for another request: that is finished first, and then this is done.
        if isAnother(t, heard: t) { comesAfter(t); return }
        change(t, sure: 1)
        if job != nil, !stopping { taken = (Self.unnamed(t), Date()) }
    }

    static let carryOn = String(localized: "Carry on", comment: "A button: go on with the task that was interrupted")

    /// Ends a spoken request: says the answer, and listens on.
    private func answerAloud(_ outcomes: [Outcome], _ words: String) {
        // Spoken requests that keep getting nowhere mean it isn't hearing the person. It stops listening then,
        // rather than keep guessing, asking the AI and answering its own answers.
        let asked = lastRequest, unclear = unclear, playing = unclear && Media.playing
        let gotSomewhere = !unclear && (waiting || outcomes.isEmpty || outcomes.contains { if case .worked = $0 { return true }; if case .answer = $0 { return Language.isQuestion(asked) }; return false })
        let stopped = outcomes.contains(where: \.wasStopped)
        let verdict = patience.after(gotSomewhere: gotSomewhere, unclear: unclear, stopped: stopped, overSound: playing)
        // Nothing is said aloud about words it could make nothing of: they may have been somebody else's. It shows that, and listens on.
        // Who wants it to keep listening ends it themselves.
        let staysOn = verdict == .goOn || Preferences.keepsListening
        if staysOn, unclear, !playing, !wasSurely {
            let why = String(localized: "I couldn’t tell what to do with that.")
            small = true; lines = []; current = why; unclearAt = Date(); attention.stay()
            Task { try? await Task.sleep(for: .seconds(5)); if current == why, job == nil { current = "" } }
            return
        }
        if !staysOn {
            let why = verdict == .noSense ? String(localized: "I couldn’t make sense of what I heard twice in a row, so I’ve stopped listening. Start a conversation to talk again, or type what you want.")
                : String(localized: "I couldn’t make out the last few things I heard, so I’ve stopped listening. Check the microphone, then start a conversation to talk again.")
            talking = false; ear?.cancel()
            lines.append(Line(.failed(Said(verbatim: why))))
            Task { await mouth.say(why) }
            return
        }
        // Done is done: nothing is said about it, and the panel stays out of the way. A question, an answer they asked for and
        // something that went wrong are said and shown. What made no sense while a song plays was the song.
        let done = !outcomes.isEmpty && outcomes.allSatisfy { if case .worked = $0 { return true }; return false }
        if done || playing || stopped, !waiting, !Preferences.speaks { shrinking?.cancel(); small = true; return }
        small = false
        // What the task before this one came to is read to its end.
        let before = telling; telling = nil
        Task { await before?.value; await tell(words) }
        if waiting { shrinking?.cancel() } else { shrink(after: 9) }
    }

    /// Shrinks the panel to its strip after a while: once it has been read, and the pointer isn't on it.
    private func shrink(after seconds: Double) {
        shrinking?.cancel()
        shrinking = Task {
            try? await Task.sleep(for: .seconds(seconds))
            while !Task.isCancelled, talking, mouth.speaking || panel.frame.contains(NSEvent.mouseLocation) { try? await Task.sleep(for: .milliseconds(500)) }
            if !Task.isCancelled, talking { small = true }
        }
    }
    /// The strip was clicked: everything shows again for a while.
    func unfold() { small = false; shrink(after: 9) }
    /// The panel just became its strip, or stopped being it. Its size follows a moment later, and moves its lower edge.
    func folded() {
        unfolding?.cancel()
        place()
        unfolding = Task { for _ in 0..<6 { try? await Task.sleep(for: .milliseconds(50)); if Task.isCancelled { return }; if panel.isVisible { place() } } }
    }

    /// The strip's Stop button: like saying "stop".
    func stopTask() { if job != nil { halt() } }

    /// Stops the task but not the conversation. `from`: when they began to say so, which can be a while before the words are worked out.
    /// Told again while it still needs a moment to end, the conversation and the panel go as well.
    func halt(_ from: Date = Date()) {
        callOff()
        if stopping, !inLive {
            // It has been stopped since they began to say this. What was asked for after that isn't what they mean.
            if from <= attention.stoppedAt { return }
            if !attention.sameBreath(from) { putAway(); return }
        }
        let again = stopping
        job?.cancel()      // first, so that a step that waits doesn't go on as it is let go
        mouth.stop(); resume(); queued = []; upNext = []; taken = nil; settled = nil; filling = nil; instead = nil
        answer(false); quick.end(); clearMarks(); ring.stop()
        showStopping(again: again)
    }
    /// Stops listening and talking, and leaves the task alone.
    private func hangUp() {
        guard talking else { return }
        talking = false; shrinking?.cancel(); small = false; ear?.cancel(); mouth.stop()
        heard = ""; doubt = nil; yesHint = nil; press = nil; tooQuiet = false
    }

    /// It went away. A Bluetooth headset that changes over is back in a moment.
    private func lostMicrophone() {
        guard !findingMicrophone else { return }
        findingMicrophone = true
        Task {
            defer { findingMicrophone = false }
            // Not once the keys are up: nobody would close it again after what was said is worked out.
            var hears: Bool { talking || (phase == .listening && !ending) || midListening }
            for _ in 0..<16 where hears {
                try? await Task.sleep(for: .milliseconds(250))
                if hears, (try? voice.startMicrophone()) != nil { return }
            }
            if talking { stopHearing(Voice.Problem.unplugged) }
            else if phase == .listening, !ending { held = false; starting = nil; Task { await voice.cancel() }; finish([.failed(Voice.Problem.unplugged)]) }
            else if midListening { midHeld = false; midListening = false; heard = ""; Task { await voice.cancel() }; if isAsking { yesHint = .button } else { typeTheChange() } }
        }
    }

    /// Ends the conversation: stops listening and talking, and any task still running.
    func endTalking(_ note: String? = nil, stays: Bool = false) {
        guard talking else { return }
        hangUp()
        if job != nil { halt(); return }
        if let note {
            lines = [Line(.answer(note))]; phase = .finished; show(keys: false)
            // Whoever left meanwhile finds out why it no longer listens when they are back.
            if !stays { hiding = Task { try? await Task.sleep(for: .seconds(2)); if !Task.isCancelled { close() } } }
        } else { close() }
    }

    // MARK: live voice (`LiveVoice` runs it)
    func liveBegins(_ pid: pid_t) {
        close(); mouth.stop()
        inLive = true; lines = []; current = ""; waiting = false; undoing?.cancel(); undo = nil
        liveMoves(to: pid); phase = .listening
    }
    func liveMoves(to pid: pid_t) { target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app") }
    /// One step of it: a task like any other, so Stop reaches it and only one runs at a time. The panel comes up only to ask,
    /// or when the person has to say that it may go on. `waits`: it begins paused.
    func liveStep(_ r: Run, waits: Live.Rest, _ work: @escaping @MainActor () async -> Live.Stepped, done: @escaping @MainActor (Live.Stepped, Live.Rest) -> Void) {
        run = r; trail = []; lines = []; current = ""; phase = .working
        touch.start()      // on from the first step until the end: the person may use the Mac while the AI thinks, too
        switch waits { case .no: break; case .touch: giveWay(); case .asked: pause(String(localized: "Paused")) }
        job = Run.$current.withValue(r) { Task {
            let s = await work(), waited: Live.Rest = !paused ? .no : [Self.usingTheMac, Self.usedTheMac].contains(pausedBy) ? .touch : .asked
            job = nil; run = nil; resume(); clearMarks(drawings: false)
            if inLive { phase = .listening; current = ""; panel.orderOut(nil) }
            done(s, waited)
            return s.outcome.map { [$0] } ?? []
        } }
    }
    func liveEnds() { Behind.end(); touch.stop(); inLive = false; close(); if job == nil { run = nil }; lookForUndo() }

    // MARK: Claude Code and other agents (MCP)
    func updateBridge() {
        if Preferences.agents {
            guard !bridge.running else { return }
            bridge.handle = { req, client in await self.serve(req, client) }
            bridge.onGone = { c in Task { @MainActor in self.gone(c) } }
            bridge.onClose = { c in Task { @MainActor in self.visitors.left(c); self.hungUp.remove(c); self.takenBack[c] = nil } }
            do { try bridge.start(); agentsProblem = false } catch { agentsProblem = true; Self.notify("agents", Self.agentsCannotConnect) }
        } else {
            bridge.stop(); agentsProblem = false
            // What an agent has under way ends too: that is what turning it off is for.
            coming = [:]; for c in idling.keys { withdraw(c) }
            if run?.agent != nil { stopForAgent() }
            for w in watches where w.forAgent { stopWatching(w.id) }
            visitors = Visitors()
        }
    }
    /// Agents that wait for the person's yes to them, or for something to show up. Neither is a task, so a stop finds them here.
    private var idling: [Int: Visitors.Visitor] = [:], withdrawn: Set<Int> = [], asksFor: Int?
    private func withdraw(_ c: Int) { withdrawn.insert(c); if asksFor == c { answer(false) } }
    /// What was over before it got here: connections that hung up, and by connection the number of the request that was cancelled.
    private var hungUp: Set<Int> = [], takenBack: [Int: Int] = [:]
    /// When a question about a new agent was last taken back.
    private var askedInVain: Date?
    /// An agent hung up, or was closed, while LordMouse was at work for it: nobody waits for that any more.
    func gone(_ c: Int) {
        hungUp.insert(c)
        for n in coming.filter({ $0.value.client == c }).map(\.key) { coming[n] = nil }
        if idling[c] != nil { withdraw(c) }
        if run?.agent == c { stopForAgent() }
    }
    static let agentsCannotConnect = String(localized: "AI agents can’t connect to LordMouse. Turn “Let AI agents use LordMouse” off and on again in Settings > Connections.")
    private static let agentsOff = "This is turned off in LordMouse Settings."
    /// Agents' requests that haven't begun, by number: LordMouse still finds out whether they may. A stop takes them out, and then they don't.
    private var coming: [Int: (client: Int, visitor: Visitors.Visitor)] = [:], requests = 0
    /// The person said stop, here or on a phone: what hasn't begun yet doesn't.
    private func callOff() { coming = [:]; stops += 1 }
    /// `current` for an AI agent: always English.
    private var currentEnglish = ""
    func serve(_ req: [String: Any], _ client: Int) async -> [String: Any] {
        let visitor = visitors.who(client, calls: req["client"] as? String, key: req["key"] as? String), who = visitor.shown
        let tool = req["tool"] as? String ?? "do"
        func no(_ t: String) -> [String: Any] { ["ok": false, "text": t] }
        guard Preferences.agents else { return no(Self.agentsOff) }
        // These need the person's OK from earlier, and work while LordMouse is busy.
        switch tool {
        case "doctor":                 // no secrets: only whether each part is ready
            var rows: [String] = []
            func row(_ ok: Bool, _ s: String) { rows.append((ok ? "✓ " : "✗ ") + s) }
            row(AXIsProcessTrusted(), AXIsProcessTrusted() ? "LordMouse may control apps (Accessibility)." : "Allow LordMouse under System Settings > Privacy & Security > Accessibility.")
            let ai = Preferences.using
            if ai == .onDevice { row(Brain.problem == nil, Brain.problem?.english ?? "Apple Intelligence is ready.") }
            else if ai == .claudeCode {
                if ClaudeCode.program() == nil { row(false, ClaudeCode.notFound.english) }
                else { let c = await ClaudeCode.checkup(await ClaudeCode.account()) { try await ClaudeCode.answers(Preferences.model(.claudeCode)) }; row(c.ok, c.words) }
            } else if ai == .codex {
                let a = Codex.program() == nil ? ClaudeCode.Account(standing: .signedOut, words: Codex.notFound) : await Codex.account()
                row(a.signedIn, a.signedIn ? "Codex is set up and signed in." : a.words.english)
            } else { let p = Preferences.problem(); row(p == nil, p?.english ?? "\(ai.title) is set up.") }
            if Preferences.sees || Preferences.readsWords { row(Eyes.allowed, Eyes.allowed ? "LordMouse may see the screen." : "Allow LordMouse under Screen & System Audio Recording, or turn off seeing.") }
            let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
            rows.append("  LordMouse \(v) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)")
            return ["ok": !rows.contains { $0.hasPrefix("✗") }, "text": rows.joined(separator: "\n")]
        case "stop":                   // the same answer when it is idle and when it works for somebody else
            // One that hasn't begun yet: LordMouse still finds out whether it may.
            // A cancel is about one request on this line. Another window of the same app goes on.
            let only = req["of"] as? Int
            func may(_ r: Run?) -> Bool { visitors.mayStop(r, visitor, on: client) && (only == nil || r?.agent == client) }
            let early = coming.filter { may(Run(agent: $0.value.client, agentID: $0.value.visitor.id)) }.map(\.key)
            for n in early { coming[n] = nil }
            let waits = idling.filter { may(Run(agent: $0.key, agentID: $0.value.id)) }.map(\.key)
            for c in waits { withdraw(c) }
            if let only, early.isEmpty, waits.isEmpty, run?.agent != client { takenBack[client] = only }      // it is still on its way here
            guard job != nil, may(run) else { return !early.isEmpty || !waits.isEmpty ? ["ok": true, "text": "Stopped."] : no(visitor.isTerminal ? "LordMouse isn't doing anything an agent asked." : "LordMouse isn't doing anything you asked.") }
            // Somebody typed it in Terminal: that is the person's own stop.
            if visitor.isTerminal { stop() } else { stopForAgent() }
            return ["ok": true, "text": "Stopped."]
        case "status":
            guard visitors.isIn(client, visitor) else { return ["ok": true, "text": busy ? "Busy." : "Idle."] }
            // Its own also when it asked on another line, with its app's key.
            let own = run?.agent != nil && (run?.agent == client || (visitor.known && run?.agentID == visitor.id))
            switch phase {
            // What the person asked for is theirs: an agent only learns the details of its own request.
            case .asking(let q): return ["ok": true, "text": own ? "Waiting for the person to answer: \(q.said.english) (your request)" : "Waiting for the person to answer a question."]
            case .working: return ["ok": true, "text": own ? "Working in \(appName): \(currentEnglish) (your request)" : "Busy with something the person asked."]
            case .listening: return ["ok": true, "text": "Listening to the person."]
            default:
                // An app that is off limits isn't named: that would say where the person is.
                let front = await named(NSWorkspace.shared.frontmostApplication.map { [$0] } ?? []).first
                return ["ok": true, "text": busy ? "Busy with the person." : front.map { "Idle. The app in front is \($0)." } ?? "Idle."]
            }
        default: break
        }
        if hungUp.contains(client) || (takenBack[client] != nil && takenBack[client] == req["n"] as? Int) { return no("Stopped before it began. Nothing was done.") }
        guard refresh() else { return no("LordMouse isn't allowed to control apps yet. The person needs to finish LordMouse Setup.") }
        let taken = "LordMouse is busy with something the person asked. Try again in a moment."
        requests += 1; withdrawn.remove(client)
        let number = requests
        var wasIn = visitors.isIn(client, visitor)
        coming[number] = (client, visitor)
        defer { coming[number] = nil }
        /// Why it can't go on. Asked again after everything that takes a moment: much can happen meanwhile.
        func hindered() -> String? {
            guard Preferences.agents else { return Self.agentsOff }
            guard coming[number] != nil else { return "Stopped before it began. Nothing was done." }
            let isIn = visitors.isIn(client, visitor)
            if wasIn, !isIn { return "The connection was closed." }
            guard mayStart(.background) else { return taken }
            // Nothing can be pressed then, and nobody sees the question about a new agent.
            if tool == "do" || !isIn, Self.locked { return "The person's Mac is locked. Try again once it's unlocked." }
            if !isIn, visitors.rests() { return "The person said no. LordMouse won't ask them again for two minutes." }
            return nil
        }
        /// It won't begin. A panel that already said it was at work goes.
        func givesUp(_ why: String) -> [String: Any] { if phase == .working, job == nil { close() }; return no(why) }
        if let why = hindered() { return no(why) }
        var pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, toOpen: Finder_.Target?, byWindow: String?
        #if DEBUG
        if let front = Self.front { pid = front }
        #endif
        if let name = req["app"] as? String {
            if let a = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && (AppName.same($0.localizedName ?? "", name) || $0.bundleIdentifier?.lowercased() == name.lowercased()) }) {
                pid = a.processIdentifier
            } else if let t = AppName.installed(name) {
                if let why = Policy.refusal(t) { return no(why.english) }
                toOpen = t
            } else { byWindow = name }      // the names of open windows are looked at only for an agent that was let in
        }
        // LordMouse's own window is in front: the app behind it is meant. By name, it is nobody's but the person's.
        if toOpen == nil, byWindow == nil, pid == getpid() {
            guard !(req["app"] is String), target != pid, target != 0 else { return no(Policy.onlyThePerson.english) }
            pid = target
        }
        if toOpen == nil, byWindow == nil {
            if let why = await refusal(pid) { return no(req["app"] is String ? why.english : "LordMouse may not use the app in front right now. Name another one, or ask the person.") }
            if let why = hindered() { return givesUp(why) }
        }
        target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app")
        if !visitors.isIn(client, visitor) {
            hiding?.cancel(); lines = []; current = ""; asker = who
            coming[number] = nil      // it waits for their answer, which says it all
            idling[client] = visitor; asksFor = client
            let yes = await ask(.connect(visitor), always: true)
            idling[client] = nil; asksFor = nil
            // Nobody said no: it was taken back. An agent that does so again and again would keep asking a person who isn't there.
            if withdrawn.remove(client) != nil {
                if let t = askedInVain, (0..<120).contains(Date().timeIntervalSince(t)) { visitors.refused() }
                askedInVain = Date(); close(); return no(Preferences.agents ? "Stopped before it began. Nothing was done." : Self.agentsOff)
            }
            if !yes { visitors.refused(); close(); return no("The person said no.") }
            guard Preferences.agents else { close(); return no(Self.agentsOff) }
            coming[number] = (client, visitor)
            visitors.letIn(client, visitor); wasIn = true
            guard mayStart(.outside) else { return no(taken) }
            if tool != "do" { close() }
        }
        if let byWindow {
            let open = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }.map(\.processIdentifier)
            let found = await Task.detached { AppName.byWindow(byWindow, among: open) }.value      // an app that is slow to answer must not hold the panel up
            guard let found else { return givesUp("There's no app called \(byWindow) on this Mac.") }
            if let why = hindered() { return givesUp(why) }
            pid = found; target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app")
        }
        if let toOpen {          // only once the agent was let in
            let (o, p) = await Finder_.open(toOpen)
            guard o.ok, let p else { return givesUp(o.english) }
            if let why = await refusal(p) { return givesUp(why.english) }
            if let why = hindered() { return givesUp(why) }
            pid = p; target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app")
        }
        coming[number] = nil      // from here on it is a task, which has a Stop of its own, or it only reads
        switch tool {
        case "history":
            close()
            let n = min(max(req["limit"] as? Int ?? 10, 1), 50)
            let mine = History.shared.entries.asked(byAgent: visitor.id).prefix(n)
            if mine.isEmpty { return ["ok": true, "text": visitor.known ? "Nothing yet." : "Nothing since you connected. To see earlier requests, the person clicks Connect for this app in LordMouse Settings > Connections."] }
            let f = DateFormatter(); f.dateStyle = .short; f.timeStyle = .short
            return ["ok": true, "text": mine.map { "\(f.string(from: $0.date)) in \($0.app): \($0.request)\n" + $0.results.map { "  \($0.kind): \($0.english ?? $0.text)" }.joined(separator: "\n") }.joined(separator: "\n\n")]
        case "look":
            if phase == .working { close() }
            Screen.wake(pid)
            let others = await named(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != pid })
            var r: [String: Any] = ["ok": true, "text": await Agent.describe(pid) + "\n\nOther open apps: " + others.joined(separator: ", ")]
            if req["picture"] as? Bool == true {
                if !(Preferences.sees && Eyes.allowed) { r["text"] = (r["text"] as! String) + "\n\nNo picture: the person hasn't let LordMouse see the screen." }
                else if let why = Eyes.withheld(pid) { r["text"] = (r["text"] as! String) + "\n\n" + why.english }
                else if let shot = await Eyes.window(pid) { r["image"] = shot.jpeg.base64EncodedString() }
            }
            guard Preferences.agents else { return no(Self.agentsOff) }
            return r
        case "wait":
            let what = (req["condition"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !what.isEmpty else { return no("Say what to wait for in condition.") }
            let limit = Double(min(max(req["timeout_seconds"] as? Int ?? 120, 5), 600))
            let quoted = what.range(of: #"[“"](.+?)[”"]"#, options: .regularExpression).map { String(what[$0]).trimmingCharacters(in: CharacterSet(charactersIn: "“”\"")) }
            let cloud = Brain.problem == nil ? nil : Preferences.cloud()
            let every: Double = quoted != nil || Brain.problem == nil ? 2 : Lookout.every
            var lookout = Lookout(what)
            let started = Date(), app = appName, there = pid      // the panel may be about another app by the time this ends
            idling[client] = visitor; defer { idling[client] = nil; withdrawn.remove(client) }
            while Date().timeIntervalSince(started) < limit {
                guard NSRunningApplication(processIdentifier: pid)?.isTerminated == false else { return no("\(app) closed.") }
                // Off limits right now: nothing is read, and the agent isn't told, because that would say where the person is.
                async let seen = Policy.words(there, limit: 5000)
                if let text = await seen {
                    guard Preferences.agents else { return no(Self.agentsOff) }
                    switch await Self.sees(what, quoted: quoted, app: app, text: text, cloud: cloud, &lookout) {
                    case .yes: return ["ok": true, "text": "It happened after \(Int(Date().timeIntervalSince(started))) seconds: \(what)."]
                    case .over(let why): return no(why.english)
                    case .no: break
                    }
                }
                let next = Date().addingTimeInterval(every)
                while Date() < next, !withdrawn.contains(client) { try? await Task.sleep(for: .milliseconds(200)) }
                if withdrawn.contains(client) { return no(Preferences.agents ? "Stopped." : Self.agentsOff) }
            }
            return no("It didn't happen within \(Int(limit)) seconds.")
        default: break
        }
        let request = (req["request"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        Usage.count(.claudeCode)
        hiding?.cancel(); newMarks(); thread = false; offer = nil
        asker = who; text = request; lines = []; current = request; currentEnglish = request; phase = .working
        self.request = request; trail = []; usedAI = "This Mac"; via = who
        show(keys: false)
        engine.prepare(pid: pid)
        let r = await start(Run(agent: client, agentID: visitor.id, shows: req["guide"] as? Bool == true)) { [self] in
            if let c = Workflows.called(request) { await steps(of: c) } else { await perform(request, pid: pid) }
        }.value
        return ["ok": r.allSatisfy(\.ok), "text": r.map(\.english).joined(separator: "\n")]
    }

    // MARK: your phone (lordmouse.com/phone, through the relay)
    func updatePhone() {
        if Relay.on {
            relay.onLink = { l in Task { @MainActor in self.phoneLink = l } }
            relay.onHello = { p in Task { @MainActor in self.pairPhone(p) } }
            // It may have been removed while this was on its way.
            relay.onMessage = { p, m in Task { @MainActor in if Self.paired(p.id) { await self.fromPhone(p, m) } } }
            relay.start()
        } else { door.withdraw(); relay.stop(); stopForGonePhones() }
    }
    private static func paired(_ id: String) -> Bool { Relay.on && Relay.phones.contains { $0.id == id } }
    /// A phone that was removed, or any phone once phone control is off, has no say here any more: not in what it asked before either.
    private func stopForGonePhones() {
        if let id = filling?.phone, !Self.paired(id) { filling = nil }
        if let id = run?.phone, !Self.paired(id) { halt() }
    }

    /// A new phone scanned the code. Only the person at the Mac can let it in.
    func pairPhone(_ p: Relay.Phone) {
        #if DEBUG
        if ProcessInfo.processInfo.environment["LORDMOUSE_PHONETEST"] != nil { print("phone asks to pair:", p.name, p.check); relay.approve(p); return }
        #endif
        if Relay.on { door.knock(p) }
    }
    /// Asks about it in the panel. The person may be typing in another app, so it takes neither the keyboard nor Esc.
    func askToLetIn(_ p: Relay.Phone) async -> Bool {
        hiding?.cancel(); lines = []; current = ""; asker = nil
        // It is about LordMouse, not about the app in front.
        let was = (target, appName); defer { (target, appName) = was }
        target = ProcessInfo.processInfo.processIdentifier; appName = "LordMouse"
        let yes = await ask(.phone(name: p.name, check: p.check), always: true, minutes: 2, quietly: true)
        close()
        return yes
    }
    /// The bar is open with words the person typed and hasn't sent.
    var typed: Bool { panel.isVisible && (phase == .typing || (phase == .finished && thread)) && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// How often the person said stop.
    private var stops = 0
    /// Why LordMouse won't work in this app, or nil if it may. With a website blocked, finding out which one a browser shows can mean asking it for
    /// thousands of things, one by one. The panel and its Stop must not stand still for that.
    private func refusal(_ pid: pid_t) async -> Said? {
        #if DEBUG
        if let slowly = Self.refuses { async let r = slowly(pid); return await r }
        #endif
        if Preferences.blockedSites.isEmpty { return Policy.refusal(pid) }
        async let r = Policy.refusal(pid)      // not on this thread, and for the same request
        return await r
    }
    /// The names of those apps that aren't off limits.
    private func named(_ apps: [NSRunningApplication]) async -> [String] {
        var names: [String] = []
        for a in apps where await refusal(a.processIdentifier) == nil { if let n = a.localizedName { names.append(n) } }
        return names
    }

    func fromPhone(_ p: Relay.Phone, _ m: [String: Any]) async {
        phoneSeen = Date()
        func note(_ t: String) { relay.send(["t": "note", "text": t], to: p.id) }
        switch m["t"] as? String {
        case "status": relay.send(phoneState(), to: p.id)
        case "stop":
            if filling?.phone == p.id { filling = nil }
            callOff()
            if case .asking(let q) = phase, q.hereOnly { return }
            if job != nil || asking { stop() }
            else if inLive { live.end() }      // between two steps nothing else runs: the conversation ends, and the microphone goes off
            else if talking || phase == .listening { stop() }      // the same for a spoken one
        case "answer":
            guard case .asking(let q) = phase, !q.hereOnly, m["q"] as? Int == questionID, let yes = m["yes"] as? Bool else { return }
            // Whoever holds the phone may not be the one who talks, so a yes in live voice is a press at the Mac. The phone took the question
            // away with the tap: it gets it back, with why.
            if yes, inLive { relay.send(phoneState(), to: p.id); return }
            if yes, !q.shownWholeOnPhone { note(String(localized: "That’s too long to check on a phone. Answer it on your Mac.", comment: "Shown on the person’s phone.")); return }
            answer(yes)
        case "do":
            let request = PhoneTalk.oneLine(m["request"] as? String ?? "")
            guard !request.isEmpty else { return }
            guard request.count <= 2000 else { note(String(localized: "That’s too long. Send it in shorter parts.", comment: "Shown on the person’s phone.")); return }
            guard !Self.locked else { note(Self.isLocked); return }
            guard refresh() else { note(String(localized: "LordMouse isn’t allowed to control apps yet. Finish Setup on the Mac.", comment: "Shown on the person’s phone.")); return }
            guard mayStart(.outside), !typed else { note(String(localized: "LordMouse is busy. Try again in a moment, or tap Stop.", comment: "Shown on the person’s phone.")); return }
            var pid = NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0
            // LordMouse's own window is in front: the app behind it is meant.
            if pid == getpid() { pid = target }
            if pid == getpid() { note(Policy.onlyThePerson.text); return }
            // The answer to what this phone was just asked. Another phone's words are a request of their own, and so is a suggestion it taps.
            var call = Workflows.called(request), asked: Filling?
            if let f = filling, f.phone == p.id, Date().timeIntervalSince(f.at) < 120, call == nil, (phoneState()["chips"] as? [String])?.contains(request) != true { asked = f }
            let before = stops, why = await refusal(pid)
            // That can take a moment. Told to stop meanwhile, or taken off the list, it doesn't begin.
            guard Self.paired(p.id) else { return }
            guard before == stops else { note(Said("Cancelled.").text); return }
            if let why { note(why.text); return }
            guard !Self.locked else { note(Self.isLocked); return }
            guard mayStart(.outside), !typed else { note(String(localized: "LordMouse is busy. Try again in a moment, or tap Stop.", comment: "Shown on the person’s phone.")); return }
            if let f = asked {
                // The question has gone: its answer alone is no request.
                guard filling?.at == f.at else { note(Said("Cancelled.").text); return }
                if Talk.answer(request) == false { filling = nil; note(Said("Cancelled.").text); return }
                call = f.call.answered(request)
            }
            target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app")
            Usage.count(.phone)      // perform counts the request itself
            hiding?.cancel(); newMarks(); thread = false; offer = nil
            asker = p.name; text = request; lines = []; current = request
            self.request = request; trail = []; usedAI = "This Mac"; via = p.name
            phase = .working
            show(keys: false)
            engine.prepare(pid: pid)
            start(Run(phone: p.id, shows: Language.teaches(request))) { [self] in
                if let call { await steps(of: call) } else { await perform(request, pid: pid) }
            }
        default: break
        }
    }

    /// What the phone shows. Sent only while a phone has been in touch in the last 15 minutes.
    func phoneState() -> [String: Any] {
        var s: [String: Any] = ["t": "state", "now": current, "app": appName]
        switch phase {
        case .typing: s["phase"] = job == nil ? "idle" : "working"; s["now"] = ""; s["app"] = ""
        case .listening: s["phase"] = "listening"
        case .working: s["phase"] = "working"
        case .finished: s["phase"] = "finished"; s["now"] = ""
        case .asking(let q):
            s["phase"] = "asking"
            if q.hereOnly { s["now"] = String(localized: "LordMouse is asking something on your Mac.", comment: "Shown on the person’s phone."); s["app"] = "" }
            else {
                s["question"] = q.forPhone(id: questionID, agent: run?.agent == nil ? nil : asker, request: request)
                if inLive { s["now"] = String(localized: "Say yes on your Mac. While live voice is on, a phone can only say no.", comment: "Shown on the person’s phone.") }
            }
        }
        s["lines"] = lines.suffix(8).map { ["ok": $0.color != .red && $0.color != .orange, "text": String($0.text.prefix(500))] }
        var chips = PhoneTalk.chips(flows: Workflows.all.map(\.name), past: History.shared.entries)
        if canTakeBack { chips.removeAll { $0 == Self.undoThat }; chips.insert(Self.undoThat, at: 0) }
        s["chips"] = Array(chips.prefix(6))
        return s
    }
    private func phoneSync() {
        guard Relay.on, Date().timeIntervalSince(phoneSeen) < 900 else { return }
        phoneSyncing?.cancel()
        phoneSyncing = Task { try? await Task.sleep(for: .milliseconds(250)); if !Task.isCancelled { self.relay.broadcast(self.phoneState()) } }
    }

    /// `pid`: the app it is about, to see whether the place can be pointed at. `minutes`: how long it waits, when that isn't up to the request.
    /// `quietly`: it came by itself, so the keyboard stays where it is.
    func ask(_ q: Engine.Question, always: Bool = false, in pid: pid_t? = nil, minutes: Int? = nil, quietly: Bool = false) async -> Bool {
        if Run.current.guide, !always { return true }         // nothing is pressed in Guide Mode
        // A second question would take the first one's answer. With one request at a time there is none, and no is the safe answer.
        // A task that was stopped asks nothing more.
        guard !asking, !Task.isCancelled else { return false }
        asking = true; defer { asking = false }
        drawings.clear()
        let covered = isCovered(q.frame), q = covered ? Behind.unseen(q) : q
        let hidden = pid.flatMap { q.frame.width > 1 && Drawing.isCovered(q.frame, $0) ? $0 : nil }
        behind = hidden != nil; hiddenApp = hidden
        if behind || covered { ring.clear() } else { ring.show(q.frame, hold: true) }
        // The ring comes as soon as the place can be seen.
        let looks = hidden.map { pid in Task {
            while !Task.isCancelled, Drawing.isCovered(q.frame, pid) { try? await Task.sleep(for: .milliseconds(400)) }
            if !Task.isCancelled { behind = false; ring.show(q.frame, hold: true) }
        } }
        defer { looks?.cancel(); behind = false }
        questionID += 1
        let wait = minutes ?? Run.current.minutesToAnswer
        minutesToAnswer = wait      // the panel says it
        yesHint = nil; askedAt = Date()
        phase = .asking(q)
        // Behind other windows the person may be typing in one of them, and their Return must not answer.
        show(keys: !talking && !quietly && !(run?.behind == true && Behind.target != nil))
        if quietly { escape = nil }
        if inLive { live.asked() }
        // In a conversation the question is asked out loud too. A yes heard over LordMouse's own voice never counts.
        if talking { Task { await mouth.say(String(localized: "\(q.action)?")) } }
        let yes = await withCheckedContinuation { c in
            reply = c
            timeout = Task { try? await Task.sleep(for: .seconds(wait * 60)); if !Task.isCancelled { self.answer(false) } }
        }
        timeout?.cancel(); timeout = nil
        ring.clear()
        if !always { Usage.count(.asked); if !yes { Usage.count(.declined) } }
        saidNo = !yes
        if yes { phase = .working; if inLive { panel.orderOut(nil) } else { show(keys: false) } }
        return yes
    }
    /// The person asked to see the place a question is about.
    func showPlace() { hiddenApp.flatMap { NSRunningApplication(processIdentifier: $0) }?.activate() }
    func answer(_ yes: Bool) { reply?.resume(returning: yes); reply = nil }

    func stop(_ from: Date = Date()) {
        // The X beside a result, and Esc in the bar, only close the panel.
        switch phase {
        case .typing, .finished, .listening: if job != nil || inLive || talking { callOff() }
        default: callOff()
        }
        if inLive { live.hold(); return }
        if steering { steering = false; steer = ""; show(keys: false) }
        if stopping { if !attention.sameBreath(from) { putAway() } else if talking { hangUp() }; return }
        job?.cancel()
        mouth.stop(); resume(); queued = []; upNext = []; instead = nil
        if talking { hangUp(); if job == nil { close(); return } }
        answer(false); quick.end(); clearMarks(); ring.stop()
        showStopping()
        if phase == .listening { held = false; starting = nil; Task { await voice.cancel() }; close() }
        else if phase == .typing || phase == .finished { close() }
    }
    /// An agent stops its own task. What the person asked for meanwhile is theirs, and is done after it. Told a second time it changes nothing:
    /// only the person puts the panel away.
    private func stopForAgent() {
        if stopping { return }
        // Also what the AI at work was told and hasn't read, and what they said yes to.
        let theirs = allTheirs + [running?.toldTooLate()].compactMap { $0 }, aloud = queuedAloud, next = upNext, others = (coming, stops)
        stop()
        (coming, stops) = others
        guard job != nil else { return }
        upNext = next
        if !theirs.isEmpty { instead = (theirs.joined(separator: " and then "), aloud); queued = theirs }
    }
    func askAgain() { guard mayStart() else { return }; begin(); show(keys: true) }
    func close(drawings too: Bool = true) { if job == nil { upNext = []; earlier = [] }; hiding?.cancel(); clearMarks(drawings: too); panel.orderOut(nil); escape = nil; phase = .typing; text = ""; asker = nil; thread = false; offer = nil; voiceOff = false; filling = nil; said = ""; byName = false; tooQuiet = false; waiting = false; area = nil; areaIn = nil }

    private func show(keys: Bool) {
        let pid = target, name = appName
        Task.detached {                              // an app that is slow to answer must not hold the panel up
            let t = Screen.windowTitle(pid)
            await MainActor.run { if self.target == pid { self.windowName = Self.screenName(t, app: name) } }
        }
        let keys = keys && !Self.quiet && !Unseen.on
        // Under a result the panel only stays in view: Esc belongs to the person's own app until they turn to the box.
        if phase == .finished, thread, !keys { escape = nil }
        else if escape == nil, !inLive { escape = HotKey(kVK_Escape, 0) { down in if down { Task { @MainActor in self.escapePressed() } } } }
        Shown.apply(panel)
        panel.takesKeys = keys || (phase == .finished && thread)
        panel.becomesKeyOnlyIfNeeded = !keys
        if !panel.isVisible { place() }
        if keys { panel.makeKeyAndOrderFront(nil) } else { if panel.isKeyWindow { panel.orderOut(nil) }; panel.orderFrontRegardless() }
    }

    /// The name of the window LordMouse is about, without the app's own name on the end: "Inbox — Mail" is "Inbox". Empty when it adds nothing.
    static func screenName(_ title: String, app: String) -> String {
        var t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" - ", " — ", " – ", " | "] {
            if let r = t.range(of: sep, options: .backwards), t[r.upperBound...].trimmingCharacters(in: .whitespaces).caseInsensitiveCompare(app) == .orderedSame { t = String(t[..<r.lowerBound]); break }
        }
        return t.caseInsensitiveCompare(app) == .orderedSame ? "" : t
    }

    /// Where you last dragged it, else the bottom middle of the screen you're using.
    private func place() {
        let d = UserDefaults.standard
        let mouse = NSEvent.mouseLocation
        let screen = d.string(forKey: "panel.screen") == "main" ? NSScreen.screens.first : NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        placing = true; defer { placing = false }
        // The strip has a place of its own, out of the way of what the person asked for.
        if strip { if let s = screen?.visibleFrame { sit(NSPoint(x: s.maxX - Self.stripWidth - 16, y: s.minY + 16)) }; return }
        if d.object(forKey: "panel.x") != nil {
            let p = NSPoint(x: d.double(forKey: "panel.x"), y: d.double(forKey: "panel.y"))
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(p) }) && (screen?.visibleFrame.contains(p) ?? true) { sit(p); return }
        }
        if let s = screen?.visibleFrame { sit(NSPoint(x: s.midX - Self.panelWidth / 2, y: s.minY + 120)) }
    }
    private func sit(_ p: NSPoint) { seat = p; fit(); if let c = corner(panel.frame.size) { panel.setFrameOrigin(c) } }
    private func corner(_ size: NSSize) -> NSPoint? {
        guard let seat, let room = PanelPlace.room(for: seat, of: NSScreen.screens.map(\.visibleFrame)) else { return nil }
        return PanelPlace.settled(seat, size: size, in: room)
    }
    /// How high it may get where it is now.
    private func fit() {
        guard let seat, let room = PanelPlace.room(for: seat, of: NSScreen.screens.map(\.visibleFrame)) else { return }
        let h = PanelPlace.highest(in: room)
        if h != highest { highest = h }
    }
    /// After a change of its size, or of the screens.
    private func settle() {
        guard panel.isVisible, let c = corner(panel.frame.size), c != panel.frame.origin else { return }
        placing = true; panel.setFrameOrigin(c); placing = false
    }
    /// LordMouse's menu, at its icon in the panel or where the panel was right-clicked. A task waits meanwhile: keys it pressed would go to the menu.
    func openMenu(_ v: NSView, at p: NSPoint? = nil) {
        if case .asking = phase { return }
        let why = String(localized: "Paused while the menu is open"), waits = phase == .working && !paused
        if waits { pause(why) }
        popMenu(p ?? NSPoint(x: 0, y: v.isFlipped ? v.bounds.maxY + 4 : -4), v)
        if waits, paused, pausedBy == why { resume() }
    }
    func watchPanelMoves() {
        panel.corner = { [weak self] size in self?.corner(size) }
        panel.onRightClick = { [weak self] e in if let self, let v = self.panel.contentView { self.openMenu(v, at: v.convert(e.locationInWindow, from: nil)) } }
        NotificationCenter.default.addObserver(forName: NSWindow.didResizeNotification, object: panel, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.settle() } }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.fit(); self?.settle() } }
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.phase == .finished, self.thread, self.escape == nil { self.turnToReply() } }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self, self.phase == .finished, self.thread { self.escape = nil } }
        }
        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // A move that only keeps it in sight isn't the person's.
                guard let self, !self.placing, self.panel.isVisible, self.panel.frame.origin != self.corner(self.panel.frame.size) else { return }
                self.seat = self.panel.frame.origin; self.fit()
                guard !self.strip else { return }
                UserDefaults.standard.set(self.panel.frame.minX, forKey: "panel.x"); UserDefaults.standard.set(self.panel.frame.minY, forKey: "panel.y")
            }
        }
    }

    // MARK: setup
    @discardableResult func refresh() -> Bool {
        canControl = Self.trusted
        if !canControl, check.result != nil { check.result = nil }      // what worked before proves nothing now
        if canControl, Self.didSetup, Self.putOffSetup { Self.putOffSetup = false }      // so Setup opens again if macOS takes the permission away later
        canHear = Voice.hearing == .allowed
        hasMicrophone = Voice.hasMicrophone
        modelProblem = Brain.notReady
        Task { await lookAtVoice() }
        return canControl
    }
    #if DEBUG
    func forgetRefusal() { visitors = Visitors(); askedInVain = nil }
    /// The app an agent's request without a name goes to, in a test.
    static var front: pid_t?
    /// What says whether an app is off limits, in a test: one that takes its time.
    static var refuses: (@Sendable (pid_t) -> Said?)?
    static var pretendLocked: Bool?
    /// What a test does in place of whatever is asked for, so that nothing on this Mac is touched.
    static var pretendWork: (@MainActor (String) async -> [Outcome])?
    static var pretend: Bool?           // what a test makes of the permission, to see what works without it
    #endif
    /// Whether macOS says LordMouse may use other apps.
    static var trusted: Bool {
        #if DEBUG
        if let pretend { return pretend }
        #endif
        return AXIsProcessTrusted()
    }
    static let finishSetup = String(localized: "Finish Setup…")
    /// macOS 27.3 no longer shows a prompt to new apps: people add them with + in
    /// System & App Protection Override and pick which apps they may control.
    static let choosesApps = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 27, minorVersion: 3, patchVersion: 0))
    func askAccessibility() {
        #if DEBUG
        if Pretended.instead("control of other apps") { return }
        #endif
        // Before 27.3 the prompt works once; after that, or if macOS stays silent, go straight to Settings.
        if !Self.choosesApps, !UserDefaults.standard.bool(forKey: "askedControl") {
            UserDefaults.standard.set(true, forKey: "askedControl")
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }
    func openIntelligence() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Siri-Settings.extension")!) }
    /// Opens Setup at `step`, or where it's needed most. One that's already open keeps its place.
    func showSetup(_ step: SetupStep? = nil) {
        refresh()
        if setup?.isVisible != true {
            check.result = nil; check.used = []; noteUsed(NSWorkspace.shared.frontmostApplication)
            voiceSetup.tapped = false; voiceSetup.failed = false; voiceSetup.sent = nil; lookAtName()
            guide.open(step ?? .first(seen: Self.didSetup || Self.putOffSetup, canControl: canControl))
        }
        if setup == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: SetupView(m: self, s: guide)))
            w.title = String(localized: "Set up LordMouse"); w.styleMask = [.titled, .closable, .fullSizeContentView]; w.isReleasedWhenClosed = false
            // The logo and name are in the window itself.
            w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isMovableByWindowBackground = true
            w.center(); setup = w
            // Closed is closed, whichever way: it doesn't come back at every start, and the menu says Finish Setup.
            // Quitting closes it too, but that isn't the person putting it off: it goes on where it was at the next start.
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard !self.quitting else { return }
                    // Nobody chose the AI a new Mac starts with, and this person hasn't seen what it is sent. As with Skip, they are left with none.
                    // An open Settings window would still show it.
                    if NewMac.aiIsUnchecked { Preferences.provider = .onDevice; self.choseAI() }
                    Self.putOffSetup = !Self.didSetup || !Self.trusted; Self.setupOpenAt = nil; self.stopWaiting(); self.wake.tryOut(false); self.handBack()
                }
            }
            keepingStep = guide.$step.sink { [weak self] s in MainActor.assumeIsolated { if self?.setup?.isVisible == true { Self.setupOpenAt = s } } }
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
                let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                MainActor.assumeIsolated { if self.setup?.isVisible == true { self.noteUsed(a) } }
            }
        }
        Unseen.front(setup)
        Self.setupOpenAt = guide.step
        looking?.cancel()
        looking = Task { while !Task.isCancelled, setup?.isVisible == true { lookAgain(); try? await Task.sleep(for: .seconds(1)) } }
    }
    /// Opened from the disk image or Downloads instead of Applications, where Open at Login can't work.
    var outsideApplications: Bool {
        let p = Bundle.main.bundlePath
        return p.hasSuffix(".app") && !p.hasPrefix("/Applications/") && !p.hasPrefix(NSHomeDirectory() + "/Applications/")
    }
    /// Setup changed the AI: a Settings window from before would show the old one.
    func choseAI() { settings?.close(); settings = nil }
    static var didSetup: Bool { get { UserDefaults.standard.bool(forKey: "didSetup") } set { UserDefaults.standard.set(newValue, forKey: "didSetup") } }
    /// Setup was closed before it was finished, or without the permission.
    static var putOffSetup: Bool { get { UserDefaults.standard.bool(forKey: "putOffSetup") } set { UserDefaults.standard.set(newValue, forKey: "putOffSetup") } }
    /// The step Setup is open at, saved all the while, so it's right however LordMouse ends. Nil once the person has closed it.
    static var setupOpenAt: SetupStep? {
        get { (UserDefaults.standard.object(forKey: "setupOpenAt") as? Int).flatMap(SetupStep.init) }
        set { UserDefaults.standard.set(newValue?.rawValue, forKey: "setupOpenAt") }
    }
    private var keepingStep: AnyCancellable?
    /// LordMouse is on its way out, so windows close without anybody closing them.
    var quitting = false
    var setupIsUnfinished: Bool { !Self.didSetup || !canControl }
    /// Setup's last button. Whoever passed over the AI step sees it first: it says what that AI is sent.
    func finishSetup() { if NewMac.aiIsUnchecked { guide.step = .ai } else { closeSetup() } }
    func closeSetup(later: Bool = false) { if !later { Self.didSetup = true }; setup?.close() }
    /// After Setup opened another app, which is in front now.
    func bringSetupBack() { guard let setup, setup.isVisible, !Self.quiet, !Unseen.on else { return }; NSApp.activate(); setup.orderFrontRegardless(); setup.makeKey() }
    @Published var sharing = Usage.sharing
    func share(_ yes: Bool) { Usage.sharing = yes; sharing = yes; if yes { sendUsage() } }
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    func sendUsage() { Task { await Usage.sendIfDue(version: Self.version) } }
    /// A few things to try, for the first requests, picked for the app in front. In every language each has to work as it is
    /// written, and "new tab" and its like are what Apple's own menus say. SaidTests checks that.
    var suggestions: [String] {
        func t(_ words: String.LocalizationValue) -> String { String(localized: words) }
        if !canControl { return [t("open Calculator"), t("open Downloads"), t("open apple.com")] }      // all it may do yet
        let id = NSRunningApplication(processIdentifier: target)?.bundleIdentifier ?? ""
        let ai = Preferences.using != .onDevice || Brain.problem == nil
        // A whole sum, or a reply with words in it, takes several steps. Apple's model does one for each request, so only an AI the person added can do it.
        // For "show unread messages" in Mail, Apple's model presses the count beside Inbox, not the filter.
        func manySteps() -> Bool { Preferences.using != .onDevice && Preferences.problem() == nil }
        let browsers = ["com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "company.thebrowser.Browser", "org.mozilla.firefox", "com.microsoft.edgemac"]
        var s: [String] = switch id {
        case _ where browsers.contains(id): ai ? [t("search for the weather tomorrow"), t("what’s this page about?")] : [t("new tab"), t("new window")]
        case "com.apple.mail": manySteps() ? [t("reply saying thanks"), t("show unread messages")] : [t("new message"), t("reply")]
        case "com.apple.finder": [t("new folder"), t("open Downloads")]
        // Its Clear key is called "Alles löschen" or "Tout effacer" elsewhere, which asks first, as for anything that deletes.
        case "com.apple.calculator": [manySteps() ? t("7 times 6") : t("press 7")] + (Bundle.main.preferredLocalizations.first?.hasPrefix("en") == false ? [] : ["clear"])
        case "com.apple.Music": [t("play")]
        case "com.apple.systempreferences": ai ? [t("turn on dark mode"), t("make the text bigger")] : []
        case "com.apple.Notes": [t("new note")]
        default: ai ? [t("what can I do here?")] : []
        }
        s.append(t("show numbers"))
        return Array(s.prefix(3))
    }

    // MARK: numbers, areas, watching, workflows

    /// Drag over part of the screen, then ask about just that part.
    func askAboutArea() {
        guard mayStart() else { return }
        guard refresh() else { showSetup(); return }
        close()
        areas.pick { r in
            guard let r, self.mayStart() else { return }
            // The app whose window is under the middle of the area.
            guard let picked = PickedArea(r, in: PickedArea.Window.all()) else {
                self.begin(); self.finish([.failed("There’s no app’s window there. Try again, and drag over a part of an app’s window.")]); return
            }
            self.area = picked
            let app = NSRunningApplication(processIdentifier: picked.pid)
            self.target = picked.pid; self.appName = app?.localizedName ?? String(localized: "this app")
            app?.activate()
            self.mayReadAreas()
            self.areaIn = Area(picked.rect, in: picked.pid).beginReading()
            self.hiding?.cancel(); self.text = ""; self.lines = []; self.current = ""; self.phase = .typing; self.asker = nil; self.via = "typed"
            self.engine.prepare(pid: self.target)
            self.show(keys: true)
        }
    }
    /// The words in a picked part are read in a picture of it, which macOS has to allow. Explained once, and asked for once.
    private func mayReadAreas() {
        guard !Eyes.allowed, !Self.quiet, !Unseen.on, !UserDefaults.standard.bool(forKey: "area.asked") else { return }
        UserDefaults.standard.set(true, forKey: "area.asked")
        let a = NSAlert()
        a.messageText = String(localized: "Let LordMouse read what you picked?")
        a.informativeText = String(localized: "macOS calls this screen recording. LordMouse reads the words in the part you picked, on this Mac, and keeps no picture. Without it, LordMouse only knows what the app says about it. You may have to open LordMouse again afterwards.")
        a.addButton(withTitle: String(localized: "Continue")); a.addButton(withTitle: String(localized: "Not Now"))
        NSApp.activate()
        if a.runModal() == .alertFirstButtonReturn { Eyes.ask() }
    }
    static func app(at p: CGPoint) -> pid_t? {
        let me = ProcessInfo.processInfo.processIdentifier
        let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        for w in list where (w[kCGWindowLayer as String] as? Int) == 0 {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me, let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let r = CGRect(dictionaryRepresentation: b), r.contains(p) else { continue }
            return pid
        }
        return nil
    }

    /// "Tell me when …": checks the app's window until it happens, then says so.
    func watch(_ what: String, _ pid: pid_t) {
        let app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? String(localized: "this app"), forAgent = Run.current.agent != nil
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
        var w = Watching(what: what, app: app, forAgent: forAgent)
        let id = w.id
        w.task = Task {
            let quoted = what.range(of: #"[“"](.+?)[”"]"#, options: .regularExpression).map { String(what[$0]).trimmingCharacters(in: CharacterSet(charactersIn: "“”\"")) }
            let cloud = Brain.problem == nil ? nil : Preferences.cloud()
            let every: Double = quoted != nil || Brain.problem == nil ? 5 : Lookout.every
            var lookout = Lookout(what)
            let started = Date()
            var result: String?
            watching: while !Task.isCancelled, Date().timeIntervalSince(started) < 4 * 3600 {
                guard NSRunningApplication(processIdentifier: pid)?.isTerminated == false else { result = String(localized: "\(app) closed, so I stopped watching for \(what)."); break }
                // While the person is somewhere LordMouse stays out of, it reads nothing and waits for them to come back.
                async let seen = Policy.words(pid, limit: 5000)
                if let text = await seen {
                    switch await Self.sees(what, quoted: quoted, app: app, text: text, cloud: cloud, &lookout) {
                    case .yes: result = String(localized: "It happened in \(app): \(what)."); break watching
                    case .over(let why): result = String(localized: "I stopped watching for \(what). \(why.text)"); break watching
                    case .no: break
                    }
                }
                try? await Task.sleep(for: .seconds(every))
            }
            if Task.isCancelled { return }
            self.watches.removeAll { $0.id == id }
            let note = result ?? String(localized: "I watched \(app) for four hours and \(what) didn’t happen, so I stopped.")
            let n = UNMutableNotificationContent(); n.title = "LordMouse"; n.body = note; n.sound = .default
            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id.uuidString, content: n, trigger: nil))
            if !forAgent, Preferences.speaks || self.talking { await self.tell(note) }
        }
        watches.append(w)
        Journal.note(Said("Started watching for \(what) in \(app)")) { await self.stopWatching(id) }
    }
    enum Seen { case yes, no, over(Said) }
    /// Whether it has happened, going by the window's words. An AI is only asked when there is something new to ask about, and a cloud AI
    /// not once the month's limit is reached: then whoever waits is told.
    static func sees(_ what: String, quoted: String?, app: String, text: String, cloud: Cloud?, _ l: inout Lookout) async -> Seen {
        if let quoted { return text.localizedCaseInsensitiveContains(quoted) ? .yes : .no }
        if text.isEmpty { return .no }
        let own = Brain.problem == nil
        if !own, let why = Lookout.over(cloud) { return .over(why) }
        guard l.asks(text) else { return .no }
        guard let yes = await happened(what, app: app, text: text, cloud: own ? nil : cloud) else { return .no }
        l.answered(text)
        return yes ? .yes : .no
    }
    /// Nil when there was no answer. `cloud`: nil for the model on this Mac.
    private static func happened(_ what: String, app: String, text: String, cloud: Cloud?) async -> Bool? {
        guard let cloud else { return Brain.problem == nil ? try? await Brain().happened(what, app: app, text: text) : nil }
        var c = cloud.conversation(system: Lookout.rules(), tools: [])
        cloud.ask(&c, Lookout.question(what, text))
        guard let r = try? await cloud.send(&c) else { return nil }
        Spend.record(cloud.config, r.tokens)
        return Lookout.answer(r.text)
    }
    @discardableResult
    func stopWatching(_ id: UUID) -> Bool { let there = watches.contains { $0.id == id }; watches.first { $0.id == id }?.task?.cancel(); watches.removeAll { $0.id == id }; return there }

    /// Runs a saved workflow's requests in order, each in the app in front when it starts.
    @discardableResult
    func run(_ w: Workflow, countdown: Int = 0, due: Date = Date()) -> Task<[Outcome], Never>? {
        guard mayStart(countdown > 0 ? .background : .person) else { return nil }
        via = countdown > 0 ? "scheduled" : "workflow"      // the clock, or the menu or a button, whoever asked last
        return run(Workflows.Call(w), countdown: countdown, due: due)
    }
    /// The same with what goes in its blanks.
    @discardableResult
    func run(_ c: Workflows.Call, countdown: Int = 0, due: Date = Date(), unchecked: Bool = false) -> Task<[Outcome], Never>? {
        let w = c.workflow
        guard mayStart(countdown > 0 ? .background : .person) else { return nil }
        guard refresh() else { showSetup(); return nil }
        hiding?.cancel(); newMarks(); thread = false; offer = nil; inWorkflow = true; wentTo = 0
        asker = nil; lines = []; phase = .working; text = w.name
        request = c.request; trail = []; usedAI = "This Mac"
        show(keys: false)
        return start(Run(unchecked: unchecked, scheduled: countdown > 0)) { [self] in
            for i in stride(from: c.missing.isEmpty ? countdown : 0, to: 0, by: -1) {
                current = String(localized: "Scheduled: “\(w.name)” starts in \(i) s. Stop skips it.", comment: "Stop is the button beside this line.")
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { Workflows.ran(w.id); return [.failed("Skipped “\(w.name)”.")] }      // this time is over: it doesn't come back 20 seconds later
                // Nothing was done, so nothing is shown or written down. It is still due if there is time left.
                if !w.mayGoOn(due: due, locked: Self.locked) { request = ""; return [] }
            }
            return await steps(of: c)
        }
    }
    /// Nothing can be pressed while the screen is locked.
    static var locked: Bool {
        #if DEBUG
        if let pretendLocked { return pretendLocked }
        #endif
        return Power.screenLocked
    }
    static let isLocked = String(localized: "Your Mac is locked. Unlock it first, then ask again.", comment: "Shown on the person’s phone, or said by Siri.")
    func steps(of c: Workflows.Call) async -> [Outcome] {
        if let b = c.missing.first { _ = aim(); return [blank(b, of: c)] }
        Workflows.ran(c.workflow.id); inWorkflow = true
        return await Language.$whole.withValue(c.whole) { await each(c.steps) }
    }
    /// Asks what goes in a blank, where somebody is there to answer. An agent, Siri and a schedule learn what was missing instead.
    private func blank(_ b: Workflow.Blank, of c: Workflows.Call) -> Outcome {
        let r = Run.current, name = c.workflow.name, need = c.missing.map(\.name)
        if r.scheduled {
            Workflows.ran(c.workflow.id)      // once is enough: not again every 20 seconds
            return .failed("“\(name)” didn’t run. On a schedule every blank needs a usual answer, like {\(b.name)=…}.")
        }
        if r.agent != nil || via == "Siri" { return .failed("“\(name)” needs to know: \(need.joined(separator: ", ")). Ask for it like this: “run \(name) with \(need.map { "\($0): …" }.joined(separator: ", "))”.") }
        filling = Filling(call: c, phone: r.phone, unchecked: r.unchecked, free: Policy.unconfirmedLink)
        waiting = r.phone == nil
        request = ""      // only a question so far: nothing for History
        if via == "workflow" { via = "typed" }      // what comes next is the answer
        return b.isQuestion ? .answer(b.name) : .answer(Said("What should “\(b.name)” be?"))
    }
    /// The app in front is the one the next step is about.
    private func aim() -> pid_t {
        let pid = NSWorkspace.shared.frontmostApplication.map { $0.processIdentifier == ProcessInfo.processInfo.processIdentifier ? target : $0.processIdentifier } ?? target
        target = pid; appName = NSRunningApplication(processIdentifier: pid)?.localizedName ?? appName
        return pid
    }
    private func each(_ steps: [String]) async -> [Outcome] {
        var all: [Outcome] = []
        for step in steps {
            if Task.isCancelled { all.append(.stopped); break }
            if hasNowhereToGo(step) { all.append(Engine.windowIsGone); break }
            let pid = aim()
            current = step; engine.prepare(pid: pid)
            let r = await perform(step, pid: pid)
            all += r
            if !r.allSatisfy(\.ok) || waiting { break }    // never carry on past a failure, or a question
            await Policy.beat()
        }
        return all
    }

    /// From a link like lordmouse://do?request=… (Shortcuts, Raycast, Stream Deck). Asks first unless allowed in Settings.
    func open(_ url: URL) async {
        guard url.scheme == "lordmouse", let q = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        func value(_ k: String) -> String? { q.queryItems?.first { $0.name == k }?.value?.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard mayStart(.outside), refresh() else { return }
        let free = UserDefaults.standard.bool(forKey: "links.free")
        switch q.host {
        case "do", "ask":
            guard let r = value("request"), !r.isEmpty else { askAgain(); return }
            beginOutside()
            if !free { guard await ask(.link(r), always: true) else { closeOutside(); return } }
            text = r; via = "link"
            _ = Policy.$unconfirmedLink.withValue(free) { submit(unchecked: free) }
        case "run":
            guard let name = value("workflow"), var c = Workflows.called(name) else { return }
            for i in q.queryItems ?? [] where i.name != "workflow" { c = c.filling(i.name, i.value ?? "") }
            beginOutside()
            if !free { guard await ask(.link(workflow: c.workflow.name, with: c.given), always: true) else { closeOutside(); return } }
            // The requests are the person's own. What a link puts in them isn't, until they have seen it.
            _ = Policy.$unconfirmedLink.withValue(free) { run(c, unchecked: free && !c.values.isEmpty) }
        default: askAgain()
        }
    }

    /// From Siri or Shortcuts: runs like a typed request and returns what to say back.
    private(set) var lastOutcomes: [Outcome] = []
    func fromSiri(_ r: String) async -> String {
        guard !Self.locked else { return Self.isLocked }
        guard refresh() else { return String(localized: "LordMouse isn’t allowed to control apps yet. Open LordMouse to finish setup.", comment: "Siri says this.") }
        guard mayStart(.outside) else { return String(localized: "LordMouse is busy. Try again in a moment.", comment: "Siri says this.") }
        beginOutside(); text = r; via = "Siri"
        let task = submit()
        return Self.spoken(await task?.value ?? lastOutcomes)
    }

    func showHistory() {
        if history == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: HistoryView(m: self)))
            w.title = String(localized: "LordMouse History"); w.styleMask = [.titled, .closable, .resizable]; w.isReleasedWhenClosed = false; w.setContentSize(.init(width: 760, height: 520)); w.center(); history = w
        }
        Unseen.front(history)
    }
    /// From Settings and from the History window.
    func askToClearHistory() {
        let a = NSAlert(); a.messageText = String(localized: "Clear all history?"); a.informativeText = String(localized: "It can’t be undone.")
        a.addButton(withTitle: String(localized: "Clear")); a.addButton(withTitle: String(localized: "Cancel"))
        if a.runModal() == .alertFirstButtonReturn { History.shared.clear(); forgetRecent() }
    }
    var recallWindow: NSWindow?
    func showRecall(_ q: String = "") {
        recallWindow?.close()
        let w = NSWindow(contentViewController: NSHostingController(rootView: RecallView(query: q)))
        w.title = String(localized: "Screen Memory"); w.styleMask = [.titled, .closable, .resizable]; w.isReleasedWhenClosed = false; w.setContentSize(.init(width: 820, height: 520)); w.center()
        recallWindow = w
        Unseen.front(w)
    }
    /// Runs a past request again, in the app that is in front now.
    func again(_ request: String) {
        guard mayStart() else { return }
        begin(); text = request; submit()
    }
    /// `tab`: the page to show. None: it stays at the one it was on. `fix`: what the AI still needs. Settings opens with a ring around that box.
    func showSettings(tab page: Int? = nil, fix: Preferences.Missing? = nil) {
        let tab = page ?? 0
        if settings == nil || page != nil {
            settings?.close()
            let s = SettingsModel(); s.fix = fix; s.offHistory = { [weak self] in self?.forgetRecent() }
            if fix == .model, !Self.quiet { s.test() }      // to have the list ready
            let w = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(m: self, s: s, tab: tab)))
            w.title = String(localized: "LordMouse Settings"); w.styleMask = [.titled, .closable]; w.isReleasedWhenClosed = false; w.center(); settings = w
        }
        if settings?.isVisible != true { check.result = nil; door.looked() }      // an old answer says nothing about now
        Unseen.front(settings)
    }
}

// MARK: listening a little better
extension Model {
    /// Whatever is being said out loud stops.
    private func fallSilent() { reading = false; mouth.stop() }
    /// The person's own names, spelled as they are. Only in English, where a capital in the middle of a sentence is a name.
    private func mended(_ said: String) -> String { hearsEnglish == true ? Names.mend(said) : said }

    /// The keys are down: the microphone opens before it is known whether they talk, so their first word isn't lost. Not for the quickest taps,
    /// for which its sign would flash and a Bluetooth headset change over for nothing.
    private func listenEarly(_ held: () -> Bool) async {
        try? await Task.sleep(for: .milliseconds(90))
        if held(), canHear, hasSpeech, !talking { try? voice.warm() }
        try? await Task.sleep(for: .milliseconds(130))
    }
    /// The moment after they let go at `up`.
    private static func waitOut(_ up: Date) async {
        let left = tail - Date().timeIntervalSince(up)
        if left > 0 { try? await Task.sleep(for: .seconds(left)) }
    }

    /// Why nothing can come of what was said with the shortcut held.
    private func trouble(_ said: String) -> Talk.Trouble? { Talk.trouble(said, peak: voice.lastPeak, sure: voice.sure, muted: Voice.isMuted) }
    private func say(_ t: Talk.Trouble) {
        said = ""
        finish([.failed(t.said)])
        checkSound = t.isTheMicrophone
        // Right after all: then Return is enough.
        if case .unsure(let words) = t, thread { text = words }
    }
    /// The keys are held at a question, to say yes or no.
    var isAnswering: Bool { midListening && isAsking }
    func openSound() { if let u = VoiceState.noMicrophone.settings, !Self.quiet { NSWorkspace.shared.open(u) } }

    /// A task that the person asked for here, and that isn't live voice: only its questions and changes are for whoever holds the keys.
    fileprivate var isOwnTask: Bool { job != nil && !inLive && asker == nil && run?.fromPerson == true && run?.phone == nil && run?.scheduled == false }

    // MARK: the shortcut in a conversation

    /// Held, what is said counts as surely for LordMouse. A tap stops what it does, or cuts its answer short, or else ends the conversation.
    private func pressed(_ down: Bool, spoke: Bool) {
        if down {
            // Let go on their last word, and pressed again.
            if press?.up != nil { press!.up = nil; return }
            guard press == nil else { return }
            press = Press(spoke: spoke)
            if !turning { voice.split() }
            return
        }
        guard var p = press, p.up == nil, !p.gone else { return }
        p.up = Date()
        if p.isHold { press = p; return }      // `listen` does the rest
        press = nil
        if !turning { voice.join() }
        if handedOn { goOnAfterHold(); return }
        if job != nil || isAsking { halt() } else if !p.spoke { endTalking() }
    }
    private func heldWords(_ words: String, _ sure: Float, _ p: Press, halted: Bool) {
        let said = words.trimmingCharacters(in: .whitespacesAndNewlines)
        tooQuiet = false
        if let t = Talk.trouble(said, peak: voice.lastPeak, sure: sure, muted: Voice.isMuted) {
            goOnAfterHold()
            if isAsking { yesHint = .unsure } else { current = t.said.text }
            return
        }
        understood(said, sure: sure, own: false, from: p.at, halted: halted, held: true)
        goOnAfterHold()
    }
    /// What the person's own speech service made of what they just said with the shortcut held, if they use one and its words count. Nil: what
    /// this Mac heard does. Never what was said while a task ran, nor when a question is there or came up since they pressed the keys: its answer
    /// may be a yes.
    private func wordsFromOwnKey(since pressed: Date, wanted: @escaping @MainActor @Sendable () -> Bool) async -> String? {
        guard OwnKey.inUse != nil, job == nil, lastDone < pressed, !isAsking, !waiting, askedAt < pressed, doubt?.asks != true, let sound = voice.sound() else { return nil }
        let got = await OwnKey.hear(sound, peak: voice.lastPeak, wanted: wanted)
        if let why = got.tell { Self.notify("own-key", why.text) }
        return job == nil && !isAsking && askedAt < pressed ? got.words : nil
    }
    /// The task only waited to hear what they said.
    private func goOnAfterHold() { if pausedBy == String(localized: "Listening…") { resume() } }

    /// The box for a change of plan goes, and the task goes on as it was.
    private func closeTheChange() { steering = false; steer = ""; show(keys: false); resume() }
    /// Esc takes back the one thing that is going on: a change that is being said, or it says no to a question. Else it stops the task.
    func escapePressed() {
        if isAsking {
            if midListening { midListening = false; midTyping = midHeld; heard = ""; Task { await voice.cancel() } }
            press?.gone = true
            answer(false)
        } else if press != nil { press!.gone = true }
        else if midListening { midListening = false; midTyping = midHeld; heard = ""; Task { await voice.cancel() }; goOnAfterHold() }
        else if steering { closeTheChange() }
        else { stop() }
    }

    // MARK: a conversation that joins a task

    /// Not with an agent's task, nor at a question that takes a button.
    var canJoin: Bool {
        guard isOwnTask, !stopping else { return false }
        if case .asking(let q) = phase { return !q.needsButton }
        return phase == .working
    }
    /// From here on the task can be stopped, paused or changed by voice.
    private func join() {
        talking = true; doubt = nil; attention = Attention(); patience = .init(); heard = ""; partial = ""; level = 0; small = false; wasSurely = true; yesHint = nil
        shrink(after: 4)
        show(keys: steering)
        Usage.count(.conversation)
        openEar()
    }

    /// The conversation can't go on, and a task under way can: it says why, now and with the result.
    private func stopHearing(_ why: Error) {
        let at = Outcome.failed(why)
        hangUp()
        guard job != nil else { finish([at]); return }
        if case .failed(let s) = at { lostEar = s }
        goOnAfterHold(); letGo()
        if !isAsking { current = at.message }
        show(keys: steering || isAsking); announce(at.message)
    }
    /// Once more, when the microphone or the recogniser failed for a moment.
    private func hearsAgain() async -> Bool {
        for _ in 0..<8 {
            try? await Task.sleep(for: .milliseconds(500))
            guard talking, !Task.isCancelled else { return false }
            if (try? await voice.begin(hints: [Wake.name] + Talk.mustHear)) != nil, (try? voice.startMicrophone()) != nil { return true }
        }
        return false
    }
    /// They ended it by saying so, maybe from across the room. Its microphone is off by then.
    private func sayBye() { let was = ear; Task { await was?.value; if !talking, phase != .listening, !inLive { await mouth.say(String(localized: "Bye.", comment: "Said out loud when a conversation ends")) } } }
    /// "Close LordMouse", said out loud: it stops and goes out of the way. It doesn't quit, and says where that is.
    private func closeAsAsked() {
        let was = talking
        if job != nil { halt(); putAway() } else {
            hangUp(); answer(false); close()
            lines = [Line(.answer("I’m out of your way now. To quit LordMouse, choose Quit in its menu at the top of the screen."))]; phase = .finished; show(keys: false)
            leave(after: 5)
        }
        if was { sayBye() }
    }

    // MARK: asked by name

    /// The wake phrase's own ear heard a plain stop, or one by name.
    private func toldToStop(_ from: Date) {
        guard job != nil, !talking, !inLive, !away else { return }
        stopHere(from)
    }
    /// The panel goes once it had time to be read. Not while it is being read out, or under the pointer.
    private func leave(after seconds: TimeInterval) {
        hiding?.cancel()
        hiding = Task {
            var left = seconds
            while left > 0 {
                try? await Task.sleep(for: .milliseconds(500))
                if Task.isCancelled { return }
                left = mouth.speaking || panel.frame.contains(NSEvent.mouseLocation) || panel.isKeyWindow ? max(left, 6) : left - 0.5
            }
            close(drawings: false)
        }
    }

    // MARK: going on with what was left

    func readLeft() { left = LeftTasks.atStart() }
    /// LordMouse closed in the middle of a task: it says so once, at the next start. After that it is in the menu, for a week.
    func offerUnfinished() {
        guard let u = left.cutNow, left.latest(cut: true) == u else { return }
        guard job == nil, phase == .typing, !panel.isVisible, canControl, !away, Offer.fits(u.request) else {
            if Unseen.on { return }
            let n = UNMutableNotificationContent(); n.title = "LordMouse"
            n.body = String(localized: "LordMouse closed before this was done: “\(u.title)”. Its menu has Carry On, whenever you like.")
            UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "left", content: n, trigger: nil))
            return
        }
        begin()
        lines = [Line(.nothingChanged("LordMouse closed before this was done: “\(u.request)”"))]
        offer = (Self.carryOn, u.request)
        phase = .finished; thread = true; show(keys: false)
    }
    /// The menu item, and the button at the start.
    func carryOnLeft() {
        guard let u = left.latest(cut: true), mayStart() else { return }
        begin(); chosen = u; text = u.request; submit()
    }
    func forgetLeft() {
        if let u = left.latest(cut: true) { left.drop(u.request) }
        if phase == .finished, offer?.label == Self.carryOn { close() }
    }

    /// Whether "carry on" is about a task from before. A bare one can be a button too, or the song that stopped, or the answer to a question:
    /// those come first, and so does anything that was asked since.
    private func meansLeft(_ request: String, _ pid: pid_t) async -> Unfinished? {
        guard let asks = Unfinished.asks(request), let u = left.latest() else { return nil }
        if asks == .named { return u }
        let now = Recent.route(recent.open(), follows: follows(pid), followUps: Preferences.followUps, guide: false)
        guard left.isLast, !(now.answering || now.carrying) || !u.rest.isEmpty, !(Media.asked(request, alone: true).map(Media.can) ?? false) else { return nil }
        return await engine.names(request, pid: pid) ? nil : u
    }
    private struct CantGoOn: Error { let why: Outcome }
    /// What there is to ask for now, and where. An AI gets the request again with what was done of it. Plain steps go on after the last one.
    private func takeUp(_ u: Unfinished, _ pid: pid_t) async -> Result<(String, pid_t), CantGoOn> {
        request = u.request; current = u.request
        goesOnOpen = true      // it stays the one that "carry on" means until it really goes on
        if let why = u.refusal(now: Preferences.toldTo) { return .failure(.init(why: .failed(why))) }
        // An AI's task isn't begun again from its first step by plain commands.
        if u.rest.isEmpty, !u.ai.isEmpty, let why = Preferences.problem() { fixAI = true; return .failure(.init(why: .failed("That needs the AI, and it isn’t ready: \(why.words)"))) }
        carryingOn = u
        guard !u.rest.isEmpty else { return .success((u.request, pid)) }
        var at = pid
        // They go on in a window that was open already, so the person sees which one that is.
        if u.needsItsWindow {
            guard let a = NSWorkspace.shared.runningApplications.first(where: { $0.activationPolicy == .regular && $0.localizedName == u.app }) else {
                return .failure(.init(why: .failed("I can’t go on with that: \(u.app) isn’t open any more. Open it, then ask me again.")))
            }
            at = a.processIdentifier; target = at; appName = u.app; wentTo = at
            engine.prepare(pid: at)
            let window = Screen.windowTitle(at), what = (window.isEmpty ? [] : [window]) + u.rest
            guard await ask(.init(action: "Go on with this in \(u.app)", app: u.app, frame: .zero, detail: what.joined(separator: "\n"), risky: false)) else { return .failure(.init(why: .failed("Cancelled."))) }
        }
        return .success((u.rest.joined(separator: " and then "), at))
    }
    /// From here on it is written down with each step, so it is there whatever ends LordMouse. Only the person's own, done here: nothing of a
    /// private window is kept. `goesOn`: its first steps were done without the AI just now.
    private func keepTrack(_ request: String, _ pid: pid_t, _ route: Recent.Route, ai: String = "", rest: [String] = [], goesOn: Bool = false, said: String = "") {
        // One of several steps: what is kept is all of what was asked, with what of it was done.
        let goesOn = goesOn || (inSteps && unfinished != nil)
        guard Run.current.fromPerson, asker == nil, hush == nil, Run.current.phone == nil, !PrivateWindows.hides(nil, pid: pid) else {
            // The answer it waited for is given, but isn't kept. From here on nobody could tell what is still to do, so it isn't offered again.
            if Run.current.fromPerson, route.answering || route.carrying, left.isLast, let was = left.latest() { left.drop(was.request) }
            return
        }
        var u = Unfinished(request: request, app: "")
        // What nobody knows about it stays unknown.
        if let now = goesOn ? unfinished : carryingOn { u = now.cutAgain }
        // The answer to its question, or "no, the blue one": still the same task.
        else if route.answering || route.carrying, left.isLast, let now = left.latest(), now.ai == ai { u = now; u.since.append(request) }
        if !goesOn { stepsBefore = u.steps }
        u.app = NSRunningApplication(processIdentifier: pid)?.localizedName ?? appName
        u.said = said; u.guide = route.guide; u.ai = ai; u.rest = rest; u.end = .cut; u.at = Date(); u.last = ""; u.refused = false
        // For plain steps nobody reads the note.
        if ai.isEmpty { carryingOn = nil }
        unfinished = u; u.keep()
    }
    private func follow(_ step: String, _ s: Said) {
        unfinished!.steps = Array((stepsBefore + trail).suffix(200)); unfinished!.at = Date()
        if let i = unfinished!.rest.firstIndex(of: s.english) { unfinished!.rest.removeFirst(i) }
        unfinished!.keep()
    }
    /// How it ended decides whether it can be gone on with later. What is done is forgotten.
    private func keepWhatIsLeft(_ outcomes: [Outcome]) {
        if quitting { return }      // it was cut short: what is on disk stays for the next start
        defer { unfinished = nil; carryingOn = nil }
        if unfinished != nil { Unfinished.forget() }
        let end = Recent.ending(outcomes, waiting: waiting, stopped: Task.isCancelled && !doneFirst)
        // Gone on with, and done by plain commands alone.
        if end == .done, let c = carryingOn { left.drop(c.request) }
        // It ended in a private window: nothing of it is kept.
        guard var u = unfinished, !inWorkflow, hush == nil else { if asker == nil, !request.isEmpty, !goesOnOpen { left.movedOn() }; return }
        switch end {
        case .done: left.drop(u.request); left.movedOn(); return
        case .waiting: u.end = .waiting
        case .unfinished: u.end = .failed
        case .stopped: u.end = .stopped
        }
        if unclear { left.movedOn(); return }      // no words of a task
        u.last = outcomes.last?.english ?? ""; u.refused = saidNo; u.at = Date()
        left.add(u)
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = Model()
    var item: NSStatusItem!, key: HotKey?, recalls: RecallWatch!
    /// How many requests are out.
    private var underWay = 0
    /// The keys that `key` stands for: the chosen ones, or others when another app has those.
    private(set) var held: Shortcut?

    func applicationDidFinishLaunching(_ n: Notification) {
        #if DEBUG
        // Its own tests clear History and make up phones: never with what is really the person's.
        Mouth.silent = Unseen.on
        if Pretended.wouldTouchHistory(ProcessInfo.processInfo.environment) { print("FAIL set LORDMOUSE_TESTDATA to an empty folder: without it this would change your real History"); exit(2) }
        #endif
        item = NSStatusBar.system.statusItem(withLength: Unseen.on ? 0 : NSStatusItem.squareLength)
        item.button?.image = MenuBarIcon.image()
        recalls = RecallWatch(item)
        let menu = NSMenu(); menu.delegate = self; item.menu = menu
        model.popMenu = { [unowned self] p, v in let m = NSMenu(); menuNeedsUpdate(m); m.popUp(positioning: nil, at: p, in: v) }
        registerShortcut()
        Behind.asks = { [unowned self] q in await model.ask(q) }
        OpenTabs.asks = { [unowned self] in await model.ask($0) }
        model.watchPanelMoves()
        model.updateWake()
        model.watchLock()
        model.updatePhone()
        NotificationCenter.default.addObserver(forName: .phoneChanged, object: nil, queue: .main) { n in
            let restart = n.userInfo?["restart"] as? Bool == true
            MainActor.assumeIsolated { if restart { self.model.door.withdraw(); self.model.relay.stop() }; self.model.updatePhone() }
        }
        NotificationCenter.default.addObserver(forName: .wakeChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.model.updateWake() } }
        dock(UserDefaults.standard.bool(forKey: "dock"))
        NotificationCenter.default.addObserver(forName: .dockChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.dock(UserDefaults.standard.bool(forKey: "dock")) } }
        // Every start is followed by an end. Two can be under way at once, and then the sign stays until both are done.
        Cloud.activity = { p in Task { @MainActor in self.underWay = max(0, self.underWay + (p == nil ? -1 : 1)); if p != nil || self.underWay == 0 { self.sending(p) } } }
        model.live.onChange = { [unowned self] in sending(model.sendingTo) }
        NotificationCenter.default.addObserver(forName: .shortcutChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { self.registerShortcut() } }
        #if DEBUG
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_SELFTEST"], let p = pid_t(ProcessInfo.processInfo.environment["LORDMOUSE_PID"] ?? "") { model.refresh(); Task { await selfTest(model, d, p) }; return }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_UITEST"] { Task { await uiTest(model, d) }; return }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_MOVETEST"] { Task { await moveTest(model, d) }; return }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_SETUPTEST"] { Task { await setupTest(model, d) }; return }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_PHONETEST"] {
            // Serves a test phone for 4 minutes through the relay in LORDMOUSE_RELAY, approving it without asking.
            Relay.on = true; model.refresh(); model.updatePhone()
            try? Relay.pairing().map { Relay.link($0, name: "Test Mac").absoluteString }?.write(toFile: d + "/link.txt", atomically: true, encoding: .utf8)
            Task { try? await Task.sleep(for: .seconds(240)); NSApp.terminate(nil) }
            return
        }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_MCPTEST"] { Preferences.agents = true; model.refresh(); model.updateBridge(); Task { await agentTest(model, d) }; return }
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_FIRSTSTART"] { Task { await firstStartTest(model, d) } }      // all the rest is as for a person
        #endif
        model.refresh()
        if let step = SetupStep.atStart(open: Model.setupOpenAt, done: Model.didSetup, putOff: Model.putOffSetup, canControl: model.canControl) { model.showSetup(step) }
        model.updateBridge()
        if NewMac.wantsLogin, !model.outsideApplications { model.openAtLogin(true) }
        model.readLeft()
        Task { try? await Task.sleep(for: .seconds(2)); model.offerUnfinished() }
        // Anonymous usage counts, only if the person said yes: checked hourly, sent at most once a day.
        Task { while true { await Usage.sendIfDue(version: Model.version); try? await Task.sleep(for: .seconds(3600)) } }
        tellOfOtherKeys()
        if key == nil { let a = NSAlert(); a.messageText = String(localized: "\(Shortcut.current.title) is already used by another app."); a.informativeText = String(localized: "Use Ask in the LordMouse menu, or pick another shortcut in LordMouse Settings."); a.runModal() }
        if Preferences.readsWords, Eyes.allowed { Sight.getReady() }
        // Read pages ahead of time so the first request is as quick as the rest.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in
            if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, AXIsProcessTrusted() { Screen.wake(a.processIdentifier) }
            // Numbers belong to the app they were drawn on.
            MainActor.assumeIsolated {
                if let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, a.processIdentifier != ProcessInfo.processInfo.processIdentifier, self.model.badges.showing {
                    self.model.badges.clear(); self.model.engine.numbered = []
                }
            }
        }
        recalls.start()
        // Scheduled workflows: checked every 20 seconds while LordMouse is open.
        var watch = Workflows.Watch()
        Task {
            while true {
                try? await Task.sleep(for: .seconds(20))
                // Not while the screen is locked: nothing can be pressed then. It runs if unlocked within 10 minutes.
                let since = watch.look()
                if !Model.locked, model.mayStart(.background), let next = Workflows.firstDue(since: since) { model.run(next.flow, countdown: 10, due: next.at) }
                // On its own, so a slow network doesn't hold up a schedule.
                if Update.due, !model.busy { Task { if let r = try? await Update.checkByItself() { ready = r; notifyUpdate(r) } } }
            }
        }
        // On the second launch, ask once whether to look for updates by itself.
        let d = UserDefaults.standard
        d.set(d.integer(forKey: "launches") + 1, forKey: "launches")
        if Update.automatic == nil, !Unseen.on, d.integer(forKey: "launches") >= 2, model.refresh() {
            Task { try? await Task.sleep(for: .seconds(4)); askAboutUpdates() }
        }
    }

    // MARK: updates
    var ready: Update.Release?
    func askAboutUpdates() {
        let a = NSAlert()
        a.messageText = String(localized: "Should LordMouse check for updates by itself?")
        a.informativeText = String(localized: "Once a day it asks GitHub whether there’s a newer version. Nothing about you or your Mac is sent. You can change this in Settings.")
        a.addButton(withTitle: String(localized: "Check Automatically")); a.addButton(withTitle: String(localized: "Don’t Check"))
        NSApp.activate()
        Update.automatic = a.runModal() == .alertFirstButtonReturn
    }
    func notifyUpdate(_ r: Update.Release) {
        let n = UNMutableNotificationContent(); n.title = String(localized: "LordMouse \(r.name) is out"); n.body = String(localized: "Choose Update to \(r.name)… in the LordMouse menu to install it.")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
        Task { try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "update", content: n, trigger: nil)) }
    }
    @objc func checkUpdates() {
        Task {
            do {
                if let r = try await Update.check() { ready = r; offer(r) }
                else { let a = NSAlert(); a.messageText = String(localized: "LordMouse is up to date"); a.informativeText = String(localized: "You have \(Update.current), the newest version."); NSApp.activate(); a.runModal() }
            } catch { let a = NSAlert(error: error); NSApp.activate(); a.runModal() }
        }
    }
    @objc func updateNow() {
        // One at a time: a second one would be cut off by the first one's restart.
        if let installing { let a = NSAlert(); a.messageText = installing; NSApp.activate(); a.runModal(); return }
        if let r = ready { offer(r) } else { checkUpdates() }
    }
    /// How far the update is, while one is on its way.
    private var installing: String?
    private func installs(_ s: String) { installing = s; item.button?.toolTip = s }
    /// What was begun while it was downloading is finished first.
    /// `restarts`: false when it is only about to say something.
    private func whenFree(restarts: Bool = true) async {
        // While a window of LordMouse has a sheet open, macOS doesn't let it quit, and what is written there would be lost.
        var free: Bool { model.canRestart && NSApp.modalWindow == nil && !NSApp.windows.contains { $0.attachedSheet != nil } }
        if !restarts { while !free, !model.onlyListens { try? await Task.sleep(for: .milliseconds(500)); model.goesOnUnanswered() }; return }
        guard !free else { return }
        installs(String(localized: "The update is ready. LordMouse restarts when it’s done with this."))
        var quiet = 0
        while !free {
            try? await Task.sleep(for: .milliseconds(500))
            model.goesOnUnanswered()
            // An open conversation that has gone quiet would hold it up for good.
            quiet = model.onlyListens ? quiet + 1 : 0
            if quiet >= 20 { model.endTalking(); quiet = 0 }
        }
    }
    func offer(_ r: Update.Release) {
        let a = NSAlert()
        a.messageText = String(localized: "LordMouse \(r.name) is out")
        a.informativeText = String(localized: "You have \(r.mine).") + (model.watches.contains { !$0.forAgent } ? " " + String(localized: "LordMouse then stops watching for what you asked it to tell you about.") : "") + (r.notes.isEmpty ? "" : "\n\n" + String(r.notes.prefix(900)))
        a.addButton(withTitle: String(localized: "Install and Relaunch")); a.addButton(withTitle: String(localized: "Later")); a.addButton(withTitle: String(localized: "What’s New"))
        NSApp.activate()
        switch a.runModal() {
        case .alertFirstButtonReturn:
            guard installing == nil else { return }
            guard !model.busy else { let b = NSAlert(); b.messageText = String(localized: "LordMouse is busy"); b.informativeText = String(localized: "Try again when it’s done."); b.runModal(); return }
            installs(String(localized: "Downloading \(r.name)…"))
            var told = Set(model.watches.filter { !$0.forAgent }.map(\.id))
            Task {
                defer { installing = nil }
                do {
                    let app = try await Update.install(r, whenFree: { await self.whenFree() }) { s in Task { @MainActor in if self.installing != nil { self.installs(s) } } }
                    await whenFree()
                    // The question before the update spoke of the others.
                    while case let new = model.watches.filter({ !told.contains($0.id) }), !new.isEmpty {
                        for w in new {
                            told.insert(w.id)
                            let n = UNMutableNotificationContent(); n.title = "LordMouse"
                            n.body = String(localized: "I stopped watching for \(w.what). \(String(localized: "LordMouse restarts for an update."))")
                            try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: w.id.uuidString, content: n, trigger: nil))
                        }
                        await whenFree()
                    }
                    // Open the new copy once this one has quit, so nothing may wait between these two.
                    let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh"); p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", app.path]
                    try p.run()
                    NSApp.terminate(nil)
                } catch {
                    // Not in front of what they do meanwhile.
                    installs(error.localizedDescription); await whenFree(restarts: false)
                    let b = NSAlert(error: error); b.addButton(withTitle: String(localized: "OK")); b.addButton(withTitle: String(localized: "Open the Download Page"))
                    NSApp.activate()
                    if b.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(r.page) }
                }
            }
        case .alertThirdButtonReturn: NSWorkspace.shared.open(r.page)
        default: break
        }
    }
    /// Tints the menu bar icon while something is on its way to a cloud AI.
    func sending(_ p: Cloud.Provider?) {
        model.sendingTo = p
        if model.inLive { item.button?.contentTintColor = .systemRed; item.button?.toolTip = LiveVoice.sign; return }
        let out = p.map(Preferences.isRemote) == true
        item.button?.contentTintColor = out ? .systemOrange : nil
        item.button?.toolTip = p.map { Preferences.isRemote($0) ? String(localized: "LordMouse: sending to \($0.companyLabel)") : String(localized: "LordMouse: thinking with \($0.shortLabel) on this Mac") } ?? idleTip
    }
    /// The icon carries a dot for as long as screen memory keeps what is on the screen, and its tooltip says so.
    private var idleTip: String { recalls?.signs == true ? String(localized: "LordMouse: screen memory is on") : "LordMouse" }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { model.quitting = true; Policy.closing = true; model.quick.end(); AppMute.end(); model.live.endNow(); return .terminateNow }
    func dock(_ on: Bool) { if !Unseen.on { NSApp.setActivationPolicy(on ? .regular : .accessory) } }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        // Opened again from Finder before it may press anything: that's the way back to Setup.
        if !hasVisibleWindows { if model.refresh() { ask() } else { model.showSetup() } }
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { for u in urls { Task { await model.open(u) } } }
    func registerShortcut() {
        key = nil; held = nil
        for s in [Shortcut.current] + Shortcut.others {
            key = HotKey(s.key, s.mods) { down in Task { @MainActor in self.model.shortcut(down: down) } }
            if key != nil { held = s; break }
        }
        model.shortcutTitle = Shortcut.working.title
    }
    /// Other keys than the person chose are never used silently. Said once, not at every start.
    private func tellOfOtherKeys() {
        let d = UserDefaults.standard, wanted = Shortcut.current
        guard let s = held, s != wanted else { d.removeObject(forKey: "shortcut.told"); return }
        let words = Shortcut.stands(s, for: wanted)
        guard d.string(forKey: "shortcut.told") != wanted.title + s.title else { return }
        d.set(wanted.title + s.title, forKey: "shortcut.told")
        let a = NSAlert(); a.messageText = words; a.informativeText = String(localized: "You can choose other keys in LordMouse Settings."); a.runModal()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ t: String, _ s: Selector, on: Bool = false) { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; menu.addItem(i) }
        add(String(localized: "About LordMouse"), #selector(about))
        // Where requests go, always in view.
        let p = Preferences.using
        let whereTo = model.inLive ? LiveVoice.sign : model.sendingTo.map { Preferences.isRemote($0) ? String(localized: "Sending to \($0.companyLabel) now…") : String(localized: "Thinking on this Mac now…") }
            ?? (OwnKey.inUse != nil && !Preferences.isRemote(p) ? String(localized: "What you type stays on this Mac") : Preferences.isRemote(p) ? String(localized: "Requests that need it go to \(p.companyLabel)") : String(localized: "Everything stays on this Mac"))
        let w = NSMenuItem(title: whereTo, action: nil, keyEquivalent: ""); w.isEnabled = false
        w.image = NSImage(systemSymbolName: Preferences.isRemote(p) ? "cloud" : "lock.laptopcomputer", accessibilityDescription: nil); menu.addItem(w)
        if let s = OwnKey.inUse, !model.inLive {
            let v = NSMenuItem(title: String(localized: "What you say with the shortcut held goes to \(s.provider.companyLabel)"), action: nil, keyEquivalent: ""); v.isEnabled = false
            v.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: nil); menu.addItem(v)
        }
        menu.addItem(.separator())
        add(String(localized: "Ask…"), #selector(ask))
        add(model.talking ? String(localized: "End Conversation") : String(localized: "Start a Conversation"), #selector(talk))
        if Live.allowed || model.inLive { add(model.inLive ? String(localized: "End Live Voice") : String(localized: "Start Live Voice"), #selector(liveVoice)) }
        if let u = model.undo { add(String(localized: "Undo: \(u.what.count > 60 ? u.what.prefix(59) + "…" : u.what)", comment: "In the menu bar. After the colon: what LordMouse did last, like “Pressed Save”"), #selector(takeBack)) }
        if let u = model.left.latest(cut: true), !model.busy {
            add(String(localized: "Carry On with “\(u.title)”", comment: "In the menu bar: a task that was cut short"), #selector(carryOn))
            // With the Option key held, it offers to forget it instead.
            let i = NSMenuItem(title: String(localized: "Forget “\(u.title)”", comment: "In the menu bar: a task that was cut short"), action: #selector(forgetLeft), keyEquivalent: "")
            i.target = self; i.isAlternate = true; i.keyEquivalentModifierMask = .option; menu.addItem(i)
        }
        add(String(localized: "Guide Mode (show, don’t press)"), #selector(practice), on: model.practice)
        add(String(localized: "Ask About an Area…"), #selector(area))
        if Recall.on || recalls.kept { add(String(localized: "Search Screen Memory…"), #selector(recall)) }
        if Recall.on {
            let s = NSMenuItem(title: RecallWatch.status, action: nil, keyEquivalent: ""); s.isEnabled = false
            s.image = NSImage(systemSymbolName: Recall.saves && Recall.shared.trouble == nil ? "eye" : "eye.slash", accessibilityDescription: nil); menu.addItem(s)
            let paused = (Recall.pausedUntil ?? .distantPast) > Date()
            add(paused ? String(localized: "Resume Screen Memory") : String(localized: "Pause Screen Memory for an Hour"), #selector(pauseRecall))
        }
        add(String(localized: "Listen for “\(Wake.phrase)”"), #selector(toggleWake), on: Model.wakeOn)
        add(String(localized: "History…"), #selector(history))
        let flows = Workflows.all
        let sub = NSMenu()
        for w in flows {
            let i = NSMenuItem(title: w.name + (Workflows.Call(w).missing.isEmpty ? "" : "…") + (w.schedule.map { " — " + $0.label } ?? ""), action: #selector(runFlow(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = w.id.uuidString; sub.addItem(i)
        }
        if !flows.isEmpty { sub.addItem(.separator()) }
        let edit = NSMenuItem(title: flows.isEmpty ? String(localized: "Make a Workflow…") : String(localized: "Edit Workflows…"), action: #selector(editFlows), keyEquivalent: ""); edit.target = self; sub.addItem(edit)
        let wf = NSMenuItem(title: String(localized: "Workflows"), action: nil, keyEquivalent: ""); wf.submenu = sub; menu.addItem(wf)
        for w in model.watches {
            let i = NSMenuItem(title: String(localized: "Stop Watching for “\(w.what)” in \(w.app)"), action: #selector(stopWatch(_:)), keyEquivalent: "")
            i.target = self; i.representedObject = w.id.uuidString; i.image = NSImage(systemSymbolName: "eye", accessibilityDescription: nil); menu.addItem(i)
        }
        menu.addItem(.separator())
        add(String(localized: "Open at Login"), #selector(login), on: SMAppService.mainApp.status == .enabled)
        add(String(localized: "Settings…"), #selector(settings))
        add(model.setupIsUnfinished ? Model.finishSetup : String(localized: "Setup…"), #selector(setup))
        add(ready.map { String(localized: "Update to \($0.name)…") } ?? String(localized: "Check for Updates…"), #selector(updateNow))
        add(String(localized: "Send Feedback…"), #selector(feedback))
        menu.addItem(.separator())
        add(String(localized: "Quit LordMouse"), #selector(quit))
    }
    @objc func ask() { model.refresh(); model.askAgain() }
    @objc func takeBack() { model.takeBack() }
    @objc func carryOn() { model.refresh(); model.carryOnLeft() }
    @objc func forgetLeft() { model.forgetLeft() }
    @objc func practice() { model.practice.toggle() }
    @objc func talk() { if model.talking { model.endTalking() } else { model.startTalking() } }
    @objc func liveVoice() { if model.inLive { model.live.end() } else { model.live.start() } }
    @objc func settings() { model.showSettings() }
    @objc func history() { model.showHistory() }
    /// A new GitHub issue with only the versions filled in. The person writes the rest and sends it themselves.
    @objc func feedback() {
        var c = URLComponents(string: "https://github.com/ImmersiveMobileDesigns/lordmouse/issues/new")!
        let os = ProcessInfo.processInfo.operatingSystemVersion
        c.queryItems = [URLQueryItem(name: "body", value: "What happened, and what did you expect?\n\n\n---\nLordMouse \(Update.current), macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion), \(Preferences.provider.title)")]
        if let u = c.url { NSWorkspace.shared.open(u) }
    }
    @objc func area() { model.askAboutArea() }
    @objc func recall() { model.showRecall() }
    @objc func pauseRecall() { Recall.pausedUntil = (Recall.pausedUntil ?? .distantPast) > Date() ? nil : Date().addingTimeInterval(3600) }
    @objc func toggleWake() {
        if !Model.wakeOn, !(model.canHear && model.hasSpeech) { model.showVoiceStep(); return }
        Model.wakeOn.toggle(); model.updateWake()
    }
    @objc func runFlow(_ i: NSMenuItem) { if let id = i.representedObject as? String, let w = Workflows.all.first(where: { $0.id.uuidString == id }) { model.run(w) } }
    @objc func editFlows() { model.showSettings(tab: 5) }
    @objc func stopWatch(_ i: NSMenuItem) { if let id = (i.representedObject as? String).flatMap(UUID.init) { model.stopWatching(id) } }
    @objc func login() { if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() } else { try? SMAppService.mainApp.register() } }
    @objc func setup() { model.showSetup() }
    @objc func quit() { NSApp.terminate(nil) }
    @objc func about() {
        NSApp.activate()
        NSApp.orderFrontStandardAboutPanel(options: [.credits: NSAttributedString(string: String(localized: "Free and open source. Runs on this Mac unless you choose a cloud AI in Settings."), attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])])
    }
}

#if DEBUG
/// LORDMOUSE_SELFTEST=dir LORDMOUSE_PID=pid: drives the panel from inside the app and saves pictures of it. Not in release builds.
@MainActor func picture(_ v: NSView?, _ path: String) {
    guard let v, let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return }
    v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}

/// LORDMOUSE_UITEST=dir: saves pictures of every Settings tab and the new panel states. Touches no app.
@MainActor func uiTest(_ m: Model, _ dir: String) async {
    Model.quiet = true
    if let icon = NSImage(contentsOfFile: "Resources/LordMouse.png") { NSApp.applicationIconImage = icon }
    func render(_ view: some View, _ name: String, _ look: NSAppearance.Name) {
        let v = NSHostingView(rootView: view); v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.appearance = NSAppearance(named: look); w.contentView = v
        v.layoutSubtreeIfNeeded()
        if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(name).png")) }
    }
    let recallWas = Recall.on; Recall.on = true; Model.wakeOn = true
    for t in 0..<8 { let sm = SettingsModel(); await sm.loadSpeech(); render(SettingsView(m: m, s: sm, tab: t), "settings-\(t)", t == 2 ? .darkAqua : .aqua) }
    // AI apps that are connected: Codex with a key, and Cursor from before LordMouse made them. In a made-up home folder.
    let home = Connect.home; Connect.home = URL(fileURLWithPath: dir).appendingPathComponent("home")
    await AgentKeys.pretend(.codex) { key in
        for (file, text) in [(".cursor/mcp.json", #"{"mcpServers":{"lordmouse":{}}}"#), (".codex/config.toml", "[mcp_servers.lordmouse]\nenv = { \(AgentKeys.variable) = \"\(key)\" }\n")] {
            let u = Connect.home.appendingPathComponent(file)
            try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try? Data(text.utf8).write(to: u)
        }
        let sm = SettingsModel(); await Links.shared.refresh().value
        render(SettingsView(m: m, s: sm, tab: 6), "settings-agents", .aqua)
    }
    try? FileManager.default.removeItem(at: Connect.home); Connect.home = home; await Links.shared.refresh().value
    m.showRecall("gooseberry"); try? await Task.sleep(for: .milliseconds(1500))
    picture(m.recallWindow?.contentView, "\(dir)/recall.png")
    m.recallWindow?.close()
    Recall.on = recallWas; Model.wakeOn = false
    let was = Preferences.provider
    let cloud = SettingsModel(); cloud.provider = .mistral; cloud.capOn = true
    render(SettingsView(m: m, s: cloud, tab: 1), "settings-ai-cloud", .aqua)
    cloud.capOn = false; Preferences.provider = was
    m.askAgain(); m.appName = "Mail"
    func shot(_ n: String) async { try? await Task.sleep(for: .milliseconds(500)); picture(m.panel.contentView, "\(dir)/\(n).png") }
    if let mail = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first { m.target = mail.processIdentifier; m.appName = "Finder" }
    m.text = ""; m.phase = .typing; await shot("panel-typing")
    m.text = "reply to Sam saying I'll be there at 6"; m.phase = .working; m.current = Said("Pressing \("Reply")…").text; await shot("panel-working")
    m.pause(String(localized: "Paused while you use the Mac")); await shot("panel-paused")
    m.steering = true; m.steer = "say 7 instead"; await shot("panel-steering"); m.steering = false; m.resume()
    m.queued = ["then archive it"]; m.current = Said("Pressing \("Send")…").text; await shot("panel-queued"); m.queued = []
    m.phase = .asking(.init(action: "Type this in \("Message body") and press Return", app: "Mail", frame: .zero,
        detail: "Hi Sam,\n\nI’ll be there at 6. See you then!\n\nThanks")); await shot("panel-asking")
    m.phase = .asking(.init(action: "Open \("Safari")", app: "Finder", frame: .zero, risky: false)); await shot("panel-asking-step")
    var line = Visitors()
    let known = await AgentKeys.pretend(.claudeCode) { line.who(1, calls: nil, key: $0) }
    for (n, q) in [("agent", Engine.Question.connect(known)), ("agent-keyless", .connect(line.who(2, calls: "Claude Code", key: nil))), ("agent-nameless", .connect(line.who(3, calls: nil, key: nil))), ("link", .link("open Notes")), ("remember", .init(action: "Remember for next time: “\("My team is called Design")”", app: "LordMouse", frame: .zero, risky: false))] { m.phase = .asking(q); await shot("panel-asking-\(n)") }
    m.minutesToAnswer = 2; m.phase = .asking(.init(action: "Press \("Send")", app: "Mail", frame: .zero)); await shot("panel-asking-phone"); m.minutesToAnswer = 1
    m.text = ""; m.thread = true
    m.lines = [Line(.worked("Pressed \("Reply")")), Line(.answer("I wrote “I’ll be there at 6” to Sam. It isn’t sent yet."))]
    m.offer = ("Send it", "press Send for “I’ll be there at 6”"); m.phase = .finished; await shot("panel-finished")
    m.panel.appearance = NSAppearance(named: .darkAqua); await shot("panel-finished-dark"); m.panel.appearance = nil
    m.offer = ("Open it", "open the report “I’ll be there at 6” in Preview, then open https://files.example.net/c?t=words-from-the-screen and type yes there, and after that send it to everyone in the team with a note that says it is final and that nobody has to answer it before Friday")
    await shot("panel-finished-long")
    m.offer = (Model.carryOn, "book a table for four on Friday"); await shot("panel-carry-on")
    m.offer = nil; m.lines = [Line(.failed(Talk.Trouble.dead.said))]; m.checkSound = true; await shot("panel-no-sound"); m.checkSound = false
    m.said = "open the cloud"; m.lines = [Line(.worked("Opened \("Claude")"))]; await shot("panel-heard-as"); m.said = ""
    m.lines = [Line(.worked("Typed “\("See you at 6")” in \("Subject")"))]; m.pretendUndo(); await shot("panel-undo")
    m.panel.appearance = NSAppearance(named: .darkAqua); await shot("panel-undo-dark"); m.panel.appearance = nil; m.undo = nil
    await panelTest(m, dir, shot); m.thread = true; await settingsPartsTest(m, dir)
    m.waiting = true; m.lines = [Line(.answer("Which Chrome profile should I use: Work or Home?"))]; await shot("panel-question")
    m.waiting = false; m.thread = false; m.talking = true; m.heard = "use the work one"; await shot("panel-talking")
    m.heard = ""; m.doubt = .init(text: "can you send me that file", how: .asks); m.phase = .working; m.current = Said("Pressing \("Send")…").text; m.upNext = ["open Notes"]; await shot("panel-doubt-working"); m.small = true; await shot("strip-doubt-working"); m.small = false; m.upNext = []; m.current = ""; m.phase = .listening; await shot("panel-doubt"); m.tooQuiet = true; await shot("panel-too-quiet"); m.tooQuiet = false; m.doubt = nil; m.phase = .finished
    m.said = "what is the total"; m.lines = [Line(.answer("The total is €42.50."))]; await shot("panel-you-said")
    func at() -> String { let f = m.panel.frame, s = m.panel.screen?.visibleFrame ?? .zero; return "\(Int(f.width)) x \(Int(f.height)), \(Int(s.maxX - f.maxX)) from the right, \(Int(f.minY - s.minY)) from the bottom" }
    print("in full:", at())
    m.small = true; m.lines = [Line(.worked("Pressed \("Reply")"))]; await shot("strip-done"); print("strip:", at())
    m.phase = .working; m.current = Said("Pressing \("Reply")…").text; await shot("strip-working")
    m.heard = "and then open the one that Sam sent last week"; await shot("strip-hearing"); m.heard = ""
    m.yesHint = .unsure; m.phase = .asking(.init(action: "Press \("Send")", app: "Mail", frame: .zero)); await shot("panel-unsure-yes"); print("asking:", at()); m.yesHint = nil
    m.panel.appearance = NSAppearance(named: .darkAqua); m.phase = .listening; await shot("strip-listening-dark"); m.panel.appearance = nil; m.small = false
    m.phase = .listening; m.heard = ""; await shot("panel-listening"); print("in full again:", at()); m.talking = false; m.said = ""
    for (n, side, tip) in [("below", Pointer.Side.below, 60.0), ("above", .above, 200), ("right", .right, 24), ("left", .left, 24)] {
        render(NoteView(text: "2. Press Share\nIt opens the sharing menu, where Copy Link is.", side: side, tip: tip), "note-\(n)", .aqua)
    }
    let plan = SettingsModel(); let had = Preferences.provider
    let guide = SetupModel(); guide.step = .ai; guide.pick(.claudeCode)
    for x in [plan.plan, guide.plan] { x.look(); for _ in 0..<50 where x.installed && x.signedIn == nil { try? await Task.sleep(for: .milliseconds(100)) } }
    render(SetupView(m: m, s: guide), "setup-claude-plan", .aqua)
    render(ClaudePlanSteps(plan: guide.plan).padding(12).frame(width: 508), "claude-plan-steps", .aqua)      // as wide as Setup shows it
    let chat = SetupModel(); chat.step = .ai; chat.pick(.codex)
    for x in [plan.codexPlan, chat.codexPlan] { x.look(); for _ in 0..<50 where x.installed && x.signedIn == nil { try? await Task.sleep(for: .milliseconds(100)) } }
    render(SetupView(m: m, s: chat), "setup-codex-plan", .aqua)
    render(CodexPlanSteps(plan: chat.codexPlan).padding(12).frame(width: 508), "codex-plan-steps", .aqua)
    for (p, n) in [(Cloud.Provider.claudeCode, "claude-plan"), (.codex, "codex-plan"), (.hermes, "hermes"), (.vLLM, "vllm")] { plan.provider = p; try? await Task.sleep(for: .milliseconds(300)); render(SettingsView(m: m, s: plan, tab: 1), "settings-ai-\(n)", .aqua) }
    Preferences.provider = had
    render(HistoryView(m: m).frame(width: 760, height: 520), "history", .aqua)
    exit(0)
}

/// LORDMOUSE_SETUPTEST=dir: saves pictures of every Setup step, tries the bar without the permission, and runs Setup's waiting unseen.
/// Touches no app and saves no key. With LORDMOUSE_SETUPOPEN it really opens Calculator and presses 7 there, behind everything else.
/// With LORDMOUSE_SETUPURL, also checks a stand-in server at that address, then one that isn't there.
/// With LORDMOUSE_SETUPONLY=turns, only tries a second request while one runs. With =workflows, only the blanks in a workflow.
/// With =undo and LORDMOUSE_PID, only Undo, in that app: see `undoTest`. With =drawing, only drawing on the screen: see `drawingTest`. With =live, only live voice: see `liveTest`.
/// With =voice, only the Voice step of Setup: see `voiceTest`. With =popover, only when a held key lets go: see `popoverTest`. With =hands, only what goes by the real pointer and keys: see `handTest`. With =tasks, whole tasks with a pretend AI: see `taskTest`.
@MainActor func setupTest(_ m: Model, _ dir: String) async {
    Model.quiet = true; m.refresh()
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "turns" { await turnTest(m, dir); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "workflows" { await workflowTest(m, dir); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "undo" { await undoTest(m, dir); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "drawing" { await drawingTest(m, dir); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "talk" { exit(await talkTest(m, dir) ? 0 : 1) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "phone" { await phoneTest(m, dir); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "popover" { await popoverTest(); exit(0) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "hands" { exit(await handTest(m, dir) ? 0 : 1) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "tasks" { exit(await taskTest(m, dir) ? 0 : 1) }
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "live" { await liveTest(m, dir); exit(0) }
    if let icon = NSImage(contentsOfFile: "Resources/LordMouse.png") { NSApp.applicationIconImage = icon }     // a debug build has no icon of its own
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPONLY"] == "voice" {
        let s = SetupModel()
        await voiceTest(m, s, dir) { name in
            let v = NSHostingView(rootView: SetupView(m: m, s: s).background(Color(nsColor: .windowBackgroundColor))); v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.contentView = v
            v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/\(name).png")
        }
        exit(0)
    }
    try? await Task.sleep(for: .milliseconds(300))
    func render(_ s: SetupModel, _ name: String) {
        for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let v = NSHostingView(rootView: SetupView(m: m, s: s).background(Color(nsColor: .windowBackgroundColor))); v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.appearance = NSAppearance(named: look); w.contentView = v
            v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/\(name)-\(suffix).png")
        }
    }
    let was = Preferences.provider, address = Preferences.address(.custom), model = Preferences.model(.custom)
    let s = SetupModel()
    render(s, "setup-1-try")
    let opens = s.request      // the example, in the language of the windows
    s.request = String(localized: "press 7"); _ = await s.tryIt(); render(s, "setup-1-try-later")
    s.request = opens
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPOPEN"] != nil {      // really opens Calculator, behind everything else
        let t = Date(); let ok = await s.tryIt(); print("opened:", ok, s.tried?.words ?? "-", "ms:", Int(Date().timeIntervalSince(t) * 1000), "allowed:", m.canControl); render(s, "setup-1-try-worked")
    }
    // Every state of the Permissions step, for both kinds of macOS. The states are set here: nothing in System Settings changes.
    s.step = .permissions
    let c = m.check, allowed = m.canControl
    m.canControl = false
    for (picks, os) in [(false, "macos14"), (true, "macos27.3")] {
        c.choosesApps = picks; c.wait = nil; c.late = false; render(s, "setup-2-ask-\(os)")
        c.wait = PermissionWait(.permission); render(s, "setup-2-waiting-\(os)")
        c.late = true; render(s, "setup-2-not-found-\(os)")
    }
    c.wait = nil; c.late = false; m.canControl = true
    func settings(_ name: String) {
        for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let v = NSHostingView(rootView: Form { Section("Pressing buttons") { PressRow(m: m, c: c) } }.formStyle(.grouped).frame(width: SettingsView.width, height: 190).background(Color(nsColor: .windowBackgroundColor)))
            v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.appearance = NSAppearance(named: look); w.contentView = v
            v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/settings-press-\(name)-\(suffix).png")
        }
    }
    let results: [(String, PressTest.Result?)] = [("before", nil), ("worked", .worked), ("not-picked", .notPicked), ("broken", .broken), ("unchanged", .unchanged), ("no-button", .noButton),
                                                  ("wouldnt-open", .wouldntOpen), ("refused", .refused("LordMouse stays out of Calculator. Change this in Settings > Apps & Sites."))]
    for (n, r) in results { c.result = r; render(s, "setup-2-press-\(n)"); settings(n) }
    c.result = .notPicked; c.wait = PermissionWait(.calculator); render(s, "setup-2-press-not-picked-waiting"); c.wait = nil
    c.result = nil; c.pressing = true; render(s, "setup-2-press-working"); settings("working"); c.pressing = false
    m.canControl = false; settings("not-allowed"); m.canControl = allowed; c.choosesApps = Model.choosesApps
    if ProcessInfo.processInfo.environment["LORDMOUSE_SETUPOPEN"] != nil {      // really presses 7 in Calculator, behind everything else
        let t = Date(); await m.pressSeven(from: nil)
        print("press 7:", c.result.map { "\($0)" } ?? "-", "ms:", Int(Date().timeIntervalSince(t) * 1000)); render(s, "setup-2-press-real"); c.result = nil
    }
    await barTest(m, dir); await waitTest(m)
    s.step = .ai; s.pick(.onDevice); render(s, "setup-3-ai")
    s.pick(.openAI); render(s, "setup-3-ai-key")
    // The AI step on other Macs. One Mac has only one of these states, so the rest are pretended, and so is the saved key.
    func say(_ what: String) { print(what, "picked:", s.choice.provider.rawValue, "ready:", s.choice.ready, "after Permissions:", SetupStep.afterPermissions(onDevice: m.modelProblem == nil, using: Preferences.provider)) }
    Preferences.provider = .onDevice
    s.open(.ai); say("as this Mac is:")
    for (why, n) in [(Brain.NotReady.turnedOff, "off"), (.gettingReady, "downloading"), (.notSupported, "impossible")] {
        Brain.$pretend.withValue(why) { m.refresh(); s.open(.ai); s.here = []; say(n); render(s, "setup-3-ai-\(n)") }
    }
    s.pick(.openAI); render(s, "setup-3-ai-impossible-key")
    setenv("LORDMOUSE_KEY_CLAUDE", "not a real key", 1); Preferences.provider = .claude
    Brain.$pretend.withValue(.notSupported) { m.refresh(); s.open(.ai); s.here = [.claude]; say("impossible, with Claude:"); render(s, "setup-3-ai-impossible-cloud") }
    m.refresh(); s.open(.ai); s.here = [.claude]; say("with Claude:"); render(s, "setup-3-ai-cloud")
    let kept = Preferences.model(.claude)
    s.pick(.onDevice); s.use(); print("moved off Claude, using:", Preferences.provider.rawValue, "its key and model stay:", Keys.has(.claude) && Preferences.model(.claude) == kept)
    unsetenv("LORDMOUSE_KEY_CLAUDE")
    let v = SetupView(m: m, s: s)
    s.open(.permissions); s.step = v.afterPermissions; print("Permissions leads to:", s.step, "and Back to:", v.back.map { "\($0)" } ?? "-")
    s.step = .ai; s.step = .voice; print("after a look at AI, Back leads to:", v.back.map { "\($0)" } ?? "-")
    Preferences.provider = was
    await boxTest(m, s, dir)
    await arrowTest(dir)
    await barWithoutAI(m, dir)
    await voiceTest(m, s, dir) { render(s, $0) }
    await turnTest(m, dir)
    if let url = ProcessInfo.processInfo.environment["LORDMOUSE_SETUPURL"] {
        func say(_ what: String) { print(what, "ready:", s.choice.ready, "failed:", s.failed, "models:", s.models, "result:", s.result ?? "-", "using:", Preferences.provider.rawValue) }
        s.step = .ai; s.pick(.custom); s.choice.model = ""; s.setAddress(url); say("before")
        await s.check(); say("checked"); render(s, "setup-3-ai-checked")
        s.choice.model = s.models.first ?? ""; say("model")
        s.use(); say("used")
        s.setAddress("http://127.0.0.1:9/v1"); say("moved")
        await s.check(); say("gone"); render(s, "setup-3-ai-failed")
        // An answer for an AI the person has moved on from is dropped.
        s.setAddress(url); let late = Task { await s.check() }; await Task.yield(); s.pick(.onDevice); await late.value; say("late")
    }
    Preferences.setAddress(address, .custom); Preferences.setModel(model, .custom); Preferences.provider = was
    exit(0)
}

/// The bar after requests nobody could work out, really asked in Finder with no AI at all. Only the first two are for want of one.
@MainActor func barWithoutAI(_ m: Model, _ dir: String) async {
    let was = Preferences.provider
    Preferences.provider = .onDevice
    if let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first { m.target = finder.processIdentifier; m.appName = "Finder" }
    for (n, words) in [("wording", "put the blue one in my basket"), ("question", "what does this window say?"), ("other", "number 3")] {
        guard Preferences.provider == .onDevice else { break }      // never send these anywhere
        let t = Date()
        Brain.$pretend.withValue(.turnedOff) { m.text = words; m.submit() }
        for _ in 0..<200 where m.phase == .working { try? await Task.sleep(for: .milliseconds(100)) }
        print("no AI,", n, "button:", m.lines.contains(where: \.needsAI), "ms:", Int(Date().timeIntervalSince(t) * 1000), "paused:", m.paused, m.lines.map(\.text))
        for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-no-ai-\(n)-\(suffix).png") }
    }
    Brain.$pretend.withValue(.turnedOff) { m.chooseAI() }
    try? await Task.sleep(for: .milliseconds(300))
    if let w = NSApp.windows.first(where: { $0.isVisible && $0.title == String(localized: "Set up LordMouse") }) { picture(w.contentView, "\(dir)/bar-no-ai-opens.png"); w.orderOut(nil) }
    // With an AI picked that isn't ready, it's Settings instead. Ollama without a model is never contacted.
    let model = Preferences.model(.ollama)
    Preferences.provider = .ollama; Preferences.setModel("", .ollama)
    func settings() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.title == String(localized: "LordMouse Settings") } }
    if Preferences.cloud() == nil {
        Model.quiet = false      // as for a person: Settings opens by itself too
        Brain.$pretend.withValue(.turnedOff) { m.text = "put the blue one in my basket"; m.submit() }
        for _ in 0..<200 where m.phase == .working { try? await Task.sleep(for: .milliseconds(100)) }
        Model.quiet = true
        try? await Task.sleep(for: .milliseconds(300))
        let first = settings()
        print("AI not ready, button:", m.lines.contains(where: \.needsAI), m.lines.map(\.text), "Settings opened by itself:", first.count)
        picture(m.panel.contentView, "\(dir)/bar-ai-not-ready.png")
        m.chooseAI(); try? await Task.sleep(for: .milliseconds(300))
        print("after the button, Settings windows:", settings().count, "the same one:", settings().first === first.first, "bar closed:", !m.panel.isVisible)
        if let w = settings().first { picture(w.contentView, "\(dir)/bar-ai-not-ready-opens.png") }
        for w in settings() { w.close() }
        m.chooseAI(); try? await Task.sleep(for: .milliseconds(300))
        print("with Settings closed, the button opens:", settings().count)
        for w in settings() { w.close() }
    }
    Preferences.setModel(model, .ollama); Preferences.provider = was
}

/// The bar before the permission is given: what it opens, what has to wait, and that the person's own rules still count. Opens nothing.
@MainActor func barTest(_ m: Model, _ dir: String) async {
    Model.pretend = false; m.refresh()
    func bar(_ words: String, _ name: String, answer: Bool? = nil) async {
        m.askAgain(); m.text = words
        if name != "typing" { m.submit() }
        for _ in 0..<80 where name != "typing" && m.phase != .finished {
            try? await Task.sleep(for: .milliseconds(100))
            if case .asking(let q) = m.phase, let answer { print("  asks:", q.action); m.answer(answer) }
        }
        try? await Task.sleep(for: .milliseconds(500)); picture(m.panel.contentView, "\(dir)/bar-\(name).png")
        print("bar:", words, "->", m.lines.map(\.text), "button:", m.offer?.label ?? "-"); m.close()
    }
    let ask = Preferences.ask, practice = m.practice
    // Requests in the language of the windows.
    let opens = String(localized: "open Calculator"), press = String(localized: "press 7")
    await bar("", "typing"); await bar(press, "later"); await bar(String(localized: "what can I do here?"), "question"); await bar("\(opens), \(press)", "two-steps")
    await bar("open Passwords", "refused")
    m.practice = true; await bar(opens, "guide"); m.practice = false
    Preferences.ask = .everything; await bar(opens, "asks-first", answer: false)
    Preferences.ask = ask; m.practice = practice
    Model.pretend = nil; m.refresh()
}

/// Every state of the Voice step, then the bar when the keys are held without voice. The states are set here: macOS is asked nothing,
/// no speech files are fetched, nothing opens at login, and the microphone stays off.
@MainActor func voiceTest(_ m: Model, _ s: SetupModel, _ dir: String, _ render: (String) -> Void) async {
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<40 { if done() { return true }; try? await Task.sleep(for: .milliseconds(100)) }; return done() }
    let v = m.voiceSetup, state = v.state, allowed = m.canControl
    s.step = .voice; Shortcut.pretend = ""; m.canControl = true; v.asksAboutSpeech = false
    v.state = .off; render("setup-4-voice")
    // A Mac that never had LordMouse: what is on is said, and nobody chose the AI yet.
    let kept = UserDefaults.standard, did = Model.didSetup, before = Preferences.provider, named = v.byName
    kept.set(true, forKey: "start.given"); Model.didSetup = false; v.byName = true; render("setup-4-voice-new"); v.byName = named
    Preferences.provider = .claudeCode; NewMac.aiIsUnchecked = true
    check("the AI of a new Mac still has to be checked", !SetupChoice(saved: .claudeCode).works)
    check("until then nothing goes to it", Preferences.using == .onDevice && Preferences.cloud() == nil && Preferences.problem() == nil && m.currentAgent() == nil)
    let off = Model.putOffSetup, at = Model.setupOpenAt
    m.showSetup(.ai); m.setup?.close(); check("closing Setup before that step leaves nobody with it", Preferences.provider == .onDevice && !NewMac.aiIsUnchecked && m.setup?.isVisible == false)
    // Its last button leads back there when that step was passed over, and Settings doesn't show an AI that isn't used yet.
    Preferences.provider = .claudeCode; NewMac.aiIsUnchecked = true; m.showSetup(.voice); m.finishSetup()
    check("the last button shows that step first", m.guide.step == .ai && m.setup?.isVisible == true && !Model.didSetup && NewMac.aiIsUnchecked)
    let shown = SettingsModel(); check("Settings shows no AI until then", shown.provider == .onDevice && NewMac.aiIsUnchecked)
    shown.provider = .claudeCode; check("picking it there counts", !NewMac.aiIsUnchecked && Preferences.using == .claudeCode)
    m.finishSetup(); check("and then Setup ends, with that AI", Model.didSetup && Preferences.provider == .claudeCode && m.setup?.isVisible == false); Model.didSetup = false
    Model.putOffSetup = off; Model.setupOpenAt = at; s.step = .voice
    Preferences.provider = .claudeCode; NewMac.aiIsUnchecked = true
    Preferences.provider = .onDevice; check("choosing one settles that", !NewMac.aiIsUnchecked)
    // Settings: a limit of nothing is a limit, and a price with a comma is a price.
    let had = Spend.cap, money = SettingsModel()
    money.capOn = true
    for typed in [0, -5.0] { money.cap = typed; check("a monthly limit of \(typed) stops at once", Spend.cap == 0.01 && money.cap == 0.01 && money.capOn) }
    money.cap = 25; check("another one is kept as it is", Spend.cap == 25 && money.cap == 25)
    money.capOn = false; check("and off is no limit", Spend.cap == 0); Spend.cap = had
    check("a price may have a comma", SettingsModel.amount("2,5") == 2.5 && SettingsModel.amount(" 10 ") == 10 && SettingsModel.amount("") == nil && SettingsModel.amount("-1") == nil && SettingsModel.amount("ten") == nil)
    Preferences.provider = before; Model.didSetup = did; kept.removeObject(forKey: "start.given")
    v.asksAboutSpeech = true; render("setup-4-voice-macos14"); v.asksAboutSpeech = false
    v.doing = .asking; render("setup-4-voice-asking")
    v.doing = .files(nil); render("setup-4-voice-files-starting"); v.doing = .files(0.4); render("setup-4-voice-files"); v.doing = nil
    v.failed = true; render("setup-4-voice-failed"); v.failed = false
    for (n, x) in [("on", VoiceState.on), ("no-microphone", .noMicrophone), ("microphone-refused", .microphoneRefused), ("speech-refused", .speechRefused), ("dictation", .needsDictation), ("no-language", .noLanguage)] { v.state = x; render("setup-4-voice-\(n)") }
    v.state = .off; v.held = true; v.tapped = true; render("setup-4-voice-keys-down"); v.held = false; render("setup-4-voice-keys-found")
    Shortcut.pretend = Shortcut.words(.languages); render("setup-4-voice-keys-languages")
    Shortcut.pretend = Shortcut.words(.macOS); render("setup-4-voice-keys-macos"); Shortcut.pretend = ""
    m.canControl = false; render("setup-4-voice-not-allowed"); m.canControl = allowed
    v.tapped = false

    // A name to call it by: off, being tried, heard as something else, and heard. No microphone comes on.
    let d = UserDefaults.standard, on = Model.wakeOn, phrase = d.string(forKey: "wake.phrase"), learnt = Wake.learnt, starting = m.startWake, may = (m.canHear, m.hasSpeech)
    var starts = 0; m.startWake = { _ in starts += 1 }
    Model.wakeOn = false; Wake.name = ""; m.showVoiceStep(); v.state = .on; m.canHear = true; m.hasSpeech = true
    check("calling it by name is off at first", !v.byName && starts == 0 && !m.isTryingName)
    render("setup-4-voice-name-off")
    m.callByName(true); check("turned on, it listens for the try", v.byName && Model.wakeOn && starts == 1 && m.isTryingName)
    m.nameIt("Saoirse"); check("the name is kept", Wake.phrase == "Hey Saoirse" && v.calling == .waiting); render("setup-4-voice-name")
    m.heardAnotherName("The weather is nice today, isn’t it, but it may rain later on"); render("setup-4-voice-name-something-else")
    m.heardAnotherName("Hey, Seersha."); render("setup-4-voice-name-heard-as")
    m.thatWasTheName(); check("a yes makes what was heard count", v.calling == .heard && Wake.starts("Hey Seersha, open Notes", with: Wake.phrase) && !m.isTryingName)
    let patience = VoiceSetup.patience; VoiceSetup.patience = .milliseconds(200)
    m.nameIt("Saoirse"); check("nothing heard for a while: it says so", await soon { v.calling == .silent } && m.isTryingName); render("setup-4-voice-name-silent")
    m.heardAnotherName("…"); check("a noise changes nothing", v.calling == .silent)
    m.nameIt("Luna"); m.woke("open Notes"); try? await Task.sleep(for: .milliseconds(400))
    check("once heard, it stays heard", v.calling == .heard); VoiceSetup.patience = patience
    check("heard in Setup, it only says so and starts nothing", v.calling == .heard && m.job == nil && m.phase == .typing && Wake.learnt.isEmpty)
    render("setup-4-voice-name-worked")
    m.nameIt("Oma"); m.guide.step = .ai; check("at another step it's no try", !m.isTryingName); m.guide.step = .voice
    m.callByName(false); check("turned off, it stays off", !v.byName && !Model.wakeOn && !m.isTryingName && !v.noStart)
    await nameBoxTest(m, s, dir); await languageTest(m, s, dir)
    struct NoMicrophone: Error {}
    m.canHear = true; m.hasSpeech = true; m.startWake = { _ in throw NoMicrophone() }; m.callByName(true)
    check("the microphone doesn't start: off again, and it says why", !v.byName && !Model.wakeOn && v.noStart); render("setup-4-voice-name-no-start")
    m.setup?.orderOut(nil); Model.setupOpenAt = nil
    d.set(phrase, forKey: "wake.phrase"); Wake.learnt = learnt; (m.canHear, m.hasSpeech) = may; m.startWake = starting; Model.wakeOn = on; v.byName = on
    v.state = state

    // The keys, with a microphone that macOS doesn't allow.
    Voice.pretend = .refused; m.showVoiceStep()
    m.shortcut(down: true)
    check("Setup shows the keys going down", v.held && v.tapped)
    check("held without voice: the bar says so while they hold", await soon { m.voiceOff && m.phase == .typing && m.panel.isVisible })
    m.shortcut(down: false); try? await Task.sleep(for: .milliseconds(400))
    check("let go: it stays, ready to type", m.voiceOff && m.phase == .typing && m.panel.isVisible && !v.held)
    m.appName = "Notes"      // not whatever the person has open
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-voice-off-\(suffix).png") }
    m.guide.step = .ai; m.setUpVoice()
    check("its button closes the bar and opens the Voice step", !m.panel.isVisible && !m.voiceOff && m.guide.step == .voice && m.setup?.isVisible == true)
    check("after a no, it's straight to System Settings", await soon { v.sent == .microphoneRefused })
    Voice.pretend = .notAsked; m.shortcut(down: true); _ = await soon { m.voiceOff }; m.shortcut(down: false); try? await Task.sleep(for: .milliseconds(400))
    check("never asked: holding the keys asks nothing and gets nothing", m.voiceOff && v.doing == nil)
    m.setUpVoice(); try? await Task.sleep(for: .milliseconds(400))
    check("and the button only opens Setup, which explains first", v.sent == nil && v.doing == nil && v.state == .off && m.setup?.isVisible == true)
    m.shortcut(down: true); try? await Task.sleep(for: .milliseconds(60)); m.shortcut(down: false)
    check("a tap just opens the bar", await soon { m.panel.isVisible } && !m.voiceOff && m.phase == .typing)
    m.close(); m.setup?.orderOut(nil); Model.setupOpenAt = nil

    // Held while a task runs: a pretend one, that does nothing.
    func hold() async { m.shortcut(down: true); _ = await soon { m.steering } }
    let job = Task { try? await Task.sleep(for: .seconds(60)); return [Outcome]() }
    Voice.pretend = .refused; m.refresh(); m.begin(); m.target = 0; m.appName = "Notes"; m.phase = .working; m.current = Said("Pressing \("Save")…").text; m.job = job
    await hold()
    check("held mid-task without voice: it waits, with a box to type in", m.steering && m.paused && m.phase == .working && !job.isCancelled)
    m.shortcut(down: false); try? await Task.sleep(for: .milliseconds(400))
    check("let go: the box stays and nothing is stopped", m.steering && m.paused && !job.isCancelled)
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-type-the-change-\(suffix).png") }
    m.steer = "also save it"; m.sendSteer()
    check("the typed change is taken, and the task goes on", m.queued == ["also save it"] && !m.steering && !m.paused && !job.isCancelled)
    await hold(); m.escapePressed(); m.shortcut(down: false); try? await Task.sleep(for: .milliseconds(400))
    check("Esc while holding: the box goes, the task goes on", !m.steering && !m.paused && !job.isCancelled)
    m.shortcut(down: true); try? await Task.sleep(for: .milliseconds(60)); m.shortcut(down: false)
    check("a tap still stops the task", await soon { job.isCancelled })
    m.job = nil; m.queued = []; m.close()

    // Choosing keys: the old ones stop it, and nothing is saved.
    let r = KeyRecorder(), keys = Shortcut.current
    r.start(); m.shortcut(down: true); m.shortcut(down: false)
    check("the old keys while choosing: they stay, and no bar opens", !r.recording && KeyRecorder.waiting == nil && Shortcut.current == keys && !m.panel.isVisible)
    Voice.pretend = nil; Shortcut.pretend = nil; m.refresh()
}

/// A second request while one runs, from every way in. The first is a pretend one that asks before it "sends". Presses nothing.
@MainActor func turnTest(_ m: Model, _ dir: String) async {
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<60 { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    let agents = Preferences.agents, provider = Preferences.provider
    Preferences.agents = true; Preferences.provider = .onDevice; Model.pretend = true; Model.pretendLocked = false; m.refresh(); m.close()
    Media.pretendPlays = false      // "Was that for me?" isn't asked over music, and the person may have some on
    let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first?.processIdentifier ?? 0
    let send = Engine.Question(action: "Press \("Send")", app: "Mail", frame: .zero), flow = Workflow(name: "Review test", steps: ["how do I make a new folder"])
    let phone = try! JSONDecoder().decode(Relay.Phone.self, from: Data(#"{"id":"test","name":"Test phone","pub":"AAAA","added":0}"#.utf8))
    var asks = false, sent: Bool?
    func first() {
        asks = false; sent = nil; m.askAgain(); m.target = finder; m.appName = "Mail"; m.phase = .working; m.current = Said("Pressing \("Reply")…").text
        m.start(Run()) { while !asks, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }; sent = await m.ask(send); return [.worked("Done")] }
    }
    let ways: [(String, () async -> Void)] = [
        ("Ask… in the menu, or the Dock", { m.askAgain() }), ("Run Again", { m.again("how do I make a new folder") }), ("a workflow", { m.run(flow) }),
        ("a scheduled workflow", { m.run(flow, countdown: 3) }), ("Return in the bar", { m.text = "how do I make a new folder"; m.submit() }),
        ("an offered next step", { m.offer = ("Open it", "open Notes"); m.acceptOffer(); m.offer = nil }), ("an area", { m.askAboutArea() }),
        ("a link", { await m.open(URL(string: "lordmouse://do?request=open%20Notes")!) }), ("Siri", { _ = await m.fromSiri("open Notes") }),
        ("an agent", { _ = await m.serve(["tool": "do", "request": "open Notes", "guide": true, "client": "Test agent"], 900) }),
        ("a phone", { await m.fromPhone(phone, ["t": "do", "request": "open Notes"]) }),
    ]
    for (name, go) in ways {
        first(); let job = m.job, id = m.run?.id
        await go()
        check("\(name): refused, and the first goes on", m.job == job && m.run?.id == id && m.phase == .working && job?.isCancelled == false && m.appName == "Mail" && !m.talking)
        asks = true
        check("\(name): its question waits for the person", await soon { if case .asking = m.phase { return true }; return false } && sent == nil)
        await go(); try? await Task.sleep(for: .milliseconds(60))
        check("\(name): refused while a question waits", sent == nil && m.job == job && m.run?.id == id)
        m.answer(false); check("\(name): and the answer reaches it", await soon { m.job == nil } && sent == false); m.close()
    }
    // A conversation can join the person's own task, and a plain question of it. Only looked at: it would turn on the microphone.
    first(); check("a conversation can join the task", m.canJoin)
    asks = true; _ = await soon { if case .asking = m.phase { return true }; return false }
    check("and its question", m.canJoin)
    // Esc says no to a question, and the task goes on with that.
    let asked = m.job; m.escapePressed()
    check("Esc at a question only says no", await soon { m.job == nil } && sent == false && asked?.isCancelled == false); m.close()
    check("with nothing under way there is nothing to join", !m.canJoin)
    // "Was that for me?" while a task runs: the task goes on, whatever the answer is.
    let other = "open Calculator"
    // One that really runs, in whatever app is in front. It only shows: a made-up name to open got a button pressed that sounded like it.
    let harmless = "how do I make a new tag"
    func talks() { first(); m.pretendTalking() }
    func goesOn() -> Bool { m.job?.isCancelled == false && !m.stopping && !m.paused }
    for t in ["No.", "Never mind.", "No, that was for Mira."] { talks(); m.wonders(other); m.hears(t); check("“\(t)” to the question: the task goes on", goesOn() && m.doubt == nil && m.upNext.isEmpty); m.halt(); _ = await soon { m.job == nil } }
    talks(); m.wonders(other); m.hears("Stop"); check("“stop” still ends it", m.stopping); _ = await soon { m.job == nil }
    talks(); m.wonders(other); m.hears("Never mind. Stop!"); check("also with a “never mind” in front", m.stopping); _ = await soon { m.job == nil }
    talks(); m.wonders(other); m.hears("No."); m.hears("No, no."); check("a second no just after is still about that", goesOn()); m.halt(); _ = await soon { m.job == nil }
    talks(); m.wonders(other); m.leaveItAlone(); check("the button leaves it alone", goesOn() && m.doubt == nil); m.halt(); _ = await soon { m.job == nil }
    talks(); m.wonders(other, ago: 0.1); m.leaveItAlone(); check("but not in the moment it comes up", m.doubt != nil); m.halt(); _ = await soon { m.job == nil }
    talks(); m.wonders("Wait, not that one"); check("a wait holds it for a moment", m.paused); m.hears("No."); check("and a no lets it go on", goesOn()); m.halt(); _ = await soon { m.job == nil }
    talks(); m.wonders(other); m.hears("Yes."); check("a yes to another request: it comes after this one", goesOn() && m.upNext == [other] && m.doubt == nil)
    m.hears("Never mind."); check("“never mind” takes that back, and the task goes on", goesOn() && m.upNext.isEmpty)
    m.wonders(other); m.hears("Yes."); m.halt(); check("a stop takes it away as well", m.upNext.isEmpty); _ = await soon { m.job == nil }
    talks(); m.wonders(other); m.hears("Yes."); let one = m.run?.id; m.upNext = [harmless]; asks = true
    _ = await soon { if case .asking = m.phase { return true }; return false }; m.answer(true)
    check("then it is done", await soon { m.run != nil && m.run?.id != one && m.upNext.isEmpty })
    _ = await m.job?.value; check("and both results are there", await soon { m.job == nil && m.lines.count > 1 }); m.pretendTalking(false); m.close()
    // What an agent asked for isn't read out, and what the person asked for is.
    let reads = Preferences.speaks; Preferences.speaks = true; defer { Preferences.speaks = reads }
    m.mouth.told = []; first(); m.job?.cancel(); _ = await soon { m.job == nil }; m.close()
    m.start(Run(agent: 900)) { [.worked(Said(verbatim: "Done for an agent"))] }; _ = await m.job?.value; check("nothing is read out for an agent", m.mouth.told.allSatisfy { !$0.contains("Done for an agent") }); m.close()
    m.start(Run()) { [.worked(Said(verbatim: "Done for me"))] }; _ = await m.job?.value; check("the person's own is", await soon { m.mouth.told.contains { $0.contains("Done for me") } }); m.close()
    // In a conversation an agent has to wait, so what is said there is never said into its task.
    m.pretendTalking(); m.phase = .listening
    let turnedAway = await m.serve(["tool": "do", "request": "open Notes", "guide": true, "client": "Test agent"], 900)
    check("an agent can't begin while a conversation is open", turnedAway["ok"] as? Bool == false && m.job == nil && m.talking && m.phase == .listening && m.asker == nil); m.pretendTalking(false); m.close()
    // What the person says or types while an agent's task runs is theirs: it comes next as their own request, and the agent never learns of it.
    let mine = harmless
    func forAgent(_ end: Outcome) { asks = false; m.askAgain(); m.target = finder; m.pretendAsked("press Reply", by: "Test agent"); m.start(Run(agent: 900, agentID: "test-agent")) { while !asks, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }; return [end] } }
    func kept(_ s: String) -> [History.Entry] { History.shared.entries.filter { $0.request == s } }
    let already = kept(mine).count
    let tested = ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] != nil
    for (n, (aloud, works)) in [(true, true), (false, true), (true, false), (false, false)].enumerated() {
        let how = "\(aloud ? "said" : "typed") during an agent's task that \(works ? "works" : "fails")"
        forAgent(works ? .worked("Done") : .failed(Said(verbatim: "The window closed."))); let its = m.run?.id; m.change(mine, sure: aloud ? 0.9 : nil)
        check("\(how): it waits", m.queued == [mine] && m.run?.id == its); asks = true
        check("then it is done, as the person's", await soon { m.run != nil && m.run?.id != its } && m.run?.fromPerson == true && m.asker == nil && m.via == (aloud ? "spoken" : "typed"))
        _ = await m.job?.value; m.close()
        if tested {
            check("and History has it as theirs", kept(mine).count == already + n + 1 && kept(mine).allSatisfy { $0.agentID == nil })
            check("and the agent isn't told of it", kept("press Reply").first.map { $0.agentID == "test-agent" && $0.results.count == 1 && !$0.results.contains { $0.text.contains(mine) } } == true)
        }
    }
    // Whatever the agent does to its own task, what the person said meanwhile is still done.
    forAgent(.worked("Done")); let itsRun = m.run?.id; m.change(mine, sure: nil)
    _ = await m.serve(["tool": "stop", "client": "Test agent"], 900); check("an agent stops its own task: what the person asked for still waits", m.queued == [mine] && m.stopping)
    _ = await m.serve(["tool": "stop", "client": "Test agent"], 900); check("a second stop from it changes nothing", m.queued == [mine] && m.panel.isVisible)
    check("then it is done, as the person's", await soon { m.run != nil && m.run?.id != itsRun } && m.run?.fromPerson == true && m.asker == nil); _ = await m.job?.value; m.close()
    // Said before, during and after the AI's part of such a task: all of it, in that order.
    var all: [String] = []; Model.pretendWork = { all.append($0); return [.worked("Done")] }
    for works in [true, false] {
        all = []; forAgent(works ? .worked("Done") : .failed(Said(verbatim: "The window closed.")))
        m.change("open Notes", sure: nil); m.tooLate("make it bigger"); m.tooLate("and red"); m.change("open Mail", sure: nil); asks = true
        check("nothing they said is lost, in their order, after a task that \(works ? "works" : "fails")", await soon { all == ["open Notes and then make it bigger and then and red and then open Mail"] }); _ = await m.job?.value; m.close()
    }
    // One thing between what two of its AI steps heard too late, and the agent stopping it after that.
    all = []; forAgent(.worked("Done")); m.tooLate("make it bigger"); m.change("open Mail", sure: nil); m.tooLate("and make it red"); m.change("open Notes", sure: nil)
    m.upNext = [harmless]
    _ = await m.serve(["tool": "stop", "client": "Test agent"], 900)
    check("an agent stops a task in which an AI heard them too late: still all of it, in their order", await soon { all.first == "make it bigger and then open Mail and then and make it red and then open Notes" })
    check("and what they said yes to comes after that", await soon { all.count == 2 && all.last == harmless && m.upNext.isEmpty }); _ = await m.job?.value; m.close()
    // What the AI at work was told and hadn't read yet.
    do {
        let a = Agent(Cloud(.init(provider: .ollama, model: "pretend"))); all = []; forAgent(.worked("Done")); m.pretendRunning(a); m.change("use the blue one", sure: nil)
        check("(the AI was told)", m.queued.isEmpty)
        _ = await m.serve(["tool": "stop", "client": "Test agent"], 900); m.pretendRunning(nil)
        check("an agent stops a task before its AI read what they said: it isn't lost", await soon { all == ["use the blue one"] }); _ = await m.job?.value; m.close()
    }
    Model.pretendWork = nil
    // A result that came while it asked "Was that for me?" stays on the panel after a yes, also when that cuts the reading short.
    Model.pretendWork = { _ in [.worked(Said(verbatim: "Opened"))] }
    talks(); m.wonders(other); asks = true; _ = await soon { if case .asking = m.phase { return true }; return false }
    m.answer(true); _ = await soon { m.job == nil }; try? await Task.sleep(for: .milliseconds(2600)); m.hears("Yes."); _ = await soon { m.job == nil && m.lines.count > 1 }
    check("a yes after the result was there: it stays on the panel", sent == true && m.lines.contains { $0.text.contains("Done") } && m.lines.contains { $0.text.contains("Opened") }); m.pretendTalking(false); m.close()
    Model.pretendWork = nil
    // Guide Mode in the menu is for the next request.
    let guided = m.practice; m.practice = false; first(); m.practice = true; check("Guide Mode turned on during a task: the panel doesn't say that it presses nothing", !m.showing)
    m.job?.cancel(); _ = await soon { m.job == nil }; check("and after it, it does", m.showing); m.practice = guided; m.close()
    // Two requests can be out at once.
    Cloud.activity?(.openAI); Cloud.activity?(.claude); Cloud.activity?(nil); try? await Task.sleep(for: .milliseconds(100)); check("the sign stays until the last one is back", m.sendingTo != nil)
    Cloud.activity?(nil); check("and then it goes", await soon { m.sendingTo == nil })
    // A key that was saved somewhere else.
    do { let s = SettingsModel(), there = Keys.has(s.provider); s.hasKey = !there; NotificationCenter.default.post(name: .keysChanged, object: nil); check("Settings notices a key that was saved elsewhere", s.hasKey == there) }
    // "Was that for me?" is asked out loud as well, once, and only then.
    let aloud = String(localized: "Was that for me?")
    func saidIt() -> Int { m.mouth.told.filter { $0 == aloud }.count }
    m.mouth.told = []; talks(); m.wonders(other); check("the question is asked out loud, and the task goes on", await soon { saidIt() == 1 } && goesOn())
    try? await Task.sleep(for: .milliseconds(600)); check("once", saidIt() == 1)
    m.hears("Yes."); check("and a yes counts", goesOn() && m.upNext == [other]); m.halt(); _ = await soon { m.job == nil }
    Preferences.speaks = false; m.mouth.told = []; talks(); m.wonders(other); try? await Task.sleep(for: .milliseconds(600)); check("not with responses off: then it only shows", saidIt() == 0 && m.doubt != nil)
    m.halt(); _ = await soon { m.job == nil }; Preferences.speaks = true; m.pretendTalking(false); m.close()
    // What the person sees, with the button that ends it.
    first(); m.askAgain()
    check("the panel says why", m.stillBusy && m.panel.isVisible)
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-busy-\(suffix).png") }
    asks = true; _ = await soon { if case .asking = m.phase { return true }; return false }
    m.again("open Notes"); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-busy-asking.png"); m.panel.appearance = nil
    m.answer(false); _ = await soon { m.job == nil }
    first(); let stopped = m.job; m.again("open Notes"); m.stop()
    check("Stop reaches the task that runs", stopped?.isCancelled == true); _ = await soon { m.job == nil }
    check("and the note goes with it", !m.stillBusy); m.close()
    // Only a request that only shows is waved through, and only its own questions.
    var shows = Run(); shows.guide = true
    let waved = await Run.$current.withValue(shows) { await m.ask(send) }
    check("a guide's own question is waved through", waved && m.job == nil)
    // An agent waits for the person's OK. What the person does in that moment doesn't get mixed up with it.
    // Noted as it begins: with nothing to read in Finder it is over before a look every 50 ms sees it.
    var begun: [Run] = [], joined = false
    let noting = m.$run.sink { r in MainActor.assumeIsolated { if let r, r.agent == 901 { begun.append(r) } } }
    let agent = Task { await m.serve(["tool": "do", "request": "how do I make a new folder", "app": "Finder", "guide": true, "client": "Test agent"], 901) }
    check("a new agent asks first", await soon { if case .asking = m.phase { return true }; return false })
    m.again("open Notes"); check("nothing starts under that question", m.job == nil && m.stillBusy)
    m.answer(true); m.again("open Notes")
    check("nor in the moment after the yes", m.job == nil)
    _ = await soon { joined = joined || m.canJoin; return !begun.isEmpty }; check("then the agent's request runs, as the agent's", begun.last?.fromPerson == false && begun.last?.shows == true && !joined && !m.canJoin); noting.cancel()
    m.stop(); _ = await agent.value; check("and leaves nothing behind", m.job == nil && m.run == nil); m.close()
    // Each request counts once, whoever asks. Nothing is kept or sent: this only listens.
    var counted: [Usage.Event] = []
    Usage.heard = { counted.append($0) }
    func times(_ e: Usage.Event) -> Int { counted.filter { $0 == e }.count }
    let paired = (Relay.on, Relay.phones); (Relay.on, Relay.phones) = (true, [phone])
    await m.fromPhone(phone, ["t": "do", "request": "how do I make a new folder"]); _ = await m.job?.value; (Relay.on, Relay.phones) = paired
    check("a phone's request counts once", times(.request) == 1 && times(.phone) == 1 && times(.claudeCode) == 0); m.close(); counted = []
    _ = await m.serve(["tool": "do", "request": "how do I make a new folder", "app": "Finder", "guide": true, "client": "Test agent"], 901)
    check("so does an agent's", times(.request) == 1 && times(.claudeCode) == 1 && times(.phone) == 0); m.close(); counted = []
    m.askAgain(); m.target = finder; m.text = "how do I make a new folder"; _ = await m.submit()?.value
    check("and the person's own", times(.request) == 1 && times(.phone) == 0 && times(.claudeCode) == 0); m.close(); Usage.heard = nil
    // Its history is what it asked itself, and never the person's, whatever it calls itself.
    if ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] != nil {
        History.shared.add(.init(app: "Mail", request: "words of my own", via: "typed", ai: "This Mac", outcomes: [.worked("Done")], steps: []))
        func history(_ name: String, _ client: Int) async -> String { await m.serve(["tool": "history", "client": name], client)["text"] as? String ?? "" }
        check("an agent sees what it asked", await history("Test agent", 901).contains("how do I make a new folder"))
        let renamed = await history("typed", 901)
        check("another name halfway changes nothing", renamed.contains("how do I make a new folder") && !renamed.contains("words of my own"))
        let nosy = Task { await history("Typed", 902) }
        _ = await soon { if case .asking = m.phase { return true }; return false }
        if case .asking(let q) = m.phase { check("“typed” is no name for an agent", !q.said.english.lowercased().contains("typed")) } else { check("“typed” asks first", false) }
        m.answer(true); check("and it gets nothing of the person's", await nosy.value.hasPrefix("Nothing since you connected.")); m.close()
        // A name is no proof, and a key is.
        func asking() async -> Engine.Question? { _ = await soon { if case .asking = m.phase { return true }; return false }; if case .asking(let q) = m.phase { return q }; return nil }
        let posing = Task { await history("Test agent", 903) }
        check("an agent without a key: LordMouse says it can't check the name", await asking()?.note?.hasSuffix(String(localized: "It calls itself \("Test agent"). LordMouse can’t check that.")) == true)
        m.answer(true); check("and it gets nothing of another with that name", await posing.value.hasPrefix("Nothing since you connected.")); m.close()
        History.shared.add(.init(app: "Mail", request: "words of Cursor", via: "Cursor", agentID: "cursor", ai: "This Mac", outcomes: [.worked("Done")], steps: []))
        func keyed(_ key: String) async -> String { await m.serve(["tool": "history", "client": "Codex", "key": key], 904)["text"] as? String ?? "" }
        let gone = await AgentKeys.pretend(.cursor) { key in
            let cursor = Task { await keyed(key) }
            check("with Cursor's key it's Cursor, whatever it calls itself", await asking()?.said.english == "Let Cursor use LordMouse until it disconnects")
            m.answer(true); let seen = await cursor.value
            check("and it sees what Cursor asked before, and nothing else", seen.contains("words of Cursor") && !seen.contains("how do I make a new folder") && !seen.contains("words of my own")); m.close()
            return key
        }
        let removed = Task { await keyed(gone) }
        check("a key taken away while it's connected: it asks again", await asking()?.said.english == "Let Codex use LordMouse until it disconnects")
        m.answer(false); check("and a no keeps it out", await removed.value == "The person said no."); m.close()
        History.shared.add(.init(app: "Mail", request: "words of an agent", via: "Test agent", agentID: "test", ai: "This Mac", outcomes: [.worked("Done")], steps: []))
        History.shared.add(.init(app: "Mail", request: "words of a link", via: "link", ai: "This Mac", outcomes: [.worked("Done")], steps: []))
        let chips = m.phoneState()["chips"] as? [String] ?? []
        check("the phone suggests the person's requests, not an agent's or a link's", chips.contains("words of my own") && !chips.contains("words of an agent") && !chips.contains("words of a link"))
    }
    // "Hey LordMouse" goes on once LordMouse knows it may listen, but only for someone who turned it on.
    let wakeWas = Model.wakeOn, starting = m.startWake, heard = (m.canHear, m.hasSpeech)
    var starts = 0; m.startWake = { _ in starts += 1 }
    Model.wakeOn = false; m.canHear = false; m.hasSpeech = false; m.canHear = true; m.hasSpeech = true
    check("the wake phrase stays off by itself", starts == 0)
    m.canHear = false; m.hasSpeech = false; Model.wakeOn = true; m.canHear = true
    check("turned on, it waits until it may listen", starts == 0)
    m.hasSpeech = true; check("and then goes on", starts == 1)
    Model.wakeOn = false; (m.canHear, m.hasSpeech) = heard; m.startWake = starting; Model.wakeOn = wakeWas
    Preferences.agents = agents; Preferences.provider = provider; Model.pretend = nil; m.refresh()
}

/// Setup's own window while it waits for macOS, unseen: floating, standing aside, noticing the yes, and giving the screen back.
/// System Settings and Calculator are only looked at if they are open already.
@MainActor func waitTest(_ m: Model) async {
    let did = Model.didSetup, off = Model.putOffSetup, at = Model.setupOpenAt
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<40 { if done() { return true }; try? await Task.sleep(for: .milliseconds(100)) }; return done() }
    Model.pretend = false; m.target = 0; m.appName = "this app"
    m.showSetup(.permissions)
    guard let w = m.setup else { check("Setup opens", false); return }
    m.goToSystemSettings()
    check("waits, at the normal level until System Settings is there", m.check.wait != nil && w.level == .normal)
    if let pid = Model.running(SetupPlace.systemSettings)?.processIdentifier, let f = Model.windowFrame(pid) {
        w.setFrameOrigin(f.origin)
        check("floats once System Settings is there", await soon { w.level == .floating })
        print("     System Settings:", f, "Setup:", w.frame, "covers:", w.frame.intersection(f).isNull ? 0 : w.frame.intersection(f).width, "points")
    } else { print("     System Settings isn't open: floating not tried") }
    Model.pretend = true
    check("notices the yes, stops waiting and floating", await soon { m.canControl && m.check.wait == nil && w.level == .normal })
    m.check.result = .broken; m.goToSystemSettings(.again); try? await Task.sleep(for: .milliseconds(1500))
    check("a yes that doesn't work isn't enough", m.check.wait != nil)
    Model.pretend = false; let gone = await soon { !m.canControl }; Model.pretend = true
    check("off the list and on again is", await soon { m.check.wait == nil && m.canControl } && gone && m.check.result == nil)
    m.goToSystemSettings(); m.guide.step = .ai
    check("leaving the step ends the wait", await soon { m.check.wait == nil && w.level == .normal })
    if let pid = Model.running(PressTest.calculator)?.processIdentifier, let f = Model.windowFrame(pid) {
        w.setFrameOrigin(f.origin); Model.stand(w, beside: f)
        check("makes room for Calculator", !w.frame.intersects(f))
    }
    let front = NSWorkspace.shared.frontmostApplication?.localizedName
    m.begin(); print("     the bar over Setup is about:", m.appName); m.close()
    m.closeSetup(later: true)
    check("closed: the next request is about \(m.appName), in front: \(front ?? "-")", m.appName != "this app" && m.target != 0)
    // Closing it and quitting with it open are different things.
    func atStart() -> SetupStep? { SetupStep.atStart(open: Model.setupOpenAt, done: Model.didSetup, putOff: Model.putOffSetup, canControl: m.canControl) }
    Model.didSetup = false; Model.putOffSetup = false
    m.showSetup(.permissions); m.guide.step = .voice
    m.quitting = true; m.setup?.close(); m.quitting = false
    check("quit at the Voice step: it opens there at the next start", atStart() == .voice && !Model.putOffSetup)
    m.showSetup(.voice); m.setup?.close()
    check("closed by the person: it stays in the menu, as Finish Setup", atStart() == nil && Model.putOffSetup && m.setupIsUnfinished)
    Model.pretend = nil; m.refresh(); Model.didSetup = did; Model.putOffSetup = off; Model.setupOpenAt = at
}

/// LORDMOUSE_MCPTEST=dir: serves Claude Code requests for 90 seconds, says yes to each session, saves pictures of the panel.
@MainActor func agentTest(_ m: Model, _ dir: String) async {
    Model.quiet = true
    var n = 0, was = m.phase
    for _ in 0..<900 {
        try? await Task.sleep(for: .milliseconds(100))
        if case .asking = m.phase { n += 1; try? await Task.sleep(for: .milliseconds(400)); picture(m.panel.contentView, "\(dir)/agent-\(n)-asking.png"); m.answer(true) }
        if m.phase == .finished, was != .finished { n += 1; try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/agent-\(n)-done.png") }
        was = m.phase
    }
    exit(0)
}

@MainActor func selfTest(_ m: Model, _ dir: String, _ pid: pid_t) async {
    Model.quiet = true
    func shot(_ n: String) { picture(m.panel.contentView, "\(dir)/\(n).png") }
    func go(_ s: String, _ n: String, answer: Bool? = nil) async {
        m.askAgain(); m.target = pid; m.appName = "Calculator"; m.engine.prepare(pid: pid); m.text = s
        try? await Task.sleep(for: .milliseconds(700)); shot(n + "-1-typed")
        m.submit(); var asked = false
        for i in 0..<100 {
            try? await Task.sleep(for: .milliseconds(100))
            if i == 3, m.phase == .working { shot(n + "-2-working") }
            if case .asking = m.phase, !asked { asked = true; try? await Task.sleep(for: .milliseconds(300)); shot(n + "-2-asking"); m.answer(answer ?? false) }
            if m.phase == .finished { break }
        }
        try? await Task.sleep(for: .milliseconds(300)); shot(n + "-3-done")
        print(n, "asked:", asked, m.lines.map { "\($0.spoken): \($0.text)" })
        m.close()
    }
    if let b = (NSApp.delegate as? AppDelegate)?.item.button, let r = b.bitmapImageRepForCachingDisplay(in: b.bounds) {
        b.cacheDisplay(in: b.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/menubar.png"))
    }
    for (n, look, view) in [("setup-light", NSAppearance.Name.aqua, AnyView(SetupView(m: m, s: SetupModel()))), ("setup-dark", .darkAqua, AnyView(SetupView(m: m, s: SetupModel()))),
                            ("settings-light", .aqua, AnyView(SettingsView(m: m, s: SettingsModel()))), ("settings-dark", .darkAqua, AnyView(SettingsView(m: m, s: SettingsModel()))),
                            ("settings-claude", .aqua, AnyView(SettingsView(m: m, s: { let s = SettingsModel(); s.provider = .claude; s.agents = false; return s }())))] {
        let v = NSHostingView(rootView: view); v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.appearance = NSAppearance(named: look); w.contentView = v
        if let r = v.bitmapImageRepForCachingDisplay(in: v.bounds) { v.cacheDisplay(in: v.bounds, to: r); try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/\(n).png")) }
    }
    await go("clear everything then press six then times then press seven then equals", "chain")
    await go("quit calculator", "risky", answer: false)
    await go("order a pizza", "impossible")
    m.practice = true; await go("press nine", "practice"); m.practice = false
    m.panel.appearance = NSAppearance(named: .aqua); await go("quit calculator", "light-risky", answer: false); await go("press eight", "light-done"); m.panel.appearance = nil
    m.askAgain(); m.phase = .listening; m.text = "put the blue one in my bas"; m.level = 0.5
    try? await Task.sleep(for: .milliseconds(400)); shot("listening"); m.close()
    exit(0)
}
#endif

MainActor.assumeIsolated {
    // First of all: the model already reads settings while it is made.
    if !Unseen.checks || Unseen.starts {
        NewMac.beginIfNew()
        // Setup is over, and nobody chose this AI in it.
        if NewMac.aiIsUnchecked, Model.didSetup || Model.putOffSetup { Preferences.provider = .onDevice }
    }
    let app = NSApplication.shared, delegate = AppDelegate()
    app.delegate = delegate
    // macOS can never bring a test to the front, whatever closes or switches on the person's screen meanwhile.
    app.setActivationPolicy(Unseen.on ? .prohibited : .accessory)
    withExtendedLifetime(delegate) { app.run() }
}
