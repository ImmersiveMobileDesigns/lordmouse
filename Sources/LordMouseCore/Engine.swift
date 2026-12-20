import AppKit

public struct Report: Sendable {
    public var steps: [(request: String, outcome: Outcome, how: String, ms: Int)] = []
    public var ok: Bool { !steps.isEmpty && steps.allSatisfy { $0.outcome.ok } }
}

/// Request in, verified actions out: understand, find the control, ask if it matters, act, check.
public final class Engine: @unchecked Sendable {
    public struct Question: Sendable {
        public let action: String; public let app: String; public let frame: CGRect
        /// The exact words that would be typed or sent, shown in full so nothing hides in them.
        public let detail: String?
        /// False when it only asks because the person wants to approve every step.
        public let risky: Bool
        public init(action: String, app: String, frame: CGRect, detail: String? = nil, risky: Bool = true) {
            self.action = action; self.app = app; self.frame = frame; self.detail = detail; self.risky = risky
        }
    }
    /// Called before anything that is hard to undo. Return false to cancel.
    public var confirm: @Sendable (Question) async -> Bool = { _ in false }
    public var onStep: @Sendable (String) -> Void = { _ in }
    public var onTarget: @Sendable (CGRect) -> Void = { _ in }
    public var dryRun = false
    /// Controls showing a number on screen, after "show numbers". Number 1 is the first.
    public var numbered: [Control] = []
    public var onNumbers: @Sendable ([Control]) -> Void = { _ in }
    /// Only controls inside this part of the screen, when the person picked an area.
    public var region: CGRect?
    /// "tell me when …": the app watches in the background.
    public var onWatch: @Sendable (String, pid_t) -> Void = { _, _ in }
    public var onRecall: @Sendable (String) -> Void = { _ in }
    let brain = Brain()
    private var apps: [String: URL] = [:]
    private var look: (pid: pid_t, task: Task<[Control], Never>)?

    public init() { apps = Finder_.installed() }

    /// Starts reading the screen while the user is still talking, so the answer feels immediate.
    public func prepare(pid: pid_t) {
        Screen.wake(pid)
        look = (pid, Task.detached(priority: .userInitiated) { await Screen.settled(pid) })
        brain.warmUp()
    }

    public func controlNames() async -> [String] { (await look?.task.value ?? []).map(\.leaf) }

    /// True when every step is a plain command or names something on screen exactly, so no AI is needed.
    /// With a cloud AI chosen, these still run here, in a fraction of a second.
    public func handlesAlone(_ request: String, pid: pid_t) async -> Bool {
        let steps = Language.steps(request)
        guard !steps.isEmpty, !Language.isQuestion(request) else { return false }
        let controls = look?.pid == pid ? await look!.task.value : await Screen.settled(pid)
        return steps.allSatisfy { s in
            if let i = Language.instant(s) {
                if case .type = i { return false }            // "type ..." needs to know which field
                if case .set = i { return false }
                if case .click(let t, _) = i { return Language.exact(t, in: controls) != nil }
                return true
            }
            return Language.exact(s, in: controls) != nil
        }
    }

    public func run(_ request: String, pid start: pid_t) async -> Report {
        var report = Report(), pid = start
        for (i, step) in Language.steps(request).enumerated() {
            if Task.isCancelled { report.steps.append((step, .failed("Stopped."), "", 0)); break }
            if i > 0 { await Policy.beat() } else { await Hold.shared.wait() }
            onStep(step)
            let t = Date()
            let fresh = i > 0 || look?.pid != pid
            var controls = fresh ? await Screen.settled(pid) : await look!.task.value
            if let region { controls = controls.filter { $0.frame.intersects(region) } }
            let (outcome, how, newPid) = await perform(step, pid: pid, controls: controls)
            report.steps.append((step, outcome, how, Int(Date().timeIntervalSince(t) * 1000)))
            if let newPid { pid = newPid; Screen.wake(pid) }
            if case .failed = outcome { break }          // never carry on past a failure
        }
        look = nil
        return report
    }

