import AppKit

public struct Report: Sendable {
    public var steps: [(request: String, outcome: Outcome, how: String, ms: Int)] = []
    /// The app it ended in: a request can go from one app to another.
    public var pid: pid_t = 0
    public var ok: Bool { !steps.isEmpty && steps.allSatisfy { $0.outcome.ok } }
}

/// Request in, verified actions out: understand, find the control, ask if it matters, act, check.
public final class Engine: @unchecked Sendable {
    public struct Question: Sendable {
        public let said: Said; public let app: String; public let frame: CGRect
        /// What it is about to do, for the person. A question mark goes after it.
        public var action: String { said.text }
        /// The exact words that would be typed or sent, shown in full so nothing hides in them.
        public let detail: String?
        /// False when it only asks because the person wants to approve every step.
        public let risky: Bool
        /// The AI agent that wants to come in, when that is the question.
        var visitor: Visitors.Visitor?
        /// A phone wants to be let in, or a link was opened.
        var isPhone = false, isLink = false
        /// It lets somebody or something in from outside, so a yes takes a press of the button and never a voice. See `link` and `connect`.
        public internal(set) var needsButton = false
        public init(action: @autoclosure () -> String.LocalizationValue, app: String, frame: CGRect, detail: String? = nil, risky: Bool = true) {
            self.init(Said(action()), app: app, frame: frame, detail: detail, risky: risky)
        }
        public init(_ said: Said, app: String, frame: CGRect, detail: String? = nil, risky: Bool = true) {
            self.said = said; self.app = app; self.frame = frame; self.detail = detail; self.risky = risky
        }
    }
    /// Called before anything that is hard to undo. Return false to cancel.
    public var confirm: @Sendable (Question) async -> Bool = { _ in false }
    /// What it is doing now, and whether that is a step worth keeping in history.
    public var onStep: @Sendable (Said, Bool) -> Void = { _, _ in }
    public var onTarget: @Sendable (CGRect) -> Void = { _ in }
    /// The app the step being done now is in.
    public private(set) var at: pid_t = 0
    public var dryRun = false
    /// What is on the clipboard. Tests put their own here.
    var clipboard = Pasting.Board()
    /// False when the request came from another AI or an unchecked link, not from the person: then text to type,
    /// websites to open and things to remember are checked with the person first.
    public var fromPerson = true
    /// The request was spoken, and in English: speech recognition may have put a full stop after it, or got a name wrong.
    public var spoken = false, heardEnglish = false
    /// Controls showing a number on screen, after "show numbers". Number 1 is the first.
    public var numbered: [Control] = []
    public var onNumbers: @Sendable ([Control]) -> Void = { _ in }
    /// Only controls inside this part of the screen, when the person picked an area.
    public var region: CGRect?
    /// The same, with its window and the words that were in it. Set together with `region`.
    public var area: Area?
    /// The words in a part of the app's window, read in a picture of it. Tests put their own here.
    var wordsIn: (_ pid: pid_t, _ part: CGRect, _ request: String) async -> String? = { await Area.words($0, $1, for: $2) }
    /// "tell me when …": the app watches in the background.
    public var onWatch: @Sendable (String, pid_t) -> Void = { _, _ in }
    /// Something to draw over the app. Nil takes away what was drawn.
    public var onDraw: @Sendable (Drawing?) async -> Void = { _ in }
    /// There was a drawing on the screen when the person asked this, and it was the last thing LordMouse did.
    public var hadDrawing = false, drewLast = false
    private var drawn = 0
    /// Which step of the request this is, from 0.
    private var place = 0, count = 1
    public var onRecall: @Sendable (String) -> Void = { _ in }
    /// The person lets LordMouse read words in pictures, and so does macOS. Then it reads the words in a picture where the app names nothing like it.
    public var sees = false
    /// The person's chosen AI is ready to go on where this gets stuck.
    public var canHandOver = false
    /// The last run met something it doesn't know, so the AI should take the rest.
    public private(set) var stuck = false
    /// The last run pressed what was named, but that brought up more to press, so the goal may not be reached yet.
    public private(set) var interrupted = false
    /// The last run didn't understand the words, and there was no AI to work them out.
    public private(set) var needsAI = false
    /// Called with true just before a click by position and false after, so LordMouse's own panel can step aside.
    public var aside: @Sendable (Bool) async -> Void = { _ in }
    let brain = Brain()
    private var apps: [String: URL] { Apps.now().names }
    private var look: (pid: pid_t, task: Task<Screen.Reading, Never>)?

    /// What really presses. Tests put their own here.
    var hands: (_ c: Control, _ how: String, _ pid: pid_t) async throws -> Outcome = { try await Hands.press($0, how: $1, pid: $2) }
    /// The model on this Mac that picks a control, and why it can't right now. Tests put their own here.
    var choose: (_ request: String, _ controls: [Control], _ counts: Bool) async throws -> Control? = { try await Brain().choose($0, from: $1, counts: $2) }
    var problem: () -> Said? = { Brain.problem }
    public init() {}

    /// Starts reading the screen while the user is still talking, so the answer feels immediate.
    public func prepare(pid: pid_t) {
        Screen.wake(pid)
        look = (pid, Task.detached(priority: .userInitiated) { await Screen.settled(pid) })
        brain.warmUp()
    }

    public func controlNames() async -> [String] { (await look?.task.value.controls ?? []).map(\.leaf) }

    /// Something on screen is called exactly this, so that is what the person means.
    public func names(_ request: String, pid: pid_t) async -> Bool {
        let controls = (look?.pid == pid ? await look!.task.value : await Screen.settled(pid)).controls
        return Language.exact(request, in: controls) != nil
    }

