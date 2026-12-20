import AppKit
import ApplicationServices

extension Screen {
    /// What a reading left out. The person and the AI are told, so "it isn't there" is never said about something that wasn't read.
    public struct Left: @unchecked Sendable {
        /// Rows of long lists that weren't read, and how many rows those lists have.
        public var rows = 0, of = 0
        /// It stopped before the end of the window: too much in it, or too slow.
        public var early = false
        /// The rows themselves, for looking a name up in them.
        var unread: [AXUIElement] = []
        /// How many of those were then searched for an exact name.
        var searched = 0
        public init(rows: Int = 0, of: Int = 0, early: Bool = false) { self.rows = rows; self.of = of; self.early = early }

        public var isNothing: Bool { rows == 0 && !early }
        /// A name that wasn't found may still be in rows nobody looked at.
        public var mayHide: Bool { early || rows > searched }
        private var part: String { "\((of - rows).formatted()) of \(of.formatted()) rows" }

        /// After "I can't see that": why it may still be there.
        public var whenNotFound: Said? {
            if rows > 0, searched >= rows { return Said("No row of the list has exactly that name either.") }
            if rows > 0 { return Said("It may be further along a long list: I got through \((of - rows + searched).formatted()) of \(of.formatted()) rows. Scroll to it or search for it, then ask again.") }
            return early ? Said("It may still be there: this window has a lot in it, and I stopped before the end.") : nil
        }
        /// After an answer from the words in the window.
        public var afterAnswer: Said? {
            if rows > 0 { return Said("(I read \((of - rows).formatted()) of \(of.formatted()) rows in the list.)") }
            return early ? Said("(I read only the first part of this window.)") : nil
        }
        /// For the AI, with a look at the window.
        public var forAI: String {
            var s = ""
            if rows > 0 { s += "\n(There is a long list here. Only \(part) were read: those in view, and the first and last few. Never say that something isn't in the list because it isn't shown here: scroll, or use the app's search, to look for it. If you didn't look further, say so.)" }
            if early { s += "\n(Reading stopped before the end of this window, so there is more in it than is listed here. Don't say that something isn't there because of this.)" }
            return s
        }
    }

    /// Controls, and what was left out while reading them.
    public struct Reading: Sendable {
        public var controls: [Control] = [], left = Left()
        public init(controls: [Control] = [], left: Left = Left()) { self.controls = controls; self.left = left }
    }

    /// One reading of a window. It asks the app about each thing once, reads long lists only where they are in view,
    /// and stops when it takes too long: every question goes to the app and back, and a row out of view costs it the most,
    /// because many apps only make the row when asked.
    final class Reader {
        /// Lists up to this long are read whole.
        static let mostRows = 100
        /// Rows also read at each end of a longer list, since that is where new things arrive.
        static let ends = 3
        static let lists: Set<String> = ["AXTable", "AXOutline", "AXList", "AXGrid"]

        private(set) var left = Left()
        private var nodes: [AXUIElement: Node] = [:], cut: [AXUIElement: [AXUIElement]] = [:]
        private let end: Date?, ends: Int, whole: Bool, sure: Bool
        private var view = CGRect.null

        /// `window`: what is outside it is out of view. `seconds`: how long it may take, or nil for no limit. `whole`: long lists too.
        /// `sure`: checks where every row is, rather than taking the app's word for which are in view.
        init(_ window: AXUIElement? = nil, seconds: Double? = nil, ends: Int = Reader.ends, whole: Bool = false, sure: Bool = false) {
            end = seconds.map { Date().addingTimeInterval($0) }; self.ends = ends; self.whole = whole; self.sure = sure
            if let window { view = node(window).frame }
        }

        func node(_ e: AXUIElement) -> Node {
            if let n = nodes[e] { return n }
            let n = Screen.node(e)
            nodes[e] = n
            return n
        }

        /// Whether to go on, with `waiting` things still to read. Notes it when the end isn't reached.
        func goesOn(_ seen: Int, _ limit: Int, waiting: Bool) -> Bool {
            guard waiting else { return false }
            if seen < limit, end.map({ Date() < $0 }) ?? true { return true }
            left.early = true
            return false
        }

