import AppKit
import ApplicationServices

/// "Press 7" in Calculator: the one test that shows LordMouse can really press buttons. macOS saying yes isn't enough,
/// because an entry left over from an older copy of LordMouse looks allowed and does nothing.
public enum PressTest {
    public enum Result: Equatable, Sendable {
        case worked
        case notAllowed          // the permission is off
        case notPicked           // macOS 27.3: Calculator isn't among the apps the person picked
        case broken              // macOS says yes, but LordMouse can't see or press anything
        case unchanged           // pressed, but Calculator shows the same as before
        case noButton            // Calculator is open without its number buttons, like in Math Notes
        case wouldntOpen
        case refused(String)     // the person's own rules keep LordMouse out of Calculator
    }

    /// What the test has found so far, in the order it looks. Nil: not looked at yet.
    public struct Seen: Equatable, Sendable {
        public var trusted: Bool?, refusal: String?, opened: Bool?, blocked: Bool?, readable: Bool?, button: Bool?
        public var press: Outcome?, before = "", after = ""
        public init() {}
    }

    /// The first thing that went wrong, or that it worked. Nil while there's more to do.
    /// `picksApps`: on this macOS people pick the apps LordMouse may use, so being kept out of one is no fault.
    public static func verdict(_ s: Seen, picksApps: Bool) -> Result? {
        if s.trusted == false { return .notAllowed }
        if let why = s.refusal { return .refused(why) }
        if s.opened == false { return .wouldntOpen }
        if s.blocked == true { return picksApps ? .notPicked : .broken }
        if s.readable == false { return .broken }
        if s.button == false { return .noButton }
        switch s.press {
        case nil: return nil
        case .worked: return showsSeven(before: s.before, after: s.after) ? .worked : .unchanged
        case .nothingChanged: return .unchanged
        default: return .broken
        }
    }

    /// Calculator shows something new, with a 7 in it, in whichever digits this Mac uses.
    static func showsSeven(before: String, after: String) -> Bool { after != before && after.contains { $0.wholeNumberValue == 7 } }

    /// A press that changes nothing twice in a row is no longer a full display: treat it like the permission that doesn't work.
    public static func next(after last: Result?, _ now: Result) -> Result { last == .unchanged && now == .unchanged ? .broken : now }

    /// The 7 button. Its identifier is the same in every language; its name can be a word, like "seven" or "sieben".
    static func seven(in controls: [Control], id: (Control) -> String) -> Control? {
        let buttons = controls.filter { $0.role == "Button" }
        return buttons.first { id($0).lowercased() == "seven" } ?? Language.exact("press 7", in: buttons) ?? Language.exact("press seven", in: buttons)
    }

    /// Opens Calculator if needed and presses 7, the way any request does, but never with an AI.
    /// `ready` runs once Calculator is there, just before the press. `onTarget` gets the button's place on screen.
    public static func run(picksApps: Bool, inFront: Bool = true, onTarget: @escaping @Sendable (CGRect) -> Void = { _ in },
                           ready: @MainActor (pid_t) async -> Void = { _ in }) async -> Result {
        var s = Seen()
        func over() -> Result? { verdict(s, picksApps: picksApps) }
        s.trusted = AXIsProcessTrusted()
        if let r = over() { return r }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: calculator) else { return .wouldntOpen }
        s.refusal = Policy.refusal(.app(url))?.text
        if let r = over() { return r }
        let (opened, app) = await Finder_.open(.app(url), inFront: inFront)
        s.opened = opened.ok && app != nil
        guard let pid = app, over() == nil else { return over() ?? .wouldntOpen }
        // A slow Mac needs a moment before the buttons are there. An app LordMouse is kept out of says so at once.
        var controls: [Control] = [], button: Control?
        _ = await Hands.wait(5) {
            s.blocked = Screen.blocked(pid)
            if s.blocked == true { return true }
            controls = Screen.controls(pid)
            button = seven(in: controls) { $0.ref.map { Screen.node($0).string(11) } ?? "" }
            return button != nil
        }
        s.readable = !controls.isEmpty
        // Only by its exact name: anything else would be a guess, and would ask an AI.
        let request = "press " + (button?.leaf ?? "7")
        s.button = button != nil && Language.exact(request, in: controls) != nil
        if let r = over() { return r }
        await ready(pid)
        s.before = Screen.text(pid)
        let engine = Engine()
        engine.confirm = { _ in true }       // the person just pressed the button for exactly this
        engine.onTarget = onTarget
        s.press = await engine.run(request, pid: pid).steps.last?.outcome ?? .failed("")
        _ = await Hands.wait(1) { s.after = Screen.text(pid); return showsSeven(before: s.before, after: s.after) }
        return over() ?? .broken
    }

    public static let calculator = "com.apple.calculator"
}