    /// True when every step is a plain command or names something on screen exactly, so no AI is needed.
    /// With a cloud AI chosen, these still run here, in a fraction of a second.
    public func handlesAlone(_ request: String, pid: pid_t) async -> Bool {
        let steps = Language.steps(request)
        if Apps.sure(request) { return true }
        guard !steps.isEmpty, !Language.isQuestion(request) else { return false }
        let controls = (look?.pid == pid ? await look!.task.value : await Screen.settled(pid)).controls
        for s in steps {
            let i = quickly(s, pid, controls, of: steps.count) == nil ? Language.instant(s) : nil
            guard await alone(s, i, of: steps.count, pid, controls) else { return false }
        }
        return true
    }
    private func alone(_ s: String, _ i: Language.Instant?, of count: Int, _ pid: pid_t, _ controls: [Control]) async -> Bool {
        if i == nil, quickly(s, pid, controls, of: count) != nil { return true }
        if let i {
            // "type ..." needs to know which field, unless the cursor is in one and these are surely the words.
            if case .type(_, let field) = i { return count == 1 && field == nil && Language.literal(s) != nil && Agent.cursorInText(pid) && !Agent.cursorInPassword(pid) }
            if case .set = i { return false }
            if case .click(let t, _) = i { return Language.exact(t, in: controls) != nil }
            if case .open(let what) = i { return Language.exact(s, in: controls) != nil || target(what) != nil }
            // Two buttons called Delete: which one takes looking.
            if case .key(let k) = i { return Language.exact(s, in: controls) != nil || !Language.isAlsoAButton(k, in: controls) }
            // "search for racing games in my recent tabs": it says where to look, so it isn't only words to type.
            if case .search(let what) = i { return !Language.saysWhere(what) }
            // With nothing playing it is about something else: a button with that name, or something the AI may know.
            // "Search for Monsoon, then play the song" isn't about the one that is paused.
            if case .media(let a) = i {
                if Language.exact(s, in: controls) != nil { return true }
                return count > 1 && Media.starts(s) ? false : await Media.could(a)
            }
            if case .draw(_, let what, _, _) = i { return (Language.exact(what, in: controls) ?? Language.exact(s, in: controls)) != nil }
            if case .clearDrawing = i { return hadDrawing || Language.exact(s, in: controls) != nil }
            return true
        }
        return Language.exact(s, in: controls) != nil || digitKey(s, pid, controls) != nil
    }

    /// Does one of the plain commands, like "next tab" or "volume to 40", without a look at the window. Nil: it can't be sure, and did nothing.
    /// The app puts its `QuickHands` here, which ask first where they have to, whoever the request is from.
    public var quick: ((_ q: Quick, _ said: String, _ pid: pid_t) async -> (outcome: Outcome, pid: pid_t)?)?
    /// The plain command a step is, if it may be done like that here.
    func quickly(_ step: String, _ pid: pid_t, _ controls: [Control], of count: Int) -> Quick? {
        // The person's own single command was tried by the app before it came here.
        if count == 1, fromPerson { return nil }
        // Guide Mode shows where things are, and a part of the screen that was picked is for the ordinary way.
        guard quick != nil, !dryRun, region == nil, let q = Quick.find(step) ?? Quick.named(step) else { return nil }
        switch q.act {
        // Those go on until they are stopped, or need an answer.
        case .hold, .which, .halt, .release: return nil
        // Only the person sees what their pointer is on.
        case .click, .drag, .point, .pointAt: if !fromPerson { return nil }
        default: break
        }
        if Quick.wantsABrowser(step, q, in: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "") { return nil }
        // A button that is called this comes first.
        return Quick.mayBeAButton(step) && Language.exact(step, in: controls) != nil ? nil : q
    }

    /// "Press 7" where nothing is called 7, as in a box to type in or a game: the 7 key. Not when something has a 7 in its name: that may be meant.
    private func digitKey(_ step: String, _ pid: pid_t, _ controls: [Control]) -> String? {
        guard region == nil, let key = Language.digitKey(step), !Agent.cursorInPassword(pid) else { return nil }
        return controls.contains { Language.norm($0.leaf).split(separator: " ").contains { $0 == key || Language.numbers[String($0)] == key } } ? nil : key
    }
    /// LordMouse's own Settings, when that is what a step opens.
    private func opensOwn(_ step: String) -> Bool {
        guard case .open(let what)? = Language.instant(step), case .own? = target(what) else { return false }
        return true
    }
    /// What no step may follow: the Mac is on its way to sleep, or LordMouse's own Settings are in front.
    private func isLast(_ step: String) -> Outcome? {
        if case .power? = Language.instant(step) { return .nothingChanged("I didn’t do the rest after that.") }
        return opensOwn(step) ? .nothingChanged("LordMouse doesn’t work in its own Settings, so I stopped there. They are yours to change.") : nil
    }

    /// The app, folder or website that is meant.
    private func target(_ what: String) -> Finder_.Target? { Finder_.closest(what, apps: apps, heard: spoken && heardEnglish) }

    /// Instead of a step that would land in whatever window came up after one was closed.
    public static var windowIsGone: Outcome { .failed("That window has closed, so I stopped there.") }

    /// Numbers on screen are for the next request only: after any other they would lie over things that have moved.
    public func clearNumbers(before steps: [String]) {
        guard !numbered.isEmpty, !Language.usesNumbers(steps) else { return }
        numbered = []; onNumbers([])
    }

    /// Whether a request can begin without an app in front: it opens one first, or it is about none.
    public static func needsNoWindow(_ request: String, apps: [String: URL]) -> Bool {
        let steps = Language.steps(request)
        for step in steps {
            switch Language.instant(step) {
            // What comes after this is about the app it opens.
            case .open(let what)?: return Finder_.closest(what, apps: apps) != nil
            case .media?, .power?, .recall?, .remember(_, here: false)?, .forgetAll?, .hideNumbers?: continue
            default: if !Quick.needsNoWindow(step) { return false }
            }
        }
        return !steps.isEmpty
    }

