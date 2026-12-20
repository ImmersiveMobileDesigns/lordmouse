#if DEBUG
import AppKit

/// For the app's own checks of whole tasks (`taskTest`): what LordMouse would do to this Mac goes to the check, and everything before that is the real thing.
/// Release builds don't have it.
public enum Pretended {
    /// Whether one of the app's own checks is asked for.
    public static func checks(_ e: [String: String]) -> Bool { ["SELFTEST", "UITEST", "MOVETEST", "SETUPTEST", "PHONETEST", "MCPTEST", "FIRSTSTART"].contains { e["LORDMOUSE_" + $0] != nil } }
    /// They clear History and make up phones, so none may run on what is really the person's. LORDMOUSE_SHOW only shows a check: it is one all the same.
    public static func wouldTouchHistory(_ e: [String: String]) -> Bool { checks(e) && e["LORDMOUSE_TESTDATA"]?.isEmpty != false }

    /// In a start that nobody sees, what LordMouse would ask macOS for is written down here instead, so no question comes up on the person's screen.
    nonisolated(unsafe) public private(set) static var asked: [String] = []
    public static func instead(_ what: String) -> Bool {
        guard TestData.starts else { return false }
        asked.append(what); return true
    }

    /// A click by position goes to `click` and not through the person's pointer, and no app comes to the front. Nil: as ever.
    public static func hands(_ click: (@Sendable (CGPoint) async -> Void)?) {
        var w = Behind.World()
        if click != nil { w.bring = { _ in }; w.insist = { _ in } }
        Behind.world = w; Hands.tapped = click
    }
    /// What the AI gets for a picture of the screen, in what is started in here. Nobody's screen is looked at, and macOS isn't asked whether it may be.
    @MainActor public static func screen<T>(_ picture: @escaping @Sendable () -> (CGImage, CGRect)?, _ body: () -> T) -> T {
        Eyes.$pretend.withValue(.init(picture: { picture().map { .init(image: $0.0, frame: $0.1) } }), operation: body)
    }
}
extension Agent {
    /// Hears what it would open. Nothing opens.
    public func onlySaysWhatItOpens(_ hears: @escaping @Sendable (String) -> Void) { opens = { t, _ in if case .web(let u) = t { hears(u.absoluteString) } else { hears(t.name) }; return (.worked("Opened \(t.name)"), nil) } }
}
#endif
