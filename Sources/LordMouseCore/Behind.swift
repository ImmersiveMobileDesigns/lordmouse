import AppKit
import ApplicationServices

/// Working in one app while the person uses another. Off unless they turn it on, or ask for it in a request.
///
/// Most steps need no front on a Mac: pressing a button, a menu command and filling in a box go through the app's own accessibility
/// actions. What does need it, like a click by position, a drag, a shortcut or typing in a web page, asks the person first, waits
/// until their hands are still, brings the app to the front for that one step, and gives the front back.
public enum Behind {
    // MARK: asking for it

    /// Takes "in the background, …" off a request, and says whether it was there. Only at the start, where it can't be anything
    /// else: "put the picture in the background" is about a picture.
    public static func asked(_ request: String) -> (request: String, asked: Bool) {
        for l in lead { if let g = Language.groups(request, l) { return (g[0].trimmingCharacters(in: .whitespaces), true) } }
        return (request, false)
    }
    private static let lead = [
        // With a comma after it, as it is said, or before a word that only a request goes on with.
        #"^\s*(?:please\s+)?(?:in the background|behind my other windows|while i (?:keep working|carry on working|work on something else|do something else|use another app))\s*[,:;]\s*(?:please\s+)?(\S.*)$"#,
        #"^\s*(?:please\s+)?in the background\s+((?:press|click|open|type|write|scroll|search|select|choose|turn|add|export|save|copy|send|find|check|fill|go|switch)\b.*)$"#,
        #"^\s*(?:im hintergrund|en segundo plano|en arri[èe]re-plan|in background|in secondo piano|op de achtergrond|em segundo plano|बैकग्राउंड में)\s*[,:;]\s*(\S.*)$"#,
        // These words are only used for programs, never for what is behind something in a picture.
        #"^\s*(?:バックグラウンドで|백그라운드에서|在后台|后台)\s*[,:;、，：]?\s*(\S.*)$"#]

    /// How a request is done: its words, and whether it stays behind the person's own windows. `goesOn`: it answers a question of the
    /// last one, which was done that way.
    public static func plan(_ request: String, goesOn: Bool = false) -> (request: String, behind: Bool) {
        let (rest, wanted) = asked(request), behind = wanted || (goesOn && last) || (Preferences.behind && !isToSee(rest))
        lock.withLock { state.last = behind }
        return (rest, behind)
    }
    static var last: Bool { lock.withLock { state.last } }
    /// "Open Notes" or "switch window" and nothing more: the person wants to see that, so it comes to the front as ever.
    static func isToSee(_ request: String) -> Bool {
        let steps = Language.steps(request)
        guard steps.count == 1, let one = steps.first else { return false }
        if case .open? = Language.instant(one) { return true }
        return Quick.find(one) != nil || Quick.named(one) != nil
    }

    /// What the AI is told on top of its rules, while this is on.
    static let note = "\n(The user may be using another app meanwhile. LordMouse then works in this window behind theirs, without the pointer or the keyboard. press, type into a field by its number, scroll, menus and copy work like that. In web pages typing doesn't, and hover, drag, click by position, double and right-clicks and most shortcuts don't either: each of those asks the user to let the app come to the front for a moment. So prefer press, menu commands and fields by number. If the user says no, stop there.)"

    // MARK: the front

    /// What macOS does for it. Tests put their own here, so that nothing on this Mac comes to the front.
    struct World: Sendable {
        var front: @Sendable () -> pid_t? = { NSWorkspace.shared.frontmostApplication?.processIdentifier }
        var bring: @Sendable (pid_t) -> Void = { pid in
            _ = NSRunningApplication(processIdentifier: pid)?.activate()
        }
        /// Where macOS leaves an app behind that asked politely.
        var insist: @Sendable (pid_t) -> Void = { AXUIElementSetAttributeValue(Screen.application($0), "AXFrontmost" as CFString, kCFBooleanTrue) }
        /// Seconds since the person last used the mouse or keyboard. While a button or a modifier is down: none.
        var idle: @Sendable () -> Double = {
            let held = CGEventSource.buttonState(.combinedSessionState, button: .left) || CGEventSource.buttonState(.combinedSessionState, button: .right)
                || !CGEventSource.flagsState(.combinedSessionState).intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl]).isEmpty
            return held ? 0 : CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        }
        /// The app has a menu open, which goes away with the front.
        var menuOpen: @Sendable (pid_t) -> Bool = { pid in
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []).contains { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.popUpMenuWindow)) }
        }
        var name: @Sendable (pid_t) -> String = { Agent.name($0) }
        /// How long to wait for still hands, and how still.
        var patience = 30.0, still = 0.8
    }
    /// Asks the person. The app puts its question here; without it the answer is no.
    public static var asks: (@Sendable (Engine.Question) async -> Bool)? { get { lock.withLock { state.asks } } set { lock.withLock { state.asks = newValue } } }

    private struct State {
        var world = World(), asks: (@Sendable (Engine.Question) async -> Bool)?
        /// The app that is worked in now.
        var target: pid_t = 0
        /// It has the front for a step the person said yes to, and who had it before.
        var lent: (to: pid_t, from: pid_t)?
        /// The last request was done this way.
        var last = false
        /// The person said no to bringing the app to the front.
        var declined = false
        /// That step left a menu open or the pointer on something, so the next one comes first.
        var held = false
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var state = State()
    static var world: World { get { lock.withLock { state.world } } set { lock.withLock { state.world = newValue; state.lent = nil; state.held = false } } }

    /// The request running now is done this way. Showing the person how to do something is always done in front.
    public static var on: Bool { Run.current.behind && !Run.current.guide }
    public static func isFront(_ pid: pid_t) -> Bool { world.front() == pid }
    #if DEBUG
    /// For the app's own checks: this app counts as the one in front, and none is brought there. Nil: as it really is.
    public static func pretendFront(_ pid: pid_t?) { world = pid.map { p in World(front: { p }, bring: { _ in }, insist: { _ in }) } ?? World() }
    #endif
    /// This app is worked in behind the person's own.
    static func isBehind(_ pid: pid_t) -> Bool { on && world.front() != pid }

    /// Whether the mouse or a key means the person wants the work to pause. In another app it doesn't; in the one that is worked in it does.
    /// `under`: the app a click was in; none for a key.
    public static func counts(under: pid_t? = nil) -> Bool {
        let (target, lent) = lock.withLock { (state.target, state.lent != nil) }
        return target == 0 || lent || (world.front() == target && (under == nil || under == target))
    }
    /// The app that is worked in, unless it has the front for a step.
    public static var target: pid_t? { lock.withLock { state.target == 0 || state.lent != nil ? nil : state.target } }

    /// Does a step that needs its app in front. With this off it is simply brought there, and stays.
    /// `what`: the step, for the question. `keeps`: it opens a menu or leaves the pointer there, so the front stays until the next step.
    static func inFront(_ pid: pid_t, _ what: Said, _ frame: CGRect = .zero, keeps: Bool = false, _ body: () async throws -> Outcome) async rethrows -> Outcome {
        try await inFront(pid, what, frame, keeps: keeps, no: { $0 }, body)
    }
    static func inFront<T>(_ pid: pid_t, _ what: Said, _ frame: CGRect = .zero, keeps: Bool = false, no: (Outcome) -> T, _ body: () async throws -> T) async rethrows -> T {
        // In front already, also as part of another step: nothing of the person's goes behind it.
        guard isBehind(pid) else {
            if !on { world.bring(pid) } else if keeps { lock.withLock { if state.lent?.to == pid { state.held = true } } }
            return try await body()
        }
        if let not = await lend(pid, what, frame) { return no(not) }
        do {
            let out = try await body()
            if keeps || world.menuOpen(pid) { lock.withLock { state.held = true } } else { giveBack() }
            return out
        } catch { lock.withLock { state.held = true }; throw error }      // it goes on with the same step
    }

    private static func lend(_ pid: pid_t, _ what: Said, _ frame: CGRect) async -> Outcome? {
        let w = world, app = w.name(pid)
        guard let asks else { return .failed("macOS didn’t let me bring \(app) to the front, so I didn’t do that step.") }
        // Not asked when only paying is. Their hands still come first, see below.
        let q = Engine.Question(Said("Bring \(app) to the front for this step: \(what.words)"), app: app, frame: frame,
                                detail: Said("This step needs the real mouse or keyboard, so it can’t be done behind your other windows. What you have in front comes back afterwards.").text, risky: false)
        guard Policy.goesAhead ? true : await asks(q) else {
            if Task.isCancelled { return .stopped }
            lock.withLock { state.declined = true }
            return .failed("Cancelled. \(app) stayed behind, and that step wasn’t done.")
        }
        let end = Date().addingTimeInterval(w.patience)
        while w.idle() < w.still {
            if Task.isCancelled { return .stopped }
            if Date() > end { return .failed("You were using the mouse or keyboard, so I left \(app) behind and didn’t do that step.") }
            try? await Task.sleep(for: .milliseconds(60))
        }
        let from = w.front() ?? 0
        w.bring(pid)
        if !(await Hands.wait(0.5) { w.front() == pid }) { w.insist(pid) }
        guard await Hands.wait(0.7, until: { w.front() == pid }) else { return .failed("macOS didn’t let me bring \(app) to the front, so I didn’t do that step.") }
        lock.withLock { state.lent = (pid, from); state.held = false }
        return Task.isCancelled ? { giveBack(); return .stopped }() : nil
    }

    /// The front goes back to what the person had, unless they have turned to something else by now.
    static func giveBack() {
        let (lent, w) = lock.withLock { defer { state.lent = nil; state.held = false }; return (state.lent, state.world) }
        guard let lent, lent.from != 0, lent.from != lent.to, w.front() == lent.to else { return }
        w.bring(lent.from)
    }

    /// Whether they said no since this was last asked: that is an answer, not a step to try another way.
    static func declined() -> Bool { lock.withLock { defer { state.declined = false }; return state.declined } }

    /// A request begins in this app, so using another one doesn't pause it.
    public static func aim(_ pid: pid_t) { if on { lock.withLock { state.target = pid; state.declined = false } } }
    /// Before each step of a request, wherever it is done. `after` gets what this returns.
    struct Mark { let front: pid_t?, held: Bool, at = Date() }
    static func before(_ pid: pid_t) -> Mark? {
        guard on else { return nil }
        let (w, held) = lock.withLock { state.target = pid; defer { state.held = false }; return (state.world, state.held) }
        return Mark(front: w.front(), held: held)
    }
    static func after(_ m: Mark?, _ pid: pid_t) {
        guard let m else { return }
        let (w, held, lent) = lock.withLock { (state.world, state.held, state.lent != nil) }
        // The menu that was open is used or closed now.
        if m.held, !held { return giveBack() }
        // An app can come up by itself when it is told to do something. If the person didn't touch anything meanwhile, that wasn't them.
        if !lent, let was = m.front, was != pid, w.front() == pid, w.idle() > Date().timeIntervalSince(m.at) { w.bring(was) }
    }
    /// The request has ended, however it did.
    public static func end() { giveBack(); lock.withLock { state.target = 0; state.declined = false } }

    // MARK: questions about something that is covered

    /// No ring is drawn on top of what the person is using, so the question doesn't speak of one.
    public static func unseen(_ q: Engine.Question) -> Engine.Question {
        guard let d = q.detail, let ring = [ringShows, ringShowsLanding, ringShowsWord].map(\.text).first(where: d.contains) else { return q }
        let instead = Said("LordMouse can’t tell what this does, so it’s checking with you. The app is behind your other windows.").text
        return .init(q.said, app: q.app, frame: .zero, detail: d.replacingOccurrences(of: ring, with: instead), risky: q.risky)
    }
    static var ringShows: Said { Said("LordMouse can't tell what this does, so it's checking with you. The ring on screen shows where it is.") }
    static var ringShowsLanding: Said { Said("The ring on screen shows where it would land. The app doesn't name that spot, so LordMouse is checking with you.") }
    static var ringShowsWord: Said { Said("The app doesn't say what this is. LordMouse read the word in a picture, so it's checking with you. The ring on screen shows where it is.") }

    // MARK: shortcuts

    /// Uses the menu command that has this shortcut: it does the same without the front. False when there is none that can be used now.
    static func choose(_ combo: String, pid: pid_t) -> Bool { command(combo, pid: pid).map { AXUIElementPerformAction($0, "AXPress" as CFString) == .success } ?? false }
    static func has(_ combo: String, pid: pid_t) -> Bool { command(combo, pid: pid) != nil }
    private static func command(_ combo: String, pid: pid_t) -> AXUIElement? {
        guard let want = shortcut(combo), let bar = Screen.element(Screen.application(pid), "AXMenuBar") else { return nil }
        var seen = 0
        func find(_ e: AXUIElement, _ depth: Int) -> AXUIElement? {
            for k in (Screen.attribute(e, "AXChildren") as? [AXUIElement]) ?? [] where seen < 1500 {
                seen += 1
                if let c = Screen.attribute(k, "AXMenuItemCmdChar") as? String, c.lowercased() == want.char, (Screen.attribute(k, "AXMenuItemCmdModifiers") as? NSNumber)?.intValue == want.mods {
                    return (Screen.attribute(k, "AXEnabled") as? NSNumber)?.boolValue == true ? k : nil
                }
                if depth < 4, let hit = find(k, depth + 1) { return hit }
            }
            return nil
        }
        // Not the Apple menu, which is about the Mac.
        for top in ((Screen.attribute(bar, "AXChildren") as? [AXUIElement]) ?? []).dropFirst() { if let hit = find(top, 1) { return hit } }
        return nil
    }
    /// A shortcut the way menus have it: 1 is Shift, 2 Option, 4 Control, and Command is always meant.
    static func shortcut(_ combo: String) -> (char: String, mods: Int)? {
        guard let parts = KeyCombo.canonical(combo)?.split(separator: "+").map(String.init), let key = parts.last, key.count == 1, parts.contains("cmd") else { return nil }
        return (key, (parts.contains("shift") ? 1 : 0) | (parts.contains("opt") ? 2 : 0) | (parts.contains("ctrl") ? 4 : 0))
    }
}

extension Run {
    /// A request of the person's own that goes by their setting.
    public static func own() -> Run { var r = Run(); r.behind = Preferences.behind; return r }
}
extension Preferences {
    public static var behind: Bool { get { d.bool(forKey: "behind") } set { d.set(newValue, forKey: "behind") } }
}