    public func run(_ request: String, pid start: pid_t) async -> Report {
        var report = Report(), pid = start, closed = false
        stuck = false; interrupted = false; needsAI = false; drawn = 0
        defer { report.pid = pid }
        let steps = Language.steps(request)
        clearNumbers(before: steps)
        for (i, step) in steps.enumerated() {
            if Task.isCancelled { report.steps.append((step, .stopped, "", 0)); break }
            if closed {
                if Quick.leadsToAWindow(step) { closed = false }
                else if !Quick.needsNoWindow(step) { report.steps.append((step, Self.windowIsGone, "", 0)); break }
            }
            place = i; count = steps.count
            if i > 0 { await Policy.beat() } else { await Hold.shared.wait() }
            onStep(Said(verbatim: step), true)
            let t = Date()
            let fresh = i > 0 || look?.pid != pid
            let reading = fresh ? await Screen.settled(pid) : await look!.task.value
            var controls = reading.controls
            if let region { controls = controls.filter { $0.frame.intersects(region) } }
            // Drawings belong together until something is done.
            if drawn > 0 { if case .draw? = Language.instant(step) {} else { drawn = 0; await onDraw(nil) } }
            let closes = i + 1 < steps.count && !dryRun ? Quick.find(step)?.act : nil
            // The last tab takes its window with it.
            let window = closes == .window(.close, nil) || closes == .window(.quit, nil) || closes == .tab(.close) ? Screen.window(pid) : nil
            let mark = Behind.before(pid)
            let (outcome, how, newPid) = await perform(step, pid: pid, controls: controls, left: reading.left)
            Behind.after(mark, newPid ?? pid)
            if outcome.ok, let window {
                // Still there if the app asks something first, and then the next step may be the answer.
                for _ in 0..<(closes == .tab(.close) ? 5 : 15) {
                    if Screen.attribute(window, "AXRole") == nil { closed = true; break }
                    try? await Task.sleep(for: .milliseconds(40))
                }
            }
            report.steps.append((step, outcome, how, Int(Date().timeIntervalSince(t) * 1000)))
            if let newPid { pid = newPid; Screen.wake(pid) }
            if case .failed = outcome { break }          // never carry on past a failure
            if outcome.ok, !dryRun, i + 1 < steps.count, let end = isLast(step) {
                if opensOwn(step), case .open? = Language.instant(steps[i + 1]) { continue }
                report.steps.append((steps[i + 1], end, "", 0)); break
            }
            // It asked for an app and saw none appear: the rest would land in the wrong window.
            if canHandOver, i + 1 < steps.count, newPid == nil, case .nothingChanged = outcome, case .open = Language.instant(step) { stuck = true; break }
            // "Save the map" that is also a button's name is pressed at once. If that brings up more to press, the goal may
            // not be reached yet, so the AI looks and goes on. "Press Save" asked for the press and nothing else.
            if canHandOver, !dryRun, i + 1 == steps.count, case .worked = outcome, Language.instant(step) == nil, !Language.onlyAPress(step) {
                await Screen.calm(pid, ms: 700)
                let before = Set(controls.map(\.label))
                interrupted = await Screen.settled(pid).controls.contains { $0.visible && ["Button", "Item", "MenuButton"].contains($0.role) && !before.contains($0.label) }
            }
        }
        look = nil
        return report
    }

