import AppKit
import Carbon.HIToolbox
import LordMouseCore
import SwiftUI

/// Live voice in the app: starting and ending it, handing its steps to LordMouse, Stop, the sign on the screen, and history.
/// Its rules, its connection and its sound are in `Live`. While it is on, nothing else starts: see `Model.turn`.
@MainActor final class LiveVoice: ObservableObject {
    @Published private(set) var mood = Live.Mood.connecting
    @Published private(set) var cost = Live.Spent()
    /// The app the person has turned to, when it isn't the one the conversation is about.
    @Published private(set) var other: NSRunningApplication?
    /// Something else was asked meanwhile: why it didn't start.
    @Published private(set) var note: String?

    private unowned let m: Model
    private var talk: Live.Conversation?, seat: Live.Seat?
    /// Which conversation this is. What still arrives from the last one is let go.
    private var number = 0
    private var began = Date(), first = "", model = "", heard = false
    private var done: [Outcome] = [], trail: [String] = []
    /// What the person had said when the last step was asked for, when they last used the Mac between two steps, and why the
    /// last step was waiting as it ended.
    private var words: String?, used: Date?, rest = Live.Rest.no
    /// Each thing they ask for is a request of its own, so Undo takes back that and no more.
    private var run = Run.own()
    private var escape: HotKey?, looking: Task<Void, Never>?, noting: Task<Void, Never>?, asking = false
    private(set) var sign: FloatingPanel?

    /// Tells the menu bar icon.
    var onChange: () -> Void = {}
    /// Tests put their own here: a pretend server, microphone and speakers.
    var plan: () -> Live.Plan = { Live.plan() }

    init(_ m: Model) { self.m = m }
    #if DEBUG
    func pretend(_ mood: Live.Mood, _ cost: Live.Spent, _ other: NSRunningApplication?) { self.mood = mood; self.cost = cost; self.other = other }
    #endif

    // MARK: starting

    /// Starts it about the app the person is in. Only their own press gets here: the menu, or the button in Settings.
    func start() {
        guard !m.inLive, !asking else { return }
        guard Live.allowed else { m.showSettings(); return }
        guard m.refresh() else { m.showSetup(); return }
        guard m.mayStart() else { return }
        if m.talking { m.endTalking() }
        if let why = Live.trouble() { say(.failed(why)); return }
        switch Voice.hearing {
        case .refused: say(.failed("macOS doesn’t let LordMouse use the microphone. Turn it on in System Settings > Privacy & Security > Microphone.")); return
        case .notAsked:
            asking = true
            Task { await Voice.askMicrophone(); asking = false; if Voice.hearing != .notAsked { start() } }
            return
        case .allowed: break
        }
        guard Unseen.on || Voice.hasMicrophone else { say(.failed(Voice.Problem.microphone)); return }
        let app = theirs()
        // Started from Settings: their app comes forward again, so they see what is done there.
        if NSApp.isActive, !Unseen.on { app?.activate() }
        begin(app?.processIdentifier ?? 0)
    }

    /// How often History had been cleared when this began. Cleared since, nothing of it is written down.
    private var cleared = 0

    private func begin(_ pid: pid_t) {
        number += 1; began = Date(); heard = false; model = Live.model
        cleared = History.shared.timesCleared
        mood = .connecting; cost = .init(); other = nil; note = nil; done = []; trail = []; words = nil; used = nil; rest = .no; run = .own()
        m.liveBegins(pid); first = m.appName
        // The sign comes before the microphone. Without it, nothing listens.
        guard showSign() else {
            m.liveEnds(); hideSign()
            say(.failed("LordMouse couldn’t show the sign for live voice, so it didn’t start.")); return
        }
        seat = makeSeat(pid)
        let n = number
        // In the order it happened: one queue to the next.
        talk = Live.Conversation(plan()) { [weak self] news in DispatchQueue.main.async { MainActor.assumeIsolated { self?.hear(news, n) } } }
        escape = HotKey(kVK_Escape, 0) { [weak self] down in if down { Task { @MainActor in guard let self else { return }; if case .asking = self.m.phase { self.m.answer(false) } else { self.end() } } } }
        looking = Task { [weak self] in while !Task.isCancelled { self?.look(); try? await Task.sleep(for: .milliseconds(900)) } }
        Usage.count(.conversation)
        onChange(); m.announce(Self.sign)
    }

