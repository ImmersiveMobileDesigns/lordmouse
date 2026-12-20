import CoreGraphics
import Foundation

/// Whether the person is typing in the app in front, so that nothing is changed there under their hands.
/// Only when a key was pressed last is looked at, never which one.
public enum PersonTyping {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var own = Date.distantPast
    /// A key was for LordMouse itself: its box, or its shortcut.
    public static func isForLordMouse(_ at: Date = Date()) { lock.withLock { own = at } }

    /// Seconds since a key was pressed anywhere. Tests put their own here.
    @TaskLocal static var sinceKey: @Sendable () -> Double = { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) }
    static func isElsewhere(within seconds: Double = 3, now: Date = Date()) -> Bool {
        let age = sinceKey()
        // LordMouse hears of its own key a moment after macOS does.
        return age < seconds && now.addingTimeInterval(-age) > lock.withLock { own }.addingTimeInterval(0.05)
    }
}