    /// `left`: what wasn't read when `controls` were.
    func perform(_ step: String, pid: pid_t, controls: [Control], left: Screen.Left = .init()) async -> (Outcome, String, pid_t?) {
        at = pid
        var left = left
        if let quick, let q = quickly(step, pid, controls, of: count), let done = await quick(q, step, pid) { return (done.outcome, "instant", done.pid == pid ? nil : done.pid) }
        var instant = Language.instant(step)
        if case .media(let a) = instant {
            // What is playing answers to the keyboard's media keys, whichever window is in front.
            if !(place > 0 && Media.starts(step)), await Media.could(a) {
                if dryRun { return (yours(a.step), "instant", nil) }
                if Policy.mustAsk(nil), !(await confirm(.init(a.step, app: appName(pid), frame: .zero))) { return (.failed("Cancelled."), "instant", nil) }
                return (await Media.act(a, pid: pid), "instant", nil)
            }
            instant = nil
        }
        // About the Mac itself, whichever app is in front.
        if case .power(let a) = instant {
            if dryRun { return (.worked("Guide Mode does nothing itself. You find this in the Apple menu, at the top left of the screen."), "instant", nil) }
            if Power.mustAsk(a, plainly: fromPerson && !Policy.unconfirmedLink), !(await confirm(Power.question(a))) { return (.failed("Cancelled."), "instant", nil) }
            return (await Power.act(a), "instant", nil)
        }
        if let ask = Apps.asks(step) { return (Apps.answer(ask, agent: !fromPerson), "instant", nil) }
        // "Press Delete" where there is a button called that: the button.
        if case .key(let k) = instant, Language.isAlsoAButton(k, in: controls) { instant = nil }
        // First of all, before a question is answered too: an earlier step may have led to an app that is off limits.
        if case .open(let what) = instant, let t = target(what) {
            if let no = Policy.refusal(t) { return (.failed(no), "", nil) }
        } else if case .undo = instant {      // it may be about another app, and asks for each one it touches
        } else if let no = Policy.refusal(pid) { return (.failed(no), "", nil) }
        if instant == nil, Language.isQuestion(step) {
            if let p = Brain.problem { needsAI = true; if let o = await inPicked(step, pid) { return (o, "words in a picture", nil) }; return (.failed("I can't answer questions without an AI. You can still ask for things by their exact name, like “press Send”. \(p.words)"), "", nil) }
            // About a picked part the model gets the words in it, and nothing else that is in the window.
            let (text, unread) = region == nil ? Screen.words(pid, limit: 6000) : (await wordsPicked(step, pid).map { String($0.prefix(6000)) } ?? "", Screen.Left())
            if text.isEmpty { return (Screen.blocked(pid) ? .failed("LordMouse isn't allowed to read \(self.appName(pid)) yet.") : .failed("I can't read any text in \(self.appName(pid))."), "", nil) }
            do { return (.answer(Said(verbatim: try await brain.answer(step, app: appName(pid), text: text, all: unread.isNothing)).then(unread.afterAnswer)), "on-device model", nil) }
            catch is CancellationError { return (.stopped, "", nil) }
            catch { return (.failed("The on-device model couldn't answer: \(error.localizedDescription)"), "", nil) }
        }
        if controls.isEmpty, Screen.blocked(pid) {
            switch instant {
            case .open, .undo: break
            default:
                return (.failed("LordMouse isn't allowed to control \(self.appName(pid)) yet. Add it in System Settings > Privacy & Security > System & App Protection Override."), "", nil)
            }
        }
        switch instant {
        case .scroll(let d): return (dryRun ? yours(Step.scroll(d)) : await Hands.scroll(d, pid: pid), "instant", nil)
        case .undo(let that):
            if that, drewLast { return await perform("clear the drawing", pid: pid, controls: controls, left: left) }
            // Guide Mode has done nothing itself, so there is only the app's own.
            return dryRun ? (yours(Step.keys("cmd+z")), "instant", nil) : await takeBack(that: that, pid: pid)
        case .key(let k):
            if Policy.isForbidden(keys: k) { return (.failed(Policy.never), "instant", nil) }
            let pastes = !fromPerson && Live.pastes(keys: k), ask = await askToPaste(pastes, Step.keys(k), pid, no: Said("Cancelled."))
            if let no = ask.no { return (no, "instant", nil) }
            // What another AI put in the address bar, perhaps by pasting, opens now.
            if !fromPerson, !dryRun, Agent.goes(keys: k), let site = inBar(nil, pid).flatMap({ strange($0, pid) }) {
                if !(await confirm(.init(Step.open(site.host() ?? ""), app: appName(pid), frame: .zero, detail: site.absoluteString, risky: true))) { return (.failed("Cancelled."), "instant", nil) }
                agreed.insert(Agent.plain(site))
            } else if !ask.asked, Agent.mustAsk(keys: k, pid), !(await confirm(.init(Step.keys(k), app: appName(pid), frame: .zero))) { return (.failed("Cancelled."), "instant", nil) }
            if pastes, Agent.cursorInPassword(pid) { return (Self.password, "instant", nil) }
            return (dryRun ? yours(Step.keys(k)) : await Hands.pressKeys(k, pid: pid), "instant", nil)
        case .open(let what):
            if Language.exact(step, in: controls) == nil, let t = target(what) {
                if dryRun { return (yours(Step.open(what)), "instant", nil) }
                if case .own = t { let (o, _) = await Finder_.open(t); return (o, "instant", nil) }
                // A website another AI picked could carry what's on screen away in its address.
                var site: URL? = nil
                if case .web(let u) = t { site = u }
                let unchecked = site != nil && !fromPerson && Policy.asksForSites
                if unchecked || Policy.mustAsk(nil), !(await confirm(.init(Step.open(site?.host() ?? what), app: appName(pid), frame: .zero, detail: site?.absoluteString, risky: unchecked))) { return (.failed("Cancelled."), "instant", nil) }
                let (o, p) = await Journal.open(t, inFront: !Behind.on, anew: Finder_.wantsNew(step, what))
                return (o, "instant", p)
            }
        case .type where fromPerson && Language.isToCompose(step):
            // The engine has only their own words. A chosen AI that can go on from here writes it.
            if canHandOver { stuck = true } else { needsAI = true }
            return (.failed("Finding the words for that takes a cloud AI. To have exact words typed, say “type” and then the words."), "", nil)
        case .type(let text, let field): return await enter(spoken ? Language.spokenText(text, in: step) : text, field: field, step: step, pid: pid, controls: controls)
        case .set(let field, let text):
            if let f = Language.exact(field, in: controls.filter(\.isField)) { return await fill(f, text, pid: pid, how: "exact name") }
        case .search(let text):
            let boxes = controls.filter { $0.isField && Agent.searchish($0) && ($0.role == "SearchField" || Language.isSearch($0.label)) }
            // The page's own search box first; the address bar only when there is nothing else.
            if let f = boxes.first(where: { !Language.isAddress($0.label) }) ?? boxes.first { return await fill(f, text, pid: pid, submit: true, how: "search field") }
        case .screenshot:
            return (dryRun ? yours(Step.picture(nil)) : await Eyes.toClipboard(pid), "instant", nil)
        case .showNumbers:
            if Behind.isBehind(pid), let w = Screen.window(pid), Drawing.hides(Screen.node(w).frame, pid) == .behind {
                return (.failed("\(self.appName(pid)) is behind your other windows, so numbers can’t be shown on it."), "instant", nil)
            }
            numbered = Array(controls.filter { $0.visible && $0.frame.width > 1 && $0.frame.height > 1 }.prefix(99))
            onNumbers(numbered)
            return numbered.isEmpty ? (.failed("I can't see anything to number in \(self.appName(pid))."), "instant", nil)
                                    : (.worked("Numbered \(self.numbered.count) things. Say or type a number, like “number 3”."), "instant", nil)
        case .hideNumbers:
            numbered = []; onNumbers([])
            return (.worked("Numbers hidden."), "instant", nil)
        case .draw(let shape, let target, let words, let color):
            // An app can have a button with that name, like "Circle tool".
            if Language.exact(step, in: controls) != nil { break }
            let (found, _, no) = await seek(target, controls, &left, pid)
            guard let c = found else { return (no ?? .stopped, "", nil) }
            if drawn >= Drawing.most { return (.failed("That’s as much as fits on the screen at once."), "instant", nil) }
            let (d, now) = await Drawing.inView(front: fromPerson) { Screen.nowAt(c).map { Drawing(shape, on: $0, words: words, color: color, pid: pid, by: c.moved(to: $0), isOn: true, among: controls) } }
            guard let d else {
                return (now == .behind ? .failed("\(self.appName(pid)) is behind another window, so there’s nothing to draw on.") : .failed("\(c.leaf) isn’t in view, so there’s nothing to draw on."), "instant", nil)
            }
            drawn += 1
            await onDraw(d)
            return (.worked("Marked \(c.leaf) on the screen."), "instant", nil)
        case .clearDrawing:
            guard hadDrawing else { break }      // then it is about the app's own
            return (.worked("The drawing is gone."), "instant", nil)
        case .number(let k):
            guard !numbered.isEmpty else { return (.failed("Say “show numbers” first, then pick one."), "instant", nil) }
            guard (1...numbered.count).contains(k) else { return (.failed("Pick a number from 1 to \(self.numbered.count)."), "instant", nil) }
            let c = numbered[k - 1]
            numbered = []; onNumbers([])
            return await act(c, step: step, pid: pid, how: "number")
        case .recall(let q):
            if !fromPerson { return (.failed("Only the person at this Mac can search screen memory."), "instant", nil) }
            // Off, what was saved before can still be searched.
            guard Recall.on || !Recall.shared.isEmpty else { return (.failed("Screen memory is off. Turn it on in Settings > Memory."), "instant", nil) }
            onRecall(q)
            if !Recall.on { return (.worked("Searching screen memory for “\(q)”. It’s off, so only what was saved before is there."), "instant", nil) }
            return (.worked("Searching screen memory for “\(q)”."), "instant", nil)
        case .expect(let words): return await expect(words, pid: pid)
        case .watch(let what):
            // It goes on by itself for hours, reading the app and asking the AI, so another AI or a link needs a yes to start it. Guide Mode answers its own questions with yes.
            if !fromPerson {
                let yes = dryRun ? false : await confirm(.init(action: "Keep watching \(self.appName(pid)) until this happens", app: appName(pid), frame: .zero, detail: what, risky: false))
                if !yes { return (.failed("Cancelled. Nothing is being watched."), "instant", nil) }
            }
            onWatch(what, pid)
            return (.worked("I’ll watch \(self.appName(pid)) and tell you when \(what)."), "instant", nil)
        case .remember where dryRun, .forgetAll where dryRun:
            // Guide Mode answers its own questions with yes, so nothing may hang on one here.
            return (.worked("Guide Mode changes nothing. You can do this in Settings > Memory."), "instant", nil)
        case .remember(let t, let here):
            // What's remembered goes to the AI with every later request as the person's own wish, so only they can add to it.
            if !fromPerson, !(await confirm(.init(action: "Remember this for every later request", app: "LordMouse", frame: .zero, detail: t))) { return (.failed("Cancelled. Nothing was remembered."), "instant", nil) }
            Memory.keep(t, in: here ? pid : nil)
            return (here ? .worked("I’ll remember that in \(self.appName(pid)). See it in Settings > Memory.") : .worked("I’ll remember that. See it in Settings > Memory."), "instant", nil)
        case .forgetAll:
            if !Policy.goesAhead, !(await confirm(.init(action: "Forget everything you asked LordMouse to remember", app: "LordMouse", frame: .zero, risky: false))) { return (.failed("Cancelled. I still remember."), "instant", nil) }
            Memory.reset()
            Journal.shared.add(.init(what: Said("Forgot everything you asked me to remember"), place: .init(getpid()), way: .never()))
            return (.worked("Done. I’ve forgotten everything you asked me to remember."), "instant", nil)
        case .click(let target, let how):
            let (found, guess, no) = await seek(target, controls, &left, pid)
            guard let c = found else { return (no ?? .stopped, "", nil) }
            return await Hands.asNamed(c, rules: { c, was in
                if let no = Policy.forbidden(c) { return (.failed(no), "instant", nil) }
                let why = Risk.reason(c, request: step, written: Agent.cursorHasWords(pid)), unnamed = c.label.hasPrefix(Screen.noName)
                let pastes = !fromPerson && how != "right" && !c.isField && Live.pastes(c), ask = await askToPaste(pastes, Step.press(c, how: how), pid, c.frame, no: Said("Cancelled. Nothing was clicked."))
                if let no = ask.no { return (no, "", nil) }
                if guess || (Policy.mustAsk(why, c) && !(ask.asked && why == nil)) || (unnamed && was != nil), !(await confirm(.init(Step.press(c, how: how), app: appName(pid), frame: c.frame, detail: Hands.detail(c, was), risky: why != nil || unnamed || c.seen != nil))) { return (.failed("Cancelled. Nothing was clicked."), "", nil) }
                if pastes, Agent.cursorInPassword(pid) { return (Self.password, "", nil) }
                onTarget(c.frame)
                return dryRun ? (.here(c.fullName), "instant", nil) : nil
            }, act: { c in
                await aside(true)
                let o = await Result { try await hands(c, how, pid) }
                await aside(false)
                return (try o.get(), "instant", nil)
            }, never: { (Hands.keepsChanging($0), "instant", nil) })
        case .media, .power, nil: break
        }
        // "open X" checked only the app it would open. Before pressing anything here, this app has to be allowed too.
        if let no = Policy.refusal(pid) { return (.failed(no), "", nil) }
        if let c = Language.exact(step, in: controls) { return await act(c, step: step, pid: pid, how: "exact name") }
        let menus = Screen.menus(pid)
        if let c = Language.exact(step, in: menus) { return await act(c, step: step, pid: pid, how: "menu command") }
        let own = appName(pid) + " > "
        let named = Language.named(in: menus.filter { !$0.label.hasPrefix(own) }, for: step, beside: controls)
        // "Press Person 900" names it, so look for that first. "New email" may be a row's name too, but seldom is: the model goes first.
        let mayBeARow = Language.mayBeAName(step), rowFirst = mayBeARow && (Language.onlyAPress(step) || problem() != nil)
        if rowFirst, let c = further(step, &left) { return await act(c, step: step, pid: pid, how: "exact name, further along the list") }
        if let key = digitKey(step, pid, controls) {
            if dryRun { return (yours(Step.keys(key)), "instant", nil) }
            if Agent.mustAsk(keys: key, pid), !(await confirm(.init(Step.keys(key), app: appName(pid), frame: .zero, risky: false))) { return (.failed("Cancelled."), "instant", nil) }
            return (await Hands.pressKeys(key, pid: pid), "instant", nil)
        }
        // The AI the person chose reads the whole screen and takes several steps, so it goes on from here.
        if canHandOver { stuck = true; return (.failed(Said("I can't see anything in \(self.appName(pid)) that does that.").then(left.whenNotFound)), "", nil) }
        var seen = Pictured(blank: isBlank(pid, controls))
        let wordsFirst = seen.blank || problem() != nil
        if wordsFirst, let hits = await words(step, &seen, pid) { return hits.count > 1 ? several(hits) : await act(hits[0], step: step, pid: pid, how: "word in a picture") }
        if Task.isCancelled { return (.stopped, "", nil) }
        if problem() != nil, let c = await nearest(step, pid, controls, menus.filter { !$0.label.hasPrefix(own) }) { return await act(c, step: step, pid: pid, how: "closest name") }
        if let p = problem() { needsAI = true; if !canHandOver, let o = await inPicked(step, pid) { return (o, "words in a picture", nil) }; return (.failed(Said("I can only follow exact words right now. Use the exact name of a button or menu, like “press Send”. \(p.words)").then(hint(step, seen, pid))), "", nil) }
        /// What they named may be in the part that wasn't read. Then the model's pick is only a guess, so ask before pressing it.
        let counts = Language.counts(in: controls, for: step)
        func settle(_ found: Control, _ how: String) async -> (Outcome, String, pid_t?) {
            let c = Language.wayTo(found, in: controls) ?? found
            if Language.strays(c, from: step, counts: counts, named: named + [found]) { return await act(c, step: step, pid: pid, how: how, guess: true) }
            if mayBeARow, !rowFirst, Language.exact(step, in: [c]) == nil {
                // "New Message" is a command, so it answers "new email". "Geneva invoice" is another thing than "Zurich invoice", which may be further down.
                let isAThing = ["Row", "Cell", "Item", "Link", "Text", "Image"].contains(c.role)
                if !isAThing, Language.sharesAWord(c.leaf, step) || Language.sharesAWord(found.leaf, step) { return await act(c, step: step, pid: pid, how: how) }
                if let row = further(step, &left) { return await act(row, step: step, pid: pid, how: "exact name, further along the list") }
            }
            return await act(c, step: step, pid: pid, how: how, guess: mayBeARow && left.mayHide && Language.exact(step, in: [c]) == nil)
        }
        do {
            if let c = try await choose(step, controls + named, false) { return await settle(c, c.isMenu ? "on-device model, menu" : "on-device model") }
            if !dryRun, let c = try await lookFurther(step, pid: pid, known: controls) { return await settle(c, "scrolled to find it") }
            // About, Hide and Services are never what a vague request means.
            if let c = try await choose(step, menus.filter { !$0.label.hasPrefix(own) }, false) { return await settle(c, "on-device model, menu") }
            if mayBeARow, !rowFirst, let c = further(step, &left) { return await act(c, step: step, pid: pid, how: "exact name, further along the list") }
            // "Open the attachments" may still mean "2 attachments" in a row. Pressing a count seldom does what was asked, so ask first.
            if !counts.isEmpty, let c = try await choose(step, counts, true) { return await act(c, step: step, pid: pid, how: "on-device model", guess: true) }
            // The app has nothing for it, so last of all the words in a picture of its window.
            if !wordsFirst, let hits = await words(step, &seen, pid) { return hits.count > 1 ? several(hits) : await act(hits[0], step: step, pid: pid, how: "word in a picture") }
            if !seen.all.isEmpty, let c = try await choose(step, seen.all, false) { return await act(c, step: step, pid: pid, how: "on-device model, word in a picture", guess: true) }
        } catch is CancellationError { return (.stopped, "", nil) }
        catch { return (.failed("The on-device model couldn't answer: \(error.localizedDescription)"), "", nil) }
        if Task.isCancelled { return (.stopped, "", nil) }
        if !canHandOver, let o = await inPicked(step, pid) { return (o, "words in a picture", nil) }
        return (.failed(Said("I can't see anything in \(self.appName(pid)) that does that.").then(left.whenNotFound).then(hint(step, seen, pid))), "on-device model", nil)
    }