    private func makeSeat(_ pid: pid_t) -> Live.Seat { let s = Live.Seat(pid, pictures: Live.sees); m.connect(s.agent); return s }

    /// LordMouse says why it can't begin, or why it is over.
    private func say(_ o: Outcome) { m.close(); m.via = "live"; m.finish([o]) }

    private static var front: NSRunningApplication? {
        #if DEBUG
        if let pid = Model.front { return NSRunningApplication(processIdentifier: pid) }
        #endif
        return NSWorkspace.shared.frontmostApplication.flatMap { $0.activationPolicy == .regular && $0.processIdentifier != getpid() ? $0 : nil }
    }
    /// The app in front, or the one right behind LordMouse's own window.
    private func theirs() -> NSRunningApplication? {
        if let a = Self.front { return a }
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] where w[kCGWindowLayer as String] as? Int == 0 {
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != getpid(), let a = NSRunningApplication(processIdentifier: pid), a.activationPolicy == .regular { return a }
        }
        if let a = NSRunningApplication(processIdentifier: m.target), !a.isTerminated { return a }
        return NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    }

    // MARK: while it is on

    /// About once a second: whether the person has turned to another app, and whether the sign can be seen.
    private func look() {
        guard m.inLive, let seat else { return }
        if m.phase == .listening {
            let a = Self.front, new = a.flatMap { $0.processIdentifier == seat.pid || $0.isTerminated ? nil : $0 }
            if new?.processIdentifier != other?.processIdentifier { other = new }
        }
        keepSignInView()
    }

    /// "Switch to …": the person picked the app they are in now.
    func switchOver() {
        guard m.inLive, m.phase == .listening, m.job == nil, let a = other else { return }
        other = nil
        guard !a.isTerminated else { return }
        seat = makeSeat(a.processIdentifier)
        m.liveMoves(to: a.processIdentifier)
        talk?.moved()
    }

    private func hear(_ news: Live.News, _ n: Int) {
        guard n == number, m.inLive else { return }
        switch news {
        case .mood(let new):
            if mood != new { m.objectWillChange.send() }      // the light around the panel and the word beside the pointer go by it
            mood = new; if new != .connecting { heard = true }; retitle()
        case .cost(let c): cost = c
        case .step(let call, let words): step(call, words)
        case .holdBack: holdBack()
        case .ended(let why): over(why)
        }
    }

    private func step(_ call: Cloud.Call, _ said: String) {
        guard m.job == nil, let seat else { talk?.stepped(.busy); return }
        let same = said == words
        if !same { run = .own() }
        words = said
        let waits = Live.waits(used: used.map { Date().timeIntervalSince($0) }, before: rest, same: same, touch: Preferences.touch)
        used = nil; rest = .no
        let n = number
        m.liveStep(run, waits: waits) { await seat.step(call, words: said) } done: { [weak self] s, waited in self?.stepped(s, waited, n) }
        retitle()
    }

    private func stepped(_ s: Live.Stepped, _ waited: Live.Rest, _ n: Int) {
        guard n == number, m.inLive else { return }      // it ended while this step was still stopping
        rest = waited
        if let pid = s.pid { m.liveMoves(to: pid); other = nil }
        // History keeps the latest, however long the talk, and nothing of what was done in a private window.
        if !PrivateWindows.surely(m.target) {
            trail = (trail + m.trail.map(Live.short)).suffix(200)
            if let o = s.outcome { done = (done + [o]).suffix(100) }
        }
        talk?.stepped(s)
        retitle()
    }

    /// The person used the Mac between two steps.
    func touched() { used = Date() }
    /// LordMouse asks something: the AI tells the person to answer on the screen. It can't answer.
    func asked() { talk?.asks(); retitle() }
    /// The person pressed Stop: the AI stops too, and does nothing until they ask for something new.
    func hold() { holdBack(); talk?.hold() }
    private func holdBack() { if m.job != nil { m.halt() } }

    /// Something else was asked for. One thing at a time, so the sign says why it doesn't start.
    func sayBusy() {
        let why = String(localized: "Live voice is on. Press End first.")
        note = why; m.announce(why); noting?.cancel()
        noting = Task { try? await Task.sleep(for: .seconds(6)); if !Task.isCancelled { note = nil } }
    }

    // MARK: ending

    /// The person ends it: End, Esc, the shortcut, or turning it off in Settings.
    func end() { talk?.end(.asked) }
    /// LordMouse quits: the microphone is off and the cost is written down once this is back.
    func endNow() {
        guard m.inLive else { return }
        talk?.endNow(.asked); over(.asked)
    }

    private func over(_ why: Live.Why) {
        let last = m.job
        holdBack()
        number += 1; talk = nil; seat = nil; escape = nil; looking?.cancel(); noting?.cancel(); note = nil
        hideSign()
        m.liveEnds(); onChange()
        // What was done, and never what was said. Not when it never got through.
        if heard, cleared == History.shared.timesCleared {
            let minutes = Int((Date().timeIntervalSince(began) / 60).rounded(.up))
            var e = History.Entry(app: first, request: Live.title(minutes: minutes).text, via: "live", ai: "\(Live.provider.short) \(model)", outcomes: done, steps: trail,
                                  tokens: cost.tokens > 0 ? cost.tokens : nil, dollars: cost.dollars > 0 ? cost.dollars : nil)
            e.id = run.id      // so History knows which one Undo is about
            History.shared.add(e)
        }
        guard let o = Live.over(why) else { return }
        Task { _ = await last?.value; if !m.inLive, m.job == nil, m.phase == .typing { say(o) } }
    }

    // MARK: the sign

    /// Who the microphone goes to. It stands there for as long as live voice is on.
    static var sign: String { String(localized: "Live voice: your microphone goes to \(Live.provider.short)") }
    /// What LordMouse is doing.
    var doing: String {
        if let note { return note }
        switch m.phase {
        case .asking: return String(localized: "Waits for your answer on the panel")
        case .working where !m.current.isEmpty: return m.current
        case .working: return String(localized: "Working…")
        default: break
        }
        return switch mood {
        case .connecting: String(localized: "Connecting…")
        case .listening: String(localized: "Listening…")
        case .hearing: String(localized: "Hears you…")
        case .thinking: String(localized: "Thinking…")
        case .talking: String(localized: "Talking. Speak up to interrupt it.")
        }
    }

    /// On top of everything, at the top of the screen in the middle, until the person drags it. It never takes the keyboard.
    private func showSign() -> Bool {
        let w = FloatingPanel(LiveSign(m: m, live: self))
        w.takesKeys = false; w.becomesKeyOnlyIfNeeded = true; w.level = .statusBar
        sign = w
        Shown.apply(w); retitle()
        if let size = w.contentView?.fittingSize { w.setContentSize(size) }      // before it is placed, or it would be placed by its corner
        let mouse = NSEvent.mouseLocation
        if let s = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame {
            w.setFrameOrigin(NSPoint(x: s.midX - w.frame.width / 2, y: s.maxY - 10 - w.frame.height))
        }
        w.orderFrontRegardless()
        return w.isVisible
    }
    private func hideSign() { sign?.orderOut(nil); sign = nil }
    /// Never off the edge, wherever it was dragged and whatever screen was unplugged: it says that the microphone is on.
    private func keepSignInView() {
        guard let w = sign, NSEvent.pressedMouseButtons == 0 else { return }
        if !w.isVisible { w.orderFrontRegardless() }
        let f = w.frame
        guard !NSScreen.screens.contains(where: { $0.visibleFrame.contains(f) }), let s = (w.screen ?? NSScreen.main)?.visibleFrame else { return }
        w.setFrameOrigin(NSPoint(x: min(max(f.minX, s.minX), s.maxX - f.width), y: min(max(f.minY, s.minY), s.maxY - f.height)))
    }
    /// For VoiceOver, which reads the window's name.
    private func retitle() { sign?.title = Self.sign + ". " + doing }
    /// LordMouse is about to click by position: the click goes through the sign, which stays where it is.
    func aside(_ through: Bool) { sign?.ignoresMouseEvents = through || Unseen.on }
}