    func perform(_ step: String, pid: pid_t, controls: [Control]) async -> (Outcome, String, pid_t?) {
        let instant = Language.instant(step)
        if instant == nil, Language.isQuestion(step) {
            if let p = Brain.problem { return (.failed("I can only answer questions with Apple Intelligence on. \(p)"), "", nil) }
            let text = Screen.text(pid, limit: 6000)
            if text.isEmpty { return (.failed(Screen.blocked(pid) ? "LordMouse isn't allowed to read \(appName(pid)) yet." : "I can't read any text in \(appName(pid))."), "", nil) }
            do { return (.answer(try await brain.answer(step, app: appName(pid), text: text)), "on-device model", nil) }
            catch is CancellationError { return (.failed("Stopped."), "", nil) }
            catch { return (.failed("The on-device model couldn't answer: \(error.localizedDescription)"), "", nil) }
        }
        if case .open(let what) = instant, let t = Finder_.resolve(what, apps: apps) {
            if let no = Policy.refusal(t) { return (.failed(no), "", nil) }
        } else if let no = Policy.refusal(pid) { return (.failed(no), "", nil) }
        if controls.isEmpty, Screen.blocked(pid) {
            if case .open = instant {} else {
                return (.failed("LordMouse isn't allowed to control \(appName(pid)) yet. Add it in System Settings > Privacy & Security > System & App Protection Override."), "", nil)
            }
        }
        switch instant {
        case .scroll(let d): return (dryRun ? .worked("Would scroll \(d.rawValue)") : await Hands.scroll(d, pid: pid), "instant", nil)
        case .key(let k):
            if Policy.isForbidden(keys: k) { return (.failed("LordMouse never locks the screen, logs out or force-quits apps. Do that yourself if you mean it."), "instant", nil) }
            if Policy.mustAsk(keys: k, inSearchField: Agent.cursorInSearch(pid)), !(await confirm(.init(action: "Press \(k)", app: appName(pid), frame: .zero))) { return (.failed("Cancelled."), "instant", nil) }
            return (dryRun ? .worked("Would press \(k)") : await Hands.pressKeys(k, pid: pid), "instant", nil)
        case .open(let what):
            if Language.exact(step, in: controls) == nil, let t = Finder_.resolve(what, apps: apps) {
                if dryRun { return (.worked("Would open \(what)"), "instant", nil) }
                if Policy.mustAsk(nil), !(await confirm(.init(action: "Open \(what)", app: appName(pid), frame: .zero, risky: false))) { return (.failed("Cancelled."), "instant", nil) }
                let (o, p) = await Finder_.open(t)
                return (o, "instant", p)
            }
        case .type(let text, let field): return await enter(text, field: field, step: step, pid: pid, controls: controls)
        case .set(let field, let text):
            if let f = Language.exact(field, in: controls.filter(\.isField)) { return await fill(f, text, pid: pid, how: "exact name") }
        case .search(let text):
            let boxes = controls.filter { $0.role == "SearchField" || ($0.isField && Language.norm($0.label).contains("search")) }
            // The page's own search box first; the address bar only when there is nothing else.
            if let f = boxes.first(where: { !Language.norm($0.label).contains("address") }) ?? boxes.first { return await fill(f, text, pid: pid, submit: true, how: "search field") }
        case .screenshot:
            return (dryRun ? .worked("Would copy a picture of the window") : await Eyes.toClipboard(pid), "instant", nil)
        case .showNumbers:
            numbered = Array(controls.filter { $0.visible && $0.frame.width > 1 && $0.frame.height > 1 }.prefix(99))
            onNumbers(numbered)
            return numbered.isEmpty ? (.failed("I can't see anything to number in \(appName(pid))."), "instant", nil)
                                    : (.worked("Numbered \(numbered.count) things. Say or type a number, like “number 3”."), "instant", nil)
        case .hideNumbers:
            numbered = []; onNumbers([])
            return (.worked("Numbers hidden."), "instant", nil)
        case .number(let k):
            guard !numbered.isEmpty else { return (.failed("Say “show numbers” first, then pick one."), "instant", nil) }
            guard (1...numbered.count).contains(k) else { return (.failed("Pick a number from 1 to \(numbered.count)."), "instant", nil) }
            let c = numbered[k - 1]
            numbered = []; onNumbers([])
            return await act(c, step: step, pid: pid, how: "number")
        case .recall(let q):
            guard Recall.on else { return (.failed("Screen memory is off. Turn it on in Settings > Memory."), "instant", nil) }
            onRecall(q)
            return (.worked("Searching screen memory for “\(q)”."), "instant", nil)
        case .watch(let what):
            onWatch(what, pid)
            return (.worked("I’ll watch \(appName(pid)) and tell you when \(what)."), "instant", nil)
        case .remember(let t, let here):
            Memory.remember(t, in: here ? pid : nil)
            return (.worked("I’ll remember that" + (here ? " in \(appName(pid))." : ".") + " See it in Settings > Memory."), "instant", nil)
        case .forgetAll:
            guard await confirm(.init(action: "Forget everything you asked LordMouse to remember", app: "LordMouse", frame: .zero, risky: false)) else { return (.failed("Cancelled. I still remember."), "instant", nil) }
            Memory.reset()
            return (.worked("Done. I’ve forgotten everything you asked me to remember."), "instant", nil)
        case .click(let target, let how):
            var found = Language.exact(target, in: controls)
            if found == nil, Brain.problem == nil { found = try? await brain.choose(target, from: controls) }
            guard let c = found else { return (.failed("I can't see \(target) in \(appName(pid))."), "", nil) }
            if let no = Policy.forbidden(c) { return (.failed(no), "instant", nil) }
            let why = Risk.reason(c, request: step)
            if Policy.mustAsk(why), !(await confirm(.init(action: (how == "right" ? "Right-click " : "Double-click ") + c.label, app: appName(pid), frame: c.frame, risky: why != nil))) { return (.failed("Cancelled. Nothing was clicked."), "", nil) }
            onTarget(c.frame)
            if dryRun { return (.worked("It's here: \(c.label). Guide Mode clicked nothing."), "instant", nil) }
            return (how == "right" ? await Hands.rightClick(c, pid: pid) : await Hands.doubleClick(c, pid: pid), "instant", nil)
        case nil: break
        }
        // "open X" checked only the app it would open. Before pressing anything here, this app has to be allowed too.
        if let no = Policy.refusal(pid) { return (.failed(no), "", nil) }
        if let c = Language.exact(step, in: controls) { return await act(c, step: step, pid: pid, how: "exact name") }
        let menus = Screen.menus(pid)
        if let c = Language.exact(step, in: menus) { return await act(c, step: step, pid: pid, how: "menu command") }
        if let p = Brain.problem { return (.failed("I can only do exact commands right now. \(p)"), "", nil) }
        do {
            if let c = try await brain.choose(step, from: controls) { return await act(c, step: step, pid: pid, how: "on-device model") }
            if !dryRun, let c = try await lookFurther(step, pid: pid, known: controls) { return await act(c, step: step, pid: pid, how: "scrolled to find it") }
            // About, Hide and Services are never what a vague request means.
            let own = appName(pid) + " > "
            if let c = try await brain.choose(step, from: menus.filter { !$0.label.hasPrefix(own) }) { return await act(c, step: step, pid: pid, how: "on-device model, menu") }
        } catch is CancellationError { return (.failed("Stopped."), "", nil) }
        catch { return (.failed("The on-device model couldn't answer: \(error.localizedDescription)"), "", nil) }
        return (.failed("I can't see anything in \(appName(pid)) that does that."), "on-device model", nil)
    }