    /// With no AI to ask: what is clearly the closest by its name, also further along in the window.
    private func nearest(_ name: String, _ pid: pid_t, _ controls: [Control], _ menus: [Control]) async -> Control? {
        if let c = Language.closest(name, in: controls) ?? Language.closest(name, in: menus) { return c }
        return dryRun || region != nil ? nil : try? await lookFurther(name, pid: pid, known: controls, byName: true)
    }

    /// The thing a name stands for, and whether that is only a guess. Otherwise what to say.
    private func seek(_ target: String, _ controls: [Control], _ left: inout Screen.Left, _ pid: pid_t) async -> (Control?, guess: Bool, Outcome?) {
        if let c = Language.exact(target, in: controls) ?? further(target, &left) { return (c, false, nil) }
        if canHandOver { stuck = true; return (nil, false, .failed(Said("I can't see \(target) in \(self.appName(pid)).").then(left.whenNotFound))) }
        var seen = Pictured(blank: isBlank(pid, controls)), found: Control?, guess = false
        let model = problem() == nil, wordsFirst = seen.blank || !model
        if wordsFirst, let hits = await words(target, &seen, pid) { if hits.count > 1 { return (nil, false, several(hits).0) }; found = hits[0] }
        // What they named may be in the part that wasn't read, so this may be something else. A double-click opens it.
        if found == nil, model { found = try? await choose(target, controls, false); guess = left.mayHide }
        if found == nil, !wordsFirst, let hits = await words(target, &seen, pid) { if hits.count > 1 { return (nil, false, several(hits).0) }; found = hits[0] }
        if found == nil, model, !seen.all.isEmpty { found = try? await choose(target, seen.all, false) }
        if found == nil, !model { found = await nearest(target, pid, controls, []) }
        if Task.isCancelled { return (nil, false, .stopped) }
        return (found, guess, found == nil ? .failed(Said("I can't see \(target) in \(self.appName(pid)).").then(left.whenNotFound).then(hint(target, seen, pid))) : nil)
    }