/// The sign that is on screen for as long as live voice is on: who the microphone goes to, what LordMouse is doing, about how
/// much it has cost, and End. Its width never changes, so End stays under the hand that is about to press it.
struct LiveSign: View {
    @ObservedObject var m: Model
    @ObservedObject var live: LiveVoice
    @Environment(\.accessibilityReduceMotion) private var still
    static let width = 460.0

    private func status(app: Bool, cost: Bool) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: (app ? m.appName + " · " : "") + live.doing)
            if cost, let c = Live.about(live.cost) { Text(verbatim: " · ") + Text("about \(c)") }
        }.lineLimit(1)
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            HStack(spacing: 12) {
                Circle().fill(.red).frame(width: 11, height: 11).scaleEffect(live.mood == .hearing && !still ? 1.35 : 1)
                    .animation(.easeOut(duration: 0.15), value: live.mood == .hearing).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: LiveVoice.sign).font(.headline).fixedSize(horizontal: false, vertical: true)
                    // When there is no room for all of it, the app's name goes first, then the cost.
                    ViewThatFits(in: .horizontal) { status(app: true, cost: true); status(app: false, cost: true); status(app: false, cost: false) }
                        .font(.callout).foregroundStyle(Look.dim)
                }
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                Button("End", action: live.end).buttonStyle(PanelButton(primary: true)).fixedSize().help("Or press Esc")
            }
            if let a = live.other, let name = a.localizedName { Button("Switch to \(name)", action: live.switchOver).buttonStyle(PanelButton()) }
        }
        .padding(.leading, 16).padding(.trailing, 12).padding(.vertical, 10)
        .tint(Look.amber).foregroundStyle(Look.text)
        .frame(width: Self.width)
        .background(LinearGradient(colors: [Look.top, Look.bottom], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Look.line))
    }
}