        /// What is inside something, without the rows of a long list that are out of view.
        func inside(_ e: AXUIElement, _ n: Node) -> [AXUIElement] {
            let all = n.children
            guard !whole, all.count > Reader.mostRows, Reader.lists.contains(n.role) else { return all }
            if let c = cut[e] { return c }
            // A table also has columns, which hold the same cells again, and a header.
            let rows = (Screen.attribute(e, "AXRows") as? [AXUIElement]).flatMap { $0.isEmpty ? nil : $0 } ?? all
            guard rows.count > Reader.mostRows else { return all }
            var shown = Set((Screen.attribute(e, "AXVisibleRows") ?? Screen.attribute(e, "AXVisibleChildren")) as? [AXUIElement] ?? [])
            // A list that can't say what is in view: ask each row where it is. That is quick, going into it isn't.
            // Compared with the window, because a list that scrolls can be as tall as all its rows.
            if shown.isEmpty || sure {
                let area = view.isEmpty ? n.frame : view
                for r in rows where goesOn(0, 1, waiting: true) { if area.isEmpty || node(r).frame.intersects(area) { shown.insert(r) } }
            }
            let isRow = Set(rows), keep = Set(Reader.pick(rows.count, shown: rows.indices.filter { shown.contains(rows[$0]) }, ends: ends).map { rows[$0] })
            let out = all.filter { isRow.contains($0) ? keep.contains($0) : node($0).role != "AXColumn" }
            left.of += rows.count; left.rows += rows.count - keep.count
            left.unread += rows.filter { !keep.contains($0) }
            cut[e] = out
            return out
        }

        /// Which rows of a list are chosen, by their place in it. Choosing one often changes nothing else on screen.
        func chosen(_ e: AXUIElement, _ n: Node) -> [Int] {
            guard Reader.lists.contains(n.role), let picked = (Screen.attribute(e, "AXSelectedRows") ?? Screen.attribute(e, "AXSelectedChildren")) as? [AXUIElement] else { return [] }
            return Reader.places(picked, in: n.children) { (Screen.attribute($0, "AXIndex") as? NSNumber)?.intValue }
        }

        /// How many are chosen, and where the first few and the last one are: enough to tell one choice from another, also after "select all".
        static func places<T: Equatable>(_ picked: [T], in all: [T], index: (T) -> Int?) -> [Int] {
            guard let last = picked.last else { return [] }
            return [picked.count] + (picked.prefix(20) + [last]).map { index($0) ?? all.firstIndex(of: $0) ?? -1 }
        }

        /// Which rows of a long list to read: those in view, and a few at each end.
        static func pick(_ rows: Int, shown: [Int], ends: Int) -> [Int] {
            if rows <= mostRows { return Array(0..<rows) }
            return Set(shown + Array(0..<ends) + Array((rows - ends)..<rows)).filter { (0..<rows).contains($0) }.sorted()
        }
    }

    /// The first thing with exactly this name in the rows a reading left out, for as long as `seconds`.
    /// Notes in `left` how many rows it got through.
    static func further(_ name: String, _ left: inout Left, seconds: Double = 10) -> Control? {
        let end = Date().addingTimeInterval(seconds)
        left.searched = 0
        for row in left.unread {
            if Date() > end || Task.isCancelled { break }
            // A row and the cell in it have the same name. The row is the one to press, as in the part that is in view.
            let here = unique(pressables(in: [row], bounds: .null, Reader(whole: true), nodeLimit: 200))
            left.searched += 1
            if let c = Language.exact(name, in: here) { return c }
        }
        return nil
    }
}

extension Language {
    /// Whether something's name has a word of the request in it: "New Message" for "new email".
    static func sharesAWord(_ name: String, _ request: String) -> Bool {
        let n = Words.plain(name), r = Words.plain(request)
        if RiskWords.isJoined(n) || RiskWords.isJoined(r) { let c = Array(n); return c.count > 1 && (0..<(c.count - 1)).contains { r.contains(String(c[$0...($0 + 1)])) } }
        let asked = r.split(separator: " ")
        return n.split(separator: " ").contains { w in w.unicodeScalars.count > 2 && asked.contains { $0.unicodeScalars.count > 2 && ($0.hasPrefix(w) || w.hasPrefix($0)) } }
    }

    /// Whether a request may be the name of a row: "open the Zurich invoice", or just "Zurich invoice". Looking for one
    /// further down a long list takes seconds, so "make it bold" and "put this in the middle" don't wait for that.
    static func mayBeAName(_ step: String) -> Bool {
        let n = norm(clean(step))
        // In another language: only what is pressed or opened by its name.
        if let f = Words.find(step) { return [.press, .open, .start].contains(f.say) }
        if asksToSee(step) { return false }      // "just the ones I marked"
        if n.range(of: #"^(?:click|press|tap|hit|select|choose|pick|open|go to|switch to)\b"#, options: .regularExpression) != nil { return true }
        return n.range(of: "^(?:\(verbs))\\b", options: .regularExpression) == nil
            && n.range(of: #"\b(?:this|that|these|those|it|them|me|my|a|an|some)\b"#, options: .regularExpression) == nil
    }
}