/// Setup sent the person to System Settings, and waits there for what it needs.
public struct PermissionWait: Equatable, Sendable {
    public enum Need: Sendable {
        case permission
        case calculator      // allowed, but Calculator still has to be picked
        case again           // allowed but not working: taken off the list, then put back
    }
    public let need: Need, since: Date
    private var wasOff = false
    public init(_ need: Need, since: Date = Date()) { self.need = need; self.since = since }

    /// Looks again, once a second. True once Setup can come back and go on.
    public mutating func isOver(trusted: Bool, calculator: Bool) -> Bool {
        if !trusted { wasOff = true }
        return trusted && (need == .permission || wasOff || (need == .calculator && calculator))
    }
    /// Nothing has happened for 45 seconds: they may be stuck.
    public func needsHelp(at now: Date = Date()) -> Bool { now.timeIntervalSince(since) >= 45 }
}

/// Where the Setup window goes when another app has to be seen, and who gets the screen after it.
public enum SetupPlace {
    /// The side of the other window that must stay in view.
    public enum Side: Sendable { case left, right }
    /// Where a window can stand without covering `other`, measured from the bottom left. It stays put if it covers nothing.
    /// With too little room on both sides it goes to an edge of the screen, away from the side that must stay in view.
    /// `spare`: how much of the other's left side doesn't matter, like the sidebar of System Settings.
    public static func beside(_ other: CGRect, window w: CGRect, screen s: CGRect, spare: CGFloat = 0, keep: Side = .right) -> CGPoint {
        guard w.intersects(other) else { return w.origin }
        let gap: CGFloat = 12, y = max(s.minY, min(other.maxY, s.maxY) - w.height)
        if other.maxX + gap + w.width <= s.maxX { return CGPoint(x: other.maxX + gap, y: y) }
        if other.minX - gap - w.width >= s.minX { return CGPoint(x: other.minX - gap - w.width, y: y) }
        let onlySpare = s.minX + w.width <= other.minX + spare
        return CGPoint(x: onlySpare || keep == .right ? s.minX : s.maxX - w.width, y: y)
    }

    public static let systemSettings = "com.apple.systempreferences"
    /// The width of its sidebar.
    public static let sidebar: CGFloat = 232
    /// Which side of the permission page has the button they need first. + and − are at the left, the switches and ⓘ at the right.
    public static func side(for need: PermissionWait.Need, picksApps: Bool) -> Side {
        switch need { case .permission: picksApps ? .left : .right; case .calculator: .right; case .again: .left }
    }
    /// The app the person used last, for when Setup closes. `used`: the apps that came to the front, oldest first, without LordMouse.
    /// System Settings and Calculator were part of Setup. Calculator counts only if there was nothing else.
    public static func handBack(_ used: [(pid: pid_t, id: String)]) -> pid_t? {
        let theirs = used.filter { $0.id != systemSettings }
        return (theirs.last { $0.id != PressTest.calculator } ?? theirs.last)?.pid
    }
}