// MARK: Settings

/// What Settings edits. Apart from `SettingsModel`, because the key is the same one as in the AI tab and can change there.
@MainActor final class LiveSettings: ObservableObject {
    @Published private(set) var on = Live.allowed
    /// The screen that says what it does, before it is turned on.
    @Published var terms = false
    @Published var key = ""
    @Published private(set) var hasKey = Keys.has(Live.provider)
    /// Writing a new key over the saved one.
    @Published var replacing = false
    @Published private(set) var notSaved = false
    @Published var model = Live.model { didSet { Preferences.liveModel = model } }
    @Published var voice = Live.voice { didSet { Preferences.liveVoice = voice } }
    @Published var pictures = Preferences.livePictures { didSet { Preferences.livePictures = pictures; if pictures, !Eyes.allowed, !Unseen.on { Eyes.ask() } } }

    /// Turning it on asks first, every time. Turning it off ends a conversation under way.
    func turn(_ yes: Bool, _ live: LiveVoice) {
        if yes { terms = !Live.allowed; on = Live.allowed; return }
        Live.allow(false); on = false; live.end()
    }
    func agree() { Live.allow(true); on = true; terms = false; look() }
    func look() { hasKey = Keys.has(Live.provider); if !hasKey { replacing = false } }
    func saveKey() {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !k.isEmpty else { return }
        notSaved = !Keys.set(k, for: Live.provider)
        if !notSaved { key = ""; replacing = false; NotificationCenter.default.post(name: .keysChanged, object: nil) }
        look()
    }
}

struct LiveSection: View {
    @ObservedObject var m: Model
    @StateObject var s = LiveSettings()
    private let who = Live.provider.short

