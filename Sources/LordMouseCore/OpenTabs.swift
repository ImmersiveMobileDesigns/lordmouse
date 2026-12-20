import AppKit
import ApplicationServices

/// Going back to a website that is open in a tab already, instead of opening it again. What was typed there is still there then.
/// A tab further back only has its name, which its page writes, so that is a hint: it counts once the page's address has been read.
/// Private windows are never looked at, and only the person's own requests come here: nobody else is to learn which tabs are open.
public enum OpenTabs {
    /// How many tabs are tried for one request. Each one shows for a moment.
    private static let tries = 2

    /// What is asked for: a site, where any of its pages will do, or one page of it.
    struct Want: Equatable {
        let host: String, path: String, query: String?, called: [String], any: Bool
        init?(_ url: URL) {
            guard ["http", "https"].contains(url.scheme?.lowercased() ?? ""), let h = url.host()?.lowercased(), url.user() == nil else { return nil }
            host = OpenTabs.plain(h); path = OpenTabs.level(url.path()); query = [url.query(), url.fragment()].compactMap { $0 }.joined(separator: "#").nonEmpty
            let sites = Finder_.sites.filter { URL(string: $0.value).map { u in OpenTabs.plain(u.host()?.lowercased() ?? "") == OpenTabs.plain(h) && OpenTabs.level(u.path()) == OpenTabs.level(url.path()) } ?? false }.map(\.key)
            any = query == nil && (path.isEmpty || !sites.isEmpty)
            // "docs.example.com" isn't "example": that is another site of theirs.
            let parts = host.split(separator: ".")
            called = sites + (path.isEmpty && parts.count == 2 && !sites.contains(String(parts[0])) ? [String(parts[0])] : [])
        }
        func fits(_ page: URL) -> Bool {
            guard ["http", "https"].contains(page.scheme?.lowercased() ?? ""), OpenTabs.plain(page.host()?.lowercased() ?? "") == host else { return false }
            let p = OpenTabs.level(page.path())
            if any { return path.isEmpty || p == path || p.hasPrefix(path + "/") }
            return p == path && [page.query(), page.fragment()].compactMap { $0 }.joined(separator: "#").nonEmpty == query
        }
        /// Whether a tab's name has the site's as one of its parts: "Song - YouTube", "(3) WhatsApp".
        func names(_ tab: String) -> Bool {
            var t = tab
            for between in [" | ", " – ", " — ", " · ", ": "] { t = t.replacingOccurrences(of: between, with: " - ") }
            return t.components(separatedBy: " - ").contains { p in called.contains(p.replacingOccurrences(of: #"^[\s()\d]+"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces).lowercased()) }
        }
    }
    static func plain(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
    static func level(_ path: String) -> String { path.hasSuffix("/") ? String(path.dropLast()) : path }

    private struct Look { var page: (AXUIElement, URL)?; var tabs: [(e: AXUIElement, name: String, on: Bool)] = [], whole = true }
    /// The page on show in a window, and its tabs. What is in the page isn't read.
    private static func look(_ window: AXUIElement) -> Look {
        var out = Look(), size = 0.0, stack = [window], seen = 0
        while let e = stack.popLast(), seen < 700 {
            seen += 1
            let n = Screen.node(e)
            if n.role == "AXWebArea" {
                if let u = (Screen.attribute(e, "AXURL") as? NSURL) as URL?, n.frame.width * n.frame.height > size { size = n.frame.width * n.frame.height; out.page = (e, u) }
                continue
            }
            if n.role == "AXRadioButton", n.subrole == "AXTabButton" || Screen.element(e, "AXParent").map({ Screen.node($0).role == "AXTabGroup" }) == true { out.tabs.append((e, Screen.name(n, id: false), n.value == "1")); continue }
            stack.append(contentsOf: n.children)
        }
        out.whole = stack.isEmpty
        return out
    }
    /// All tabs of a window from the first to the last, which `look` meets the other way round. Empty if there was too much to read.
    static func row(_ window: AXUIElement) -> [(e: AXUIElement, name: String, on: Bool)] { let l = look(window); return l.whole ? l.tabs.reversed() : [] }

    /// The browsers that may have it: the one in front, the one that opens websites, and the others that are running.
    @MainActor private static func browsers(_ url: URL) -> [NSRunningApplication] {
        let usual = NSWorkspace.shared.urlForApplication(toOpen: url)?.standardizedFileURL, front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let all = NSWorkspace.shared.runningApplications.filter { a in !a.isTerminated && (a.bundleURL?.standardizedFileURL == usual || a.bundleIdentifier.map(Quick.isBrowser) ?? false) }
        // Tabs aren't changed under the person's hands in the browser they are using.
        let busy = Behind.on && front != Behind.target ? front : nil
        func rank(_ a: NSRunningApplication) -> Int { a.processIdentifier == front ? 0 : a.bundleURL?.standardizedFileURL == usual ? 1 : 2 }
        return all.filter { a in a.processIdentifier != busy && a.bundleURL.map { Policy.refusal(.app($0)) == nil } ?? false }.sorted { rank($0) < rank($1) }
    }
    private typealias Seen = (app: NSRunningApplication, window: AXUIElement, look: Look)
    /// Their windows, without those that are put away or private.
    private static func windows(_ a: NSRunningApplication) -> [Seen] {
        Screen.wake(a.processIdentifier)
        return ((Screen.attribute(Screen.application(a.processIdentifier), "AXWindows") as? [AXUIElement]) ?? []).filter {
            Screen.attribute($0, "AXMinimized") as? Bool != true && PrivateWindows.maySave(Screen.attribute($0, "AXTitle") as? String ?? "", app: a)
        }.prefix(8).map { (a, $0, look($0)) }
    }

    /// The page on show in the app's window.
    static func page(_ pid: pid_t) -> URL? { Screen.window(pid).flatMap { look($0).page?.1 } }

    /// Goes to a tab that has it. Nil: it isn't open, and everything is as it was.
    @MainActor static func go(_ url: URL) async -> (Outcome, pid_t)? {
        guard Preferences.reusesTabs || mayOffer, Run.current.fromPerson, AXIsProcessTrusted(), let want = Want(url) else { return nil }
        let seen = browsers(url).flatMap(windows), known = Self.known
        func arrive(_ s: Seen) -> (Outcome, pid_t) {
            AXUIElementPerformAction(s.window, "AXRaise" as CFString); if !Behind.on { s.app.activate() }
            return (.worked("Went to \(want.host), which was open already"), s.app.processIdentifier)
        }
        // Of several, the one a task was on last.
        let shown = seen.filter { $0.look.page.map { want.fits($0.1) } ?? false }.map { s in (s, known.firstIndex { $0.url == s.look.page?.1 } ?? Int.max) }.enumerated()
            .min { ($0.element.1, $0.offset) < ($1.element.1, $1.offset) }?.element.0
        if !Preferences.reusesTabs { guard shown != nil, await offered() else { return nil } }
        if let shown { return arrive(shown) }
        // Somebody who talks to LordMouse while they type there keeps the page they are typing in.
        let typing = PersonTyping.isElsewhere(), front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var tried = 0
        for (i, t) in order(seen.map { $0.look.tabs.map { ($0.name, $0.on) } }, want: want, known: known) {
            let s = seen[i], tab = s.look.tabs[t]
            if typing, s.app.processIdentifier == front { continue }
            if tried == tries || Task.isCancelled { return nil }
            tried += 1
            guard AXUIElementPerformAction(tab.e, "AXPress" as CFString) == .success else { continue }
            for _ in 0..<20 {
                try? await Task.sleep(for: .milliseconds(100))
                if let now = look(s.window).page?.1, now != s.look.page?.1 { if want.fits(now) { return arrive(s) }; break }
            }
            // Not that one: the person's own tab comes back.
            if let was = s.look.tabs.first(where: \.on) { AXUIElementPerformAction(was.e, "AXPress" as CFString) }
        }
        return nil
    }
    /// The tabs further back that may have it. First those with the name a page of it had while a task was on it, the latest first: such a
    /// name needn't say the site. Then those that carry the site's name.
    static func order(_ windows: [[(name: String, on: Bool)]], want: Want, known: [Known]) -> [(window: Int, tab: Int)] {
        let all = windows.indices.flatMap { w in windows[w].indices.filter { !windows[w][$0].on }.map { (window: w, tab: $0) } }
        let names = known.filter { want.fits($0.url) }.map(\.name)
        let before = names.flatMap { n in all.filter { isNamed(windows[$0.window][$0.tab].name, n) } }
        var out: [(window: Int, tab: Int)] = []
        for p in before + all.filter({ want.names(windows[$0.window][$0.tab].name) }) where !out.contains(where: { $0 == p }) { out.append(p) }
        return out
    }
    /// A browser adds to a tab's name: "Harbour picture - Memory usage - 18.3 MB".
    static func isNamed(_ tab: String, _ name: String) -> Bool { !name.isEmpty && (tab == name || tab.hasPrefix(name + " - ")) }

    // MARK: the pages tasks were on

    /// A page a task of the person's was on, and what its tab was called. In memory only, and nothing of a private window.
    struct Known: Equatable { var url: URL, name: String }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var pages: [Known] = []
    static var known: [Known] { lock.withLock { pages } }
    /// The page in use while a task works, the latest first. Costs a look at the window, so only with the setting on.
    static func saw(_ pid: pid_t) {
        guard Preferences.reusesTabs, Run.current.fromPerson, let a = NSRunningApplication(processIdentifier: pid), a.bundleIdentifier.map(Quick.isBrowser) == true,
              let w = Screen.window(pid), PrivateWindows.maySave(Screen.attribute(w, "AXTitle") as? String ?? "", app: a) else { return }
        let l = look(w)
        if let u = l.page?.1, let t = l.tabs.first(where: \.on) { keep(u, t.name) }
    }
    static func keep(_ url: URL, _ name: String) {
        guard Want(url) != nil, !name.isEmpty else { return }
        lock.withLock { pages.removeAll { $0.url == url }; pages.insert(Known(url: url, name: name), at: 0); if pages.count > 200 { pages.removeLast() } }
    }
    /// Cleared history or memory: nothing is remembered of pages either.
    public static func forget() { lock.withLock { pages = [] } }

    // MARK: offering it

    /// Asks the person. The app puts its question here.
    @MainActor public static var asks: ((Engine.Question) async -> Bool)?
    /// Once, the first time a website is open already. Nobody but the person here at the Mac is asked.
    @MainActor private static var mayOffer: Bool { asks != nil && !Preferences.offeredTabs && Run.current.fromPerson && Run.current.phone == nil && !Run.current.scheduled && !Run.current.guide }
    @MainActor private static func offered() async -> Bool {
        guard let asks else { return false }
        Preferences.offeredTabs = true
        guard await asks(.init(action: "Go back to websites that are open already, instead of opening them again", app: "LordMouse", frame: .zero, risky: false)) else { return false }
        Preferences.reusesTabs = true
        return true
    }
}
private extension String { var nonEmpty: String? { isEmpty ? nil : self } }