    /// Long lists often load only what is in view. Scroll, look again, and put things back if it isn't there.
    func lookFurther(_ step: String, pid: pid_t, known: [Control]) async throws -> Control? {
        var seen = Set(known.map(\.label))
        for (bar, start) in Hands.scrollBars(pid).prefix(2) {
            for spot in [0.0, 0.35, 0.7, 1.0] where abs(spot - start) > 0.05 {
                try Task.checkCancellation()
                Hands.setBar(bar, spot)
                try? await Task.sleep(for: .milliseconds(120))
                let fresh = Screen.controls(pid).filter { seen.insert($0.label).inserted }
                if fresh.isEmpty { continue }
                if let c = Language.exact(step, in: fresh) { return c }
                if let c = try await brain.choose(step, from: fresh) { return c }
            }
            Hands.setBar(bar, start)
        }
        return nil
    }

    /// The choice alone, without acting. Used by the benchmark.
    public func pick(_ step: String, from controls: [Control]) async throws -> Control? {
        if let c = Language.exact(step, in: controls) { return c }
        return try await brain.choose(step, from: controls)
    }

    func act(_ c: Control, step: String, pid: pid_t, how: String) async -> (Outcome, String, pid_t?) {
        var c = c
        if c.isField || (Language.norm(c.label).hasPrefix("search") && step.range(of: #"\b(?:search|find|look)\b"#, options: [.regularExpression, .caseInsensitive]) != nil) {
            let search = !c.isField
            if search, let f = Screen.controls(pid).first(where: { $0.role == "SearchField" }) { c = f }
            if c.isField, let words = try? await brain.words(for: c.label, in: step) { return await fill(c, words, pid: pid, submit: search || c.role == "SearchField", how: how) }
        }
        if !c.enabled { return (.failed("\(c.leaf) is greyed out in \(appName(pid)) right now."), how, nil) }
        if let no = Policy.forbidden(c) { return (.failed(no), how, nil) }
        let why = Risk.reason(c, request: step)
        if Policy.mustAsk(why) {
            if !(await confirm(.init(action: (why == "turn off" ? "Turn off " : c.isMenu ? "Choose " : "Press ") + c.label, app: appName(pid), frame: c.frame, risky: why != nil))) { return (.failed("Cancelled. Nothing was pressed."), how, nil) }
        }
        onTarget(c.frame)
        if dryRun { return (.worked("It's here: \(c.label). Guide Mode pressed nothing."), how, nil) }
        return (await Hands.press(c, pid: pid), how, nil)
    }

    func enter(_ text: String, field: String?, step: String, pid: pid_t, controls: [Control]) async -> (Outcome, String, pid_t?) {
        let fields = controls.filter(\.isField)
        if let field {
            if let f = Language.exact(field, in: fields) { return await fill(f, text, pid: pid, how: "exact name") }
            if Brain.problem == nil, let f = try? await brain.choose("the \(field) field", from: fields) { return await fill(f, text, pid: pid, how: "on-device model") }
            return await enter(text + " in " + field, field: nil, step: step, pid: pid, controls: controls)
        }
        if let e = Screen.element(Screen.application(pid), "AXFocusedUIElement") {
            let n = Screen.node(e)
            if ["AXTextField", "AXTextArea", "AXComboBox"].contains(n.role) {
                let name = Screen.name(n)
                return await fill(Control(ref: e, role: String(n.role.dropFirst(2)), label: name.isEmpty ? "the text box" : name, frame: n.frame, secure: n.subrole == "AXSecureTextField"), text, pid: pid, how: "cursor")
            }
        }
        let areas = fields.filter { $0.role == "TextArea" }
        if let only = areas.count == 1 ? areas[0] : (fields.count == 1 ? fields[0] : nil) { return await fill(only, text, pid: pid, how: "only text box") }
        return (.failed(fields.isEmpty ? "There's nowhere to type in \(appName(pid))." : "Which box? Say “type … into \(fields[0].label)”, for example."), "", nil)
    }

    func fill(_ f: Control, _ text: String, pid: pid_t, submit: Bool = false, how: String) async -> (Outcome, String, pid_t?) {
        if Policy.mustAsk(nil), !dryRun, !(await confirm(.init(action: "Type in \(f.leaf)" + (submit ? " and press Return" : ""), app: appName(pid), frame: f.frame, detail: text, risky: false))) { return (.failed("Cancelled. Nothing was typed."), how, nil) }
        onTarget(f.frame)
        if dryRun { return (.worked("I'd type “\(text)” here, in \(f.label). Guide Mode typed nothing."), how, nil) }
        return (await Hands.type(text, into: f, pid: pid, submit: submit), how, nil)
    }

    func appName(_ pid: pid_t) -> String { NSRunningApplication(processIdentifier: pid)?.localizedName ?? "this app" }
}
