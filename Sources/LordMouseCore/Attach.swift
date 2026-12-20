import AppKit
import ApplicationServices

/// Handing a file to a web page: whether the page took it. Pressing Open in the window that chooses a file proves only that it closed. The
/// page may refuse the file, say why in a line somewhere, or drop it without a word. So it is read before, and what is new afterwards is told.
struct Attach {
    let pid: pid_t, file: String, before: Set<String>
    /// How many pictures and how many other things there were: a page may show a file by its picture alone, with no words.
    var things = [0, 0]
    /// How long a page gets to show something once it has a file.
    private static let patience = 6.0
    private static let mostShown = 12

    /// macOS's own window for choosing files, in a browser.
    private static func panel(_ pid: pid_t) -> AXUIElement? {
        let app = Screen.application(pid)
        for w in ((Screen.attribute(app, "AXWindows") as? [AXUIElement]) ?? []).prefix(8) {
            if isPanel(w) { return w }
            if let s = Screen.node(w).children.first(where: isPanel) { return s }
        }
        return nil
    }
    private static func isPanel(_ e: AXUIElement) -> Bool { Screen.attribute(e, "AXIdentifier") as? String == "open-panel" }

    /// Before a step. Nil when no such window is open.
    static func before(_ pid: pid_t) -> Attach? {
        guard let app = NSRunningApplication(processIdentifier: pid), PrivateWindows.opensWebsites(app), let p = panel(pid) else { return nil }
        let (words, things) = page(pid)
        return Attach(pid: pid, file: chosen(p), before: Set(words), things: things)
    }
    /// The file selected in it now, as far as the window tells.
    private static func chosen(_ panel: AXUIElement) -> String {
        var stack = [panel], seen = 0
        while let e = stack.popLast(), seen < 500 {
            seen += 1
            let n = Screen.node(e)
            if n.role == "AXRow" || n.role == "AXGroup" || n.role == "AXImage", Screen.attribute(e, "AXSelected") as? Bool == true {
                let t = Screen.text(in: n.children); if t.contains(".") { return String(t.prefix(80)) }
            }
            stack.append(contentsOf: n.children)
        }
        return ""
    }
    /// The words on the pages of this app's windows, and how many pictures and things to press there are.
    private static func page(_ pid: pid_t) -> ([String], [Int]) {
        var out: [String] = [], things = [0, 0], stack: [(AXUIElement, Bool)] = ((Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? []).prefix(4).map { ($0, false) }, seen = 0
        let end = Date().addingTimeInterval(1.5)
        while let (e, inPage) = stack.popLast(), seen < 3000, Date() < end {
            seen += 1
            let n = Screen.node(e), page = inPage || n.role == "AXWebArea"
            if page, n.role == "AXImage" { things[0] += 1 } else if page, ["AXButton", "AXLink", "AXCheckBox", "AXRow"].contains(n.role) { things[1] += 1 }
            if page { let t = (n.role == "AXStaticText" ? n.value : n.string(3)).split(whereSeparator: \.isWhitespace).joined(separator: " "); if !t.isEmpty { out.append(t) } }
            stack.append(contentsOf: n.children.map { ($0, page) })
        }
        return (out, things)
    }

    /// After the step: what to tell the AI. Nil when it was stopped.
    func after() async -> (told: String, screen: String?, failed: Bool)? {
        for _ in 0..<10 where Self.panel(pid) != nil { try? await Task.sleep(for: .milliseconds(150)) }
        if Task.isCancelled { return nil }
        if Self.panel(pid) != nil { return ("The file window is still open, so the file hasn't been handed over yet: select or name a file in it first, or answer what it says.", nil, false) }
        let end = Date().addingTimeInterval(Self.patience)
        var new: [String] = [], read = false, more = false
        while Date() < end, !Task.isCancelled {
            let (now, count) = Self.page(pid); read = !now.isEmpty
            // Things that went, like a menu that closed, say nothing about the file.
            let next = Self.news(before, now, file), grew = Self.grew(things, count), settled = next == new && grew == more
            // "Uploading…" comes first, and "that type isn't supported" after it.
            if !next.isEmpty || grew, settled { break }
            new = next; more = grew
            try? await Task.sleep(for: .milliseconds(500))
        }
        return Self.report(file, new, read: read && !before.isEmpty, grew: more)
    }

    /// What the page says now and didn't before. A clock or a counter that moved on isn't news, unless it names the file or counted none before.
    static func news(_ before: Set<String>, _ now: [String], _ file: String) -> [String] {
        func plain(_ s: String) -> String { String(s.filter { !("0"..."9").contains($0) }) }
        let known = Set(before.filter { $0.contains { ("1"..."9").contains($0) } }.map(plain))
        var seen = Set<String>()
        return now.filter { !before.contains($0) && (names($0, file) || !known.contains(plain($0))) && seen.insert($0).inserted }
    }
    /// Whether these words name the file, with or without its ending.
    static func names(_ words: String, _ file: String) -> Bool {
        let w = words.lowercased(), f = (file.lowercased() as NSString).lastPathComponent, stem = (f as NSString).deletingPathExtension
        if f.isEmpty { return false }
        // A picture called "1" isn't meant by every 1 on the page.
        return stem.count > 3 ? w.contains(stem) : w == f || w.hasPrefix(stem + ".")
    }
    static func grew(_ before: [Int], _ now: [Int]) -> Bool { zip(before, now).contains { $0 < $1 } }
    static func report(_ file: String, _ new: [String], read: Bool, grew: Bool = false) -> (told: String, screen: String?, failed: Bool) {
        if !read { return ("The file window closed, but the page couldn't be read, so whether it took the file isn't known. Check the next look for it.", nil, false) }
        if new.isEmpty, grew { return ("The file window closed. Something without words is new on the page since, perhaps the file's picture. Check in the next look that it shows the file. If it doesn't, tell the user that the page didn't take it.", nil, false) }
        if new.isEmpty { return ("The file window closed, but nothing new showed on the page. If a file was chosen, the page may not take that kind, or it needs longer. Look once more. If the file still isn't there, tell the user that the page didn't take it.", nil, true) }
        // What names the file matters most. A line that says what went wrong often comes last on the page.
        let sorted = new.filter { names($0, file) } + new.filter { !names($0, file) }
        let some = sorted.count > mostShown ? Array(sorted.prefix(mostShown / 2) + sorted.suffix(mostShown / 2)) : sorted
        return ("The file window closed. What is new on the page since is below. The file is attached only if that shows it. If the page says it can't use the file, it isn't attached: don't choose it again or send without it, and tell the user.", some.map { String($0.prefix(120)) }.joined(separator: "\n"), false)
    }
}
