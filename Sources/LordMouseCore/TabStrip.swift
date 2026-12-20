import AppKit
import ApplicationServices

/// A browser's own row of tabs, for what it has no keys for: tab 12, the last one in Safari, and the one that was on before.
public enum TabStrip {
    public struct Tab: Equatable { let e: AXUIElement; public let name: String, on: Bool }

    /// A window's tabs in their order. Empty if they can't all be read: then nobody can say which is the twelfth.
    public static func tabs(_ window: AXUIElement) -> [Tab] { OpenTabs.row(window).map { Tab(e: $0.e, name: $0.name, on: $0.on) } }
    public static func press(_ t: Tab) -> Bool { AXUIElementPerformAction(t.e, "AXPress" as CFString) == .success }

    /// What to do about a tab: the one to press, or why there is none.
    public enum Pick: Equatable { case tab(Int), none(of: Int) }
    /// `was`: the window's title while the tab before this one was on. Nil: it isn't known which is meant.
    public static func pick(_ t: Quick.Tab, names: [String], on: Int?, was: String?) -> Pick? {
        if names.isEmpty { return nil }
        switch t {
        case .at(let n): return n > names.count ? Pick.none(of: names.count) : n > 0 ? .tab(n - 1) : nil
        case .last: return .tab(names.count - 1)
        case .recent:
            guard let was else { return nil }
            // A window is called what its tab is, with the browser's own name behind it. A tab may have more after its name.
            let first = was.components(separatedBy: " - ")[0]
            let hits = names.indices.filter { i in let n = names[i].trimmingCharacters(in: .whitespaces); return i != on && n.count > 1 && (was.hasPrefix(n) || (first.count > 3 && n.hasPrefix(first))) }
            // "Google" and "Google Docs" both begin like it: the one that says more is it, if only one does.
            let most = hits.map { names[$0].count }.max(), best = hits.filter { names[$0].count == most }
            return best.count == 1 ? .tab(best[0]) : nil
        default: return nil
        }
    }

    // MARK: the one that was on before

    private static let lock = NSLock()
    /// The name each window had before the last tab LordMouse turned to. Never written down.
    nonisolated(unsafe) private static var before: [(window: AXUIElement, title: String)] = []
    public static func leaves(_ window: AXUIElement, _ title: String) {
        lock.lock(); defer { lock.unlock() }
        before.removeAll { CFEqual($0.window, window) }
        before.append((window, title))
        if before.count > 20 { before.removeFirst() }
    }
    public static func was(_ window: AXUIElement) -> String? { lock.lock(); defer { lock.unlock() }; return before.first { CFEqual($0.window, window) }?.title }
}