    // MARK: a check

    /// How long `expect` looks before it gives up.
    var patience = Duration.seconds(30)
    /// The words in an app's window, or nil if LordMouse may not read them. Tests put their own here.
    var shown: (_ pid: pid_t) async -> String? = { pid in
        guard let text = Policy.words(pid, limit: 30_000) else { return nil }
        return text + "\n" + (await Screen.settled(pid)).controls.map(\.leaf).joined(separator: "\n")
    }

    /// Looks until the words are in the window. No AI: they are there or they aren't. What comes after this step waits for it, and stays undone without them.
    private func expect(_ words: String, pid: pid_t) async -> (Outcome, String, pid_t?) {
        if dryRun { return (yours(Step.look(for: words)), "instant", nil) }
        onStep(Said("Looking for “\(words)”…"), false)
        let clock = ContinuousClock(), end = clock.now + patience
        var picture = clock.now
        while true {
            await Hold.shared.wait()
            if Task.isCancelled { return (.stopped, "", nil) }
            guard let text = await shown(pid) else { return (.failed(Policy.refusal(pid) ?? Said("LordMouse isn't allowed to read \(self.appName(pid)) yet.")), "", nil) }
            if Language.says(text, words) { return (.worked("“\(words)” is there."), "instant", nil) }
            // An app that names next to nothing: its words are only in the picture. That takes longer, so not every time.
            if sees, clock.now >= picture, text.filter({ !$0.isWhitespace }).count < 200 {
                var seen = Pictured(blank: true)
                if await self.words(words, &seen, pid) != nil || Language.says(seen.all.map(\.leaf).joined(separator: "\n"), words) { return (.worked("“\(words)” is there."), "words in a picture", nil) }
                picture = clock.now + .seconds(4)
            }
            if clock.now >= end { return (.failed("I looked for “\(words)” in \(self.appName(pid)) and it didn’t come up."), "instant", nil) }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    // MARK: words in a picture

    /// What was read in a picture of the window during one step. The picture itself is gone by then.
    struct Pictured {
        /// The app names next to nothing in its window.
        var blank: Bool
        var all: [Control] = []
        /// Why nothing could be read.
        var note: Said?
    }
    private func isBlank(_ pid: pid_t, _ controls: [Control]) -> Bool { Sight.isBlank(controls, window: Screen.window(pid).map { Screen.node($0).frame } ?? .zero) }

    /// Everything in the window that is written exactly like this, or nil.
    private func words(_ name: String, _ seen: inout Pictured, _ pid: pid_t) async -> [Control]? {
        guard sees else { return nil }
        if let no = Eyes.withheld(pid) { seen.note = no; return nil }
        onStep(Said("Reading the words in \(self.appName(pid))…"), false)
        let slow = Task { [onStep] in try await Task.sleep(for: .seconds(3)); onStep(Said("Getting ready to read pictures. The first time can take up to a minute…"), false) }
        defer { slow.cancel() }
        guard let look = await Eyes.look(pid) else { seen.note = Said("I couldn't take a picture of that window."); return nil }
        var readings: [[Sight.Word]] = []
        for s in Sight.scripts(for: name) {
            do {
                let found = try await Sight.read(look, s).filter { w in region.map { w.frame.intersects($0) } ?? true }
                let hits = Sight.find(name, in: found)
                if !hits.isEmpty { return hits.map { Sight.control($0, window: look.frame) } }
                readings.append(found)
            } catch is CancellationError { return nil }
            catch { seen.note = (error as? any Telling)?.said }
        }
        seen.all = Screen.nameOnce(Sight.merged(readings).map { Sight.control($0, window: look.frame) })
        return nil
    }

    /// The same word in more than one place: the person picks, never LordMouse.
    private func several(_ hits: [Control]) -> (Outcome, String, pid_t?) {
        numbered = Array(hits.prefix(99))
        onNumbers(numbered)
        return (.failed("“\(hits[0].label)” is there \(hits.count) times, so I numbered them. Say or type a number, like “number 2”."), "words in a picture", nil)
    }

    /// After "I can't see that": why there is no picture, or that one would help.
    private func hint(_ name: String, _ seen: Pictured, _ pid: pid_t) -> Said? {
        if let note = seen.note { return note }
        guard seen.blank, sees || Screen.window(pid) != nil else { return nil }
        return Self.hint(name, sees: sees, wanted: Preferences.readsWords)
    }
    static func hint(_ name: String, sees: Bool, wanted: Bool) -> Said? {
        if sees { return Sight.cantRead(name) }
        return wanted ? Said("macOS needs your OK first: turn on LordMouse under Screen & System Audio Recording in System Settings.")
            : Said("This app doesn't name what is in its window. Turn on “Read words in pictures” in Settings > AI, and LordMouse can read them on this Mac.")
    }

    /// The exact name of something in the rows of a long list that weren't read, because they are out of view.
    /// That takes seconds, so the person's AI goes on right away instead when there is one.
    func further(_ name: String, _ left: inout Screen.Left) -> Control? {
        guard !left.unread.isEmpty, region == nil, !canHandOver else { return nil }
        return Screen.further(name, &left)
    }

    /// Long lists often load only what is in view. Scroll, look again, and put things back if it isn't there.
    func lookFurther(_ step: String, pid: pid_t, known: [Control], byName: Bool = false) async throws -> Control? {
        var seen = Set(known.map(\.label))
        for (bar, start) in Hands.scrollBars(pid).prefix(2) {
            for spot in [0.0, 0.35, 0.7, 1.0] where abs(spot - start) > 0.05 {
                try Task.checkCancellation()
                Hands.setBar(bar, spot)
                try? await Task.sleep(for: .milliseconds(120))
                let fresh = Screen.controls(pid).filter { seen.insert($0.label).inserted }
                if fresh.isEmpty { continue }
                if let c = Language.exact(step, in: fresh) { return c }
                if byName { if let c = Language.closest(step, in: fresh) { return c }; continue }
                if let c = try await brain.choose(step, from: fresh) { return c }
            }
            Hands.setBar(bar, start)
        }
        return nil
    }

    /// The choice alone, without acting. Used by the benchmark.
    public func pick(_ step: String, from controls: [Control], menus: [Control] = []) async throws -> Control? {
        if let c = Language.exact(step, in: controls) ?? Language.exact(step, in: menus) { return c }
        if let c = try await brain.choose(step, from: controls + Language.named(in: menus, for: step, beside: controls)) { return c }
        return menus.isEmpty ? nil : try await brain.choose(step, from: menus)
    }

    /// What is in a browser's address bar: see `Agent.bar`. Tests put another here.
    var inBar: (Control?, pid_t) -> String? = { Agent.bar($0, $1) }
    /// Websites the person said yes to in this request, so Return doesn't ask about one again.
    private var agreed = Set<String>()
    private func strange(_ text: String, _ pid: pid_t) -> URL? { Agent.strange(text, pid).flatMap { agreed.contains(Agent.plain($0)) ? nil : $0 } }
    private static let password = Outcome.failed("That's a password field. Please type it yourself.")
    /// Another AI may not know, or not say, what it would paste, so the person sees that first. Never into a password field: whoever asks looks
    /// at the cursor once more before the step itself, as it may have moved meanwhile.
    private func askToPaste(_ pastes: Bool, _ step: Said, _ pid: pid_t, _ frame: CGRect = .zero, no: Said) async -> (no: Outcome?, asked: Bool) {
        guard pastes else { return (nil, false) }
        if Agent.cursorInPassword(pid) { return (Self.password, false) }
        // In Guide Mode nothing is pasted, so nobody needs to look at what was copied.
        guard !dryRun else { return (nil, false) }
        let held = clipboard.held()
        // "Paste and Go" opens an address at once.
        let site: URL? = if case .words(let t) = held.what, inBar(nil, pid) != nil { strange(t, pid) } else { nil }
        guard Pasting.mustAsk(held, theirs: false) || site != nil else { return (nil, false) }
        guard await confirm(Pasting.question(held, step, app: appName(pid), frame: frame)), clipboard.count() == held.count else { return (.failed(no), true) }
        if let site { agreed.insert(Agent.plain(site)) }
        return (nil, true)
    }

    /// `guess`: it may not be what they named, so it asks first.
    func act(_ c: Control, step: String, pid: pid_t, how: String, guess: Bool = false) async -> (Outcome, String, pid_t?) {
        var c = c
        if c.isField || ((Language.norm(c.label).hasPrefix("search") || Words.named(c.label, \.searchBox)) && Language.searches(step)) {
            let search = !c.isField
            if search, let f = Screen.controls(pid).first(where: { $0.role == "SearchField" }) { c = f }
            if c.isField, let words = try? await brain.words(for: c.label, in: step) { return await fill(c, words, pid: pid, submit: search || c.role == "SearchField", how: how) }
        }
        if !c.enabled { return (.failed("\(c.named) is greyed out in \(self.appName(pid)) right now."), how, nil) }
        // "Turn on" a switch that is already on does nothing, rather than turning it off.
        if ["CheckBox", "Switch"].contains(c.role) {
            let turn = Language.turns(step), on = turn == true, off = turn == false
            if (on && c.value == "1") || (off && c.value == "0") { return (on ? .worked("\(c.named) is already on.") : .worked("\(c.named) is already off."), how, nil) }
        }
        return await Hands.asNamed(c, rules: { c, was in
            if let no = Policy.forbidden(c) { return (.failed(no), how, nil) }
            let why = Risk.reason(c, request: step, written: Agent.cursorHasWords(pid)), unnamed = was != nil && c.label.hasPrefix(Screen.noName)
            let pastes = !fromPerson && !c.isField && Live.pastes(c), ask = await askToPaste(pastes, Step.press(c), pid, c.frame, no: Said("Cancelled. Nothing was pressed."))
            if let no = ask.no { return (no, how, nil) }
            if guess || unnamed || (Policy.mustAsk(why, c) && !(ask.asked && why == nil)) {
                if !(await confirm(.init(Step.press(c, off: why == "turn off"), app: appName(pid), frame: c.frame, detail: Hands.detail(c, was), risky: why != nil || unnamed || c.seen != nil))) { return (.failed("Cancelled. Nothing was pressed."), how, nil) }
            }
            if pastes, Agent.cursorInPassword(pid) { return (Self.password, how, nil) }
            onTarget(c.frame)
            return dryRun ? (.here(c.fullName), how, nil) : nil
        }, act: { c in
            // A click by position needs the panel out of its way.
            if c.seen != nil { await aside(true) }
            let o = await Result { try await hands(c, "press", pid) }
            if c.seen != nil { await aside(false) }
            return (try o.get(), how, nil)
        }, never: { (Hands.keepsChanging($0), how, nil) })
    }

    func enter(_ text: String, field: String?, step: String, pid: pid_t, controls: [Control]) async -> (Outcome, String, pid_t?) {
        let fields = controls.filter(\.isField)
        if let field {
            if let f = Language.exact(field, in: fields) { return await fill(f, text, pid: pid, how: "exact name") }
            if Language.saysBox(step), Brain.problem == nil, let f = try? await brain.choose("the \(field) field", from: fields) { return await fill(f, text, pid: pid, how: "on-device model") }
            let all = Language.everythingTyped(step) ?? text
            return await enter(spoken ? Language.spokenText(all, in: step) : all, field: nil, step: step, pid: pid, controls: controls)
        }
        if let e = Screen.element(Screen.application(pid), "AXFocusedUIElement") {
            let n = Screen.node(e)
            if ["AXTextField", "AXTextArea", "AXComboBox"].contains(n.role) {
                let name = Screen.name(n)
                return await fill(Control(ref: e, role: String(n.role.dropFirst(2)), label: name.isEmpty ? Screen.textBox : name, frame: n.frame, secure: n.subrole == "AXSecureTextField"), text, pid: pid, how: "cursor")
            }
        }
        let areas = fields.filter { $0.role == "TextArea" }
        if let only = areas.count == 1 ? areas[0] : (fields.count == 1 ? fields[0] : nil) { return await fill(only, text, pid: pid, how: "only text box") }
        guard let one = fields.first?.label else { return (.failed("There's nowhere to type in \(self.appName(pid))."), "", nil) }
        return (.failed("Which box? Say “type … into \(one)”, for example."), "", nil)
    }

    func fill(_ f: Control, _ text: String, pid: pid_t, submit: Bool = false, how: String) async -> (Outcome, String, pid_t?) {
        // The person said these words, unless another AI or an unchecked link wrote the request.
        // At "Before paying or sending" it asks about a website's address where that would open it.
        let text = Typing.clean(text), site = !fromPerson && inBar(f, pid) != nil ? strange(text, pid) : nil, unchecked = !fromPerson && (!Policy.goesAhead || site != nil)
        let returns = Typing.pressesReturn(text, box: f.label, pid: pid)
        if unchecked || Policy.mustAsk(nil) || (returns && Policy.mustAsk("send")), !dryRun, !(await confirm(.init(submit || returns ? Said("Type in \(f.named) and press Return") : Said("Type in \(f.named)"), app: appName(pid), frame: f.frame, detail: text, risky: unchecked || returns))) { return (.failed("Cancelled. Nothing was typed."), how, nil) }
        if let site, !dryRun { agreed.insert(Agent.plain(site)) }
        onTarget(f.frame)
        if dryRun { return (yours(Said("Type “\(text)” in \(f.named)")), how, nil) }
        return (await Hands.type(text, into: f, pid: pid, submit: submit), how, nil)
    }

    func appName(_ pid: pid_t) -> String { Agent.name(pid) }
    /// Guide Mode: the step is the person's to take.
    private func yours(_ step: Said) -> Outcome { .worked("Your turn: \(step.words).") }
}
