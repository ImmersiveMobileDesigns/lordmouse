import CoreGraphics
import Foundation

/// What a round of screen memory needs to know of the last one, so that a window nobody touches isn't read again and again.
public struct RecallPace: Sendable {
    private var pid: pid_t = 0, title = "", input = 0.0, idle = 0
    public init() {}

    /// Whether to read the window in front. After the person's last key, click or scroll it is read three times at the most: a page takes a
    /// moment to come, and a clock on it never stops. `input`: when that was.
    public mutating func due(_ pid: pid_t, _ title: String, input: Double) -> Bool {
        // The time comes from "how long ago", so it is never quite the same twice.
        if pid != self.pid || title != self.title || abs(input - self.input) > 0.5 { (self.pid, self.title, self.input, idle) = (pid, title, input, 0); return true }
        idle += 1
        return idle <= 2
    }
    /// How many seconds to wait after a look that took `took`: at the most a hundredth of the time goes into it.
    public static func rest(_ took: Double) -> Double { min(max(took * 100, 8), 120) }
    /// When the person last used the keyboard, mouse or trackpad.
    public static var lastInput: Double {
        ProcessInfo.processInfo.systemUptime - CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0) ?? .null)
    }
}
