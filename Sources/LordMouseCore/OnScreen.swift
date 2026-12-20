import CoreGraphics
import Foundation

/// Where LordMouse's bar stands. It grows and shrinks with what it says, and its lower edge stays where the person put it.
/// Everything here is measured from the bottom left, as windows are.
public enum PanelPlace {
    /// Left free above and below a bar that is as high as it gets.
    static let gap: CGFloat = 12
    /// How high it may get on this part of the screen. What is longer scrolls inside it.
    public static func highest(in room: CGRect) -> CGFloat { max(room.height - 2 * gap, 160) }
    /// Its lower left corner: where it was put, or as near to that as keeps all of it in sight.
    public static func settled(_ seat: CGPoint, size: CGSize, in room: CGRect) -> CGPoint {
        CGPoint(x: max(min(seat.x, room.maxX - size.width), room.minX), y: max(min(seat.y, room.maxY - size.height), room.minY))
    }
    /// The part of the screens it is on: the one that holds its corner, else the nearest.
    public static func room(for seat: CGPoint, of rooms: [CGRect]) -> CGRect? {
        rooms.first { $0.contains(seat) } ?? rooms.min { away(seat, $0) < away(seat, $1) }
    }
    private static func away(_ p: CGPoint, _ r: CGRect) -> CGFloat { hypot(max(r.minX - p.x, p.x - r.maxX, 0), max(r.minY - p.y, p.y - r.maxY, 0)) }
}

/// The words that travel with LordMouse's arrow, on a small label beside it.
public enum ArrowLabel {
    /// Clear of the arrow's body, on its right and on its left.
    static let right: CGFloat = 24, left: CGFloat = 8, under: CGFloat = 6
    /// The label's lower left corner, from the bottom left. `tip`: where the arrow points. It lies to the lower right of that,
    /// or to the left where the screen ends, and never over the tip itself.
    /// `thing`: what is pointed at, when a question is about it. Then the label goes below that, or above, so it can be read too.
    public static func place(_ tip: CGPoint, size: CGSize, thing: CGRect? = nil, screen: CGRect) -> CGPoint {
        let x = tip.x + right + size.width > screen.maxX ? tip.x - left - size.width : tip.x + right
        var y = tip.y - under - size.height
        if let thing, thing.height < screen.height / 3 { y = min(y, thing.minY - under - size.height) }
        if y < screen.minY { y = max(tip.y, thing.map { $0.height < screen.height / 3 ? $0.maxY : tip.y } ?? tip.y) + under }
        return CGPoint(x: max(x, screen.minX), y: min(y, screen.maxY - size.height))
    }
}

/// A part of the screen the person dragged a box over, from the top left. It belongs to the window it is in, and moves with that.
public struct PickedArea: Equatable, Sendable {
    public let rect: CGRect, window: CGWindowID, pid: pid_t
    /// Where the window was then.
    let from: CGPoint

    /// Whether a box was dragged on purpose: a click with a small slip is none.
    public static func meant(_ r: CGRect) -> Bool { r.width > 12 && r.height > 12 }
    /// A box between two corners, whichever way it was dragged.
    public static func between(_ a: CGPoint, _ b: CGPoint) -> CGRect { CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)) }

    public struct Window: Sendable {
        let id: CGWindowID, pid: pid_t, frame: CGRect
        init(id: CGWindowID, pid: pid_t, frame: CGRect) { self.id = id; self.pid = pid; self.frame = frame }
        /// The ordinary windows on screen, the front one first, or only the one with this number.
        public static func all(_ only: CGWindowID? = nil) -> [Window] {
            let list = CGWindowListCopyWindowInfo(only == nil ? [.optionOnScreenOnly, .excludeDesktopElements] : .optionIncludingWindow, only ?? kCGNullWindowID) as? [[String: Any]] ?? []
            return list.compactMap { w in
                guard w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowAlpha as String] as? Double ?? 1 > 0.05, let id = w[kCGWindowNumber as String] as? CGWindowID, let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                      let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
                return Window(id: id, pid: pid, frame: r)
            }
        }
    }
    /// The part of this box that is in the app's window under its middle. Nil: there is no app's window to ask about.
    public init?(_ box: CGRect, in windows: [Window], not me: pid_t = getpid()) {
        let mid = CGPoint(x: box.midX, y: box.midY)
        guard let w = windows.first(where: { $0.pid != me && $0.frame.contains(mid) }) else { return nil }
        let r = box.intersection(w.frame)
        guard r.width >= 4, r.height >= 4 else { return nil }
        rect = r; window = w.id; pid = w.pid; from = w.frame.origin
    }
    /// Where it is now, with its window.
    public func now(_ windows: [Window]? = nil) -> CGRect {
        // A window in the Dock is nowhere, and comes back where it was.
        guard let f = (windows ?? Window.all(window)).first(where: { $0.id == window })?.frame, !f.isEmpty else { return rect }
        return rect.offsetBy(dx: f.minX - from.x, dy: f.minY - from.y)
    }
}

extension Drawing {
    /// Whether another app's window is over the middle of this part of the app, so that a ring or an arrow there would point at
    /// something of the person's instead.
    public static func isCovered(_ r: CGRect, _ pid: pid_t) -> Bool { isCovered(r, pid, by: windows()) }
    static func isCovered(_ r: CGRect, _ pid: pid_t, by all: [Window]) -> Bool {
        let mid = CGPoint(x: r.midX, y: r.midY)
        // Not in a window of its own, as in the menu bar or on the desktop: then any window there is in front of it.
        let home = all.firstIndex { $0.pid == pid && $0.frame.contains(mid) } ?? all.endIndex
        return all[..<home].contains { $0.pid != pid && $0.layer == 0 && $0.alpha > 0.05 && $0.frame.contains(mid) }
    }
}

/// A second click right after the first isn't meant for the page that has just come up.
public struct SecondClick {
    static let short = 0.4
    private var last = -Double.infinity
    public init() {}
    /// Whether a click at this moment, in seconds, may go on. `seconds` only has to run evenly.
    public mutating func goesOn(at seconds: Double = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard seconds - last >= Self.short else { return false }
        last = seconds
        return true
    }
}