    var body: some View {
        Section("Live voice (preview)") {
            Toggle("Live voice", isOn: Binding(get: { s.on }, set: { s.turn($0, m.live) }))
            small(s.on ? "On. Nothing is sent until you start it. While it runs, your voice goes to \(who) and a sign stays on screen."
                       : "Talk with one AI that hears you, sees the window you’re in and answers out loud at once, while LordMouse does the steps. Your voice goes to \(who), and it costs money by the minute on your own key. Listening on this Mac stays as it is.")
            if s.on {
                LabeledContent("Your \(who) key") {
                    if s.hasKey, !s.replacing { HStack { Text("Saved in your keychain").foregroundStyle(.secondary); Button("Change…") { s.replacing = true } } }
                    else {
                        HStack {
                            SecureField("Paste your key", text: $s.key, prompt: Text("Paste your key")).labelsHidden().onSubmit { s.saveKey() }
                            Button("Save") { s.saveKey() }.disabled(s.key.isEmpty)
                            if s.replacing { Button("Cancel") { s.key = ""; s.replacing = false } }
                        }
                    }
                }
                if s.notSaved { Text(verbatim: SettingsModel.notSaved).modifier(Small(color: .red)) }
                if s.replacing { small("It’s the same key as in Settings > AI, so requests use the new one too. A conversation that is running keeps the old one.") }
                if !s.hasKey, let page = Live.provider.keyPage { Link("Get your \(who) key…", destination: page).font(.callout) }
                Picker("Voice AI", selection: $s.model) {
                    ForEach(Array(Live.models.enumerated()), id: \.element.id) { i, a in (i == 0 ? Text("\(a.name) (costs less)") : Text("\(a.name) (understands more)")).tag(a.id) }
                }
                small("The bigger one costs about three times as much for sound, and more for the rest.")
                Picker("Its voice", selection: $s.voice) { ForEach(Live.voices, id: \.id) { Text(verbatim: $0.name).tag($0.id) } }
                small("It speaks your language with any of them.")
                Toggle("Let it see pictures of the window", isOn: $s.pictures)
                if s.pictures, !Eyes.allowed {
                    HStack {
                        small("macOS needs your OK: turn on LordMouse under Screen & System Audio Recording.")
                        Button("Open Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) }
                    }
                }
                small("Helps in games and drawings. Pictures of the window go to \(who) with every look, with password fields blacked out. Off: only the words in it.")
                LabeledContent("Start talking") { Button(m.inLive ? "End Live Voice" : "Start Live Voice") { if m.inLive { m.live.end() } else { s.saveKey(); m.live.start() } } }
                small("Or choose “Start Live Voice” in the menu, from the app you want help with.")
            }
        }
        .onAppear { s.look() }
        .onReceive(NotificationCenter.default.publisher(for: .keysChanged)) { _ in s.look() }
        .sheet(isPresented: $s.terms) { LiveTerms(yes: s.agree) { s.terms = false } }
    }
    private func small(_ t: LocalizedStringKey) -> some View { Text(t).modifier(Small()) }
}

/// Before the first time: what goes out, what it costs, and how it ends. Return, Esc and closing it all mean "Not Now".
struct LiveTerms: View {
    let yes: () -> Void, no: () -> Void
    private let who = Live.provider.short

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Turn on live voice?").font(.title2.weight(.semibold))
            Text("While live voice is on:")
            row("mic", "Everything the microphone hears goes to \(who), as you speak.")
            row("macwindow", "The words in the window you use it in go to \(who) too, when it looks and after every step. So do the words in another app it opens. Pictures go only if you turn those on.")
            row("creditcard", "It costs money by the minute, on your own \(who) key: by our estimate a few cents a minute with the smaller AI, and several times that with the bigger one. Your monthly limit in Settings > AI counts it.")
            Text("A sign stays on screen the whole time. Press End on it, press Esc or say “that’s all” to stop. It also ends by itself after a minute of silence.")
            Text("LordMouse saves no sound and nothing that was said, only a list of the steps. \(who) says it may keep what it receives for up to 30 days, to check for abuse.").foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Turn On", action: yes)
                Button("Not Now", action: no).keyboardShortcut(.defaultAction)
            }
            .padding(.top, 6)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(24).frame(width: 480)
        .onExitCommand(perform: no)
    }
    private func row(_ mark: String, _ words: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: mark).foregroundStyle(Look.amber).frame(width: 20).accessibilityHidden(true)
            Text(words).fixedSize(horizontal: false, vertical: true)
        }
    }
}
