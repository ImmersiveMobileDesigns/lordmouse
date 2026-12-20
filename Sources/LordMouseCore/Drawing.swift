import AppKit

/// Something LordMouse draws over an app to show the person what it means: a circle, a box or a line on a thing, an arrow,
/// a line of its own, a few words. Only a picture: nothing is pressed or changed, and clicks go straight through it.
/// Everything here is in screen points from the top left, as Accessibility gives them.
public struct Drawing: Identifiable, @unchecked Sendable {
    public enum Shape: String, CaseIterable, Sendable {
        case circle, box, underline, arrow, ink, text
        /// The shape an AI or a person named.
        static func named(_ s: String) -> Shape? {
            switch s.trimmingCharacters(in: .whitespaces).lowercased() {
            case "circle", "ellipse", "oval", "ring": .circle
            case "box", "rectangle", "square", "frame": .box
            case "underline", "line": .underline
            case "arrow", "pointer": .arrow
            case "ink", "freehand", "pen", "draw": .ink
            case "text", "label", "note", "words": .text
            default: nil
            }
        }
    }
    public enum Color: String, CaseIterable, Sendable {
        case amber, red, yellow, green, blue, purple, pink, white, black
        static func named(_ s: String) -> Color? { let n = s.trimmingCharacters(in: .whitespaces).lowercased(); return n == "orange" ? .amber : n == "violet" ? .purple : Color(rawValue: n) }
        public var rgb: (red: Double, green: Double, blue: Double) {
            switch self {
            case .amber: (0.96, 0.68, 0.16)
            case .red: (0.85, 0.12, 0.13)
            case .yellow: (1, 0.86, 0.2)
            case .green: (0.05, 0.49, 0.24)
            case .blue: (0.05, 0.39, 0.86)
            case .purple: (0.5, 0.24, 0.79)
            case .pink: (0.83, 0.13, 0.47)
            case .white: (1, 1, 1)
            case .black: (0.1, 0.09, 0.07)
            }
        }
        /// Words on it are dark, and a line in it needs a dark edge.
        public var isLight: Bool { [.amber, .yellow, .white].contains(self) }
    }

    public let id = UUID()
    public let shape: Shape, color: Color
    /// A few words beside it, or all there is for `text`.
    public let words: String
    /// What it is drawn on. For a line with points of its own, the box around them.
    public private(set) var thing: CGRect
    public private(set) var points: [CGPoint]
    /// The other things around it, so words don't land on them.
    public private(set) var near: [CGRect]
    /// The app it is over.
    public let pid: pid_t
    /// What it goes by: the thing itself, or the one beside a spot or a line, so it moves along when the page scrolls. Nil for the window alone.
    let anchor: Control?
    /// Where that was when it was drawn.
    private let was: CGRect
    /// It is drawn on the anchor itself, not beside it.
    private let isOn: Bool
    private let clips: [AXUIElement]
    private let called: String?
    /// What the app calls it, or nil when it doesn't answer: a busy app isn't one where the thing has gone.
    private static func name(_ c: Control?) -> String? {
        guard let e = c?.ref else { return nil }
        var out: [String] = []
        for n in ["AXTitle", "AXDescription"] {
            var v: CFTypeRef?
            let r = AXUIElementCopyAttributeValue(e, n as CFString, &v)
            guard [.success, .noValue, .attributeUnsupported].contains(r) else { return nil }
            out.append(v as? String ?? "")
        }
        return out.joined(separator: "\n")
    }
    /// On an entry of an open menu.
    public var isOnMenu: Bool { anchor?.isMenu == true }

    /// No more at once than anyone can follow.
    static let most = 12
    /// As many words as fit beside a thing.
    static let mostWords = 80

    public init(_ shape: Shape, on thing: CGRect = .zero, points: [CGPoint] = [], words: String = "", color: Color = .amber, pid: pid_t = 0, by anchor: Control? = nil, isOn: Bool = false, among others: [Control] = []) {
        let box = points.count > 1 ? Self.around(points) : thing
        self.shape = shape; self.color = color; self.words = Self.clean(words); self.points = points; self.thing = box; self.pid = pid
        self.anchor = anchor; self.isOn = isOn && points.isEmpty
        was = anchor.map(\.frame) ?? Screen.window(pid).map { Screen.node($0).frame } ?? .zero
        near = others.filter { $0.visible && !$0.frame.isEmpty && !$0.frame.contains(box) && !box.contains($0.frame) && $0.frame.insetBy(dx: -260, dy: -260).intersects(box) }.prefix(150).map(\.frame)
        var up = anchor?.ref, found: [AXUIElement] = []
        for _ in 0..<25 {
            guard let e = up.flatMap({ Screen.element($0, "AXParent") }) else { break }
            let role = Screen.attribute(e, "AXRole") as? String
            if role == "AXScrollArea" { found.append(e) }
            if role == "AXWindow" || role == "AXApplication" { break }
            up = e
        }
        clips = found; called = isOn ? Self.name(anchor) : nil
    }

    /// One line, without anything that could turn or hide its letters.
    static func clean(_ s: String) -> String {
        let t = String(String.UnicodeScalarView(s.unicodeScalars.filter { u in
            u.value == 0x200C || u.value == 0x200D || ![.control, .format, .privateUse, .surrogate, .unassigned].contains(u.properties.generalCategory) || CharacterSet.whitespacesAndNewlines.contains(u)
        })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return t.count > mostWords ? t.prefix(mostWords - 1).trimmingCharacters(in: .whitespaces) + "…" : t
    }
    static func around(_ p: [CGPoint]) -> CGRect {
        guard let a = p.first else { return .zero }
        let r = p.reduce(CGRect(origin: a, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
        return CGRect(x: r.minX, y: r.minY, width: max(1, r.width), height: max(1, r.height))
    }

    // MARK: where it belongs now

    public enum Now: Equatable, Sendable {
        /// Its thing is in view, here.
        case at(CGRect)
        /// Out of view for now: scrolled away, or behind another window. It may come back.
        case scrolled, behind
        /// The thing is no longer there.
        case gone
    }
    /// Asks the app where the thing is. A page scrolls and a window moves without anyone saying so.
    public func now() -> Now {
        // An app that has quit answers no better than one that is busy.
        if pid > 0, kill(pid, 0) != 0, errno == ESRCH { return .gone }
        let r: CGRect
        if let anchor, anchor.ref != nil {
            // A long list may use the same row again for something else.
            guard let f = Screen.nowAt(anchor) else { return .gone }
            if let called, let name = Self.name(anchor), name != called { return .gone }
            r = f
        } else {
            guard let w = Screen.window(pid).map({ Screen.node($0).frame }) else { return Self.hides(thing, pid) ?? .at(was) }
            // Only the window to go by: once that has another size, what is in it is somewhere else.
            let home = anchor?.seen?.window ?? was
            if abs(w.width - home.width) > 2 || abs(w.height - home.height) > 2 { return .gone }
            r = was.offsetBy(dx: w.minX - home.minX, dy: w.minY - home.minY)
        }
        let here = moved(to: r).thing
        for c in clips { let f = Screen.node(c).frame; if !f.isEmpty, !Self.mostly(here, in: f) { return .scrolled } }
        return Self.hides(here, pid) ?? .at(r)
    }
    /// Where its thing was when it was drawn.
    public var start: Now { .at(was) }
    /// The same with its thing at another place.
    public func moved(to r: CGRect) -> Drawing {
        guard r != was else { return self }
        var d = self
        let x = r.minX - was.minX, y = r.minY - was.minY
        d.thing = isOn ? r : thing.offsetBy(dx: x, dy: y)
        d.points = points.map { CGPoint(x: $0.x + x, y: $0.y + y) }
        d.near = near.map { $0.offsetBy(dx: x, dy: y) }
        return d
    }

    /// Brings its thing to the middle of the list it is in, with the list's own scroll bar.
    private func scroll() -> Bool {
        guard let area = clips.first, let bar = Screen.element(area, "AXVerticalScrollBar") else { return false }
        // Its contents are the whole page, or everything on it.
        let view = Screen.node(area).frame, whole = ((Screen.attribute(area, "AXContents") as? [AXUIElement]) ?? []).prefix(500).map { Screen.node($0).frame }.filter { !$0.isEmpty }.reduce(CGRect.null) { $0.union($1) }
        guard !whole.isNull, whole.height > view.height else { return false }
        Hands.setBar(bar, min(max((thing.midY - whole.minY - view.height / 2) / (whole.height - view.height), 0), 1))
        return true
    }

    public struct Window: Sendable {
        let pid: pid_t, frame: CGRect, layer: Int, alpha: Double
        init(pid: pid_t, frame: CGRect, layer: Int = 0, alpha: Double = 1) { self.pid = pid; self.frame = frame; self.layer = layer; self.alpha = alpha }
        /// What is on screen, the front one first. macOS tells this without any permission.
        static func all() -> [Window] {
            ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).compactMap { w in
                guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
                return Window(pid: pid, frame: r, layer: w[kCGWindowLayer as String] as? Int ?? 0, alpha: w[kCGWindowAlpha as String] as? Double ?? 1)
            }
        }
    }
    /// Tests put their own here.
    nonisolated(unsafe) public static var windows: @Sendable () -> [Window] = { Window.all() }
    #if DEBUG
    /// For a test's own windows, which are there but not to be seen.
    public static func onlyWindows(of pids: Set<pid_t>) { windows = { Window.all().filter { pids.contains($0.pid) && $0.layer == 0 }.map { Window(pid: $0.pid, frame: $0.frame) } } }
    #endif

    private static func mostly(_ r: CGRect, in room: CGRect) -> Bool { let i = r.intersection(room); return !i.isNull && i.width * i.height >= r.width * r.height * 0.5 }
    /// Why the person can't see this part of the app right now: it is in none of its windows, or another window is over it. Nil when they can.
    static func hides(_ r: CGRect, _ pid: pid_t) -> Now? {
        let all = windows(), mid = CGPoint(x: r.midX, y: r.midY)
        guard let home = all.firstIndex(where: { $0.pid == pid && $0.frame.contains(mid) }) else { return all.contains { $0.pid == pid && $0.layer == 0 } ? .scrolled : .behind }
        // LordMouse's own bar and marks float over everything, and so do the clear layers of some tools.
        return all[..<home].contains { $0.layer == 0 && $0.alpha > 0.05 && ($0.frame.contains(mid) || mostly(r, in: $0.frame)) } ? .behind : nil
    }
    /// The drawing once its thing can be seen, or why it can't. What is only scrolled away is scrolled into view, where the app
    /// does that. `front`: the app may be brought to the front for it.
    static func inView(front: Bool, _ make: () -> Drawing?) async -> (Drawing?, Now) {
        guard var d = make() else { return (nil, .gone) }
        var now = d.now()
        func again(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)); if let new = make() { d = new; now = new.now() } else { now = .gone } }
        if now == .behind, front, !Behind.on, let app = NSRunningApplication(processIdentifier: d.pid) { app.activate(); await again(300) }
        if now == .scrolled, d.isOn, let e = d.anchor?.ref, AXUIElementPerformAction(e, "AXScrollToVisible" as CFString) == .success { await again(300) }
        if now == .scrolled, d.isOn, d.scroll() { await again(300) }
        if case .at = now { return (d, now) }
        return (nil, now)
    }

    /// The listed thing a spot or a line belongs with: the one it is in or on, else the nearest.
    static func beside(_ r: CGRect, _ all: some Collection<Control>) -> Control? {
        func away(_ f: CGRect) -> CGFloat { hypot(max(f.minX - r.maxX, r.minX - f.maxX, 0), max(f.minY - r.maxY, r.minY - f.maxY, 0)) }
        return all.filter { $0.ref != nil && $0.visible && !$0.isMenu && !$0.frame.isEmpty }.min { a, b in
            let x = away(a.frame), y = away(b.frame)
            return x != y ? x < y : a.frame.width * a.frame.height < b.frame.width * b.frame.height
        }
    }

    // MARK: how it looks

    /// One drawing, ready to be put on screen.
    public struct Placed: Identifiable, Equatable, Sendable {
        public let id: UUID, color: Color, words: String
        /// The lines it is made of, in the order they are drawn.
        public let lines: [[CGPoint]]
        /// Where its words go.
        public let label: CGRect?
    }
    /// Everything that is drawn, laid out so that words and arrows cover as little as they can.
    public struct Layout: Equatable, Sendable {
        public var marks: [Placed] = []
        /// The button that takes it all away.
        public var clear: CGRect?
        public init() {}
    }

    /// `screens`: where there is room. `avoid`: what must stay free, like LordMouse's own bar. `size`: how big some words are.
    public static func layout(_ all: [Drawing], screens: [CGRect], avoid: [CGRect] = [], clear button: CGFloat = 26, size: (String) -> CGSize) -> Layout {
        var out = Layout(), taken = avoid + all.map(\.thing)
        func screen(_ r: CGRect) -> CGRect? { screens.max { a, b in area(a.intersection(r)) < area(b.intersection(r)) }.flatMap { $0.intersects(r) ? $0 : nil } }
        func cost(_ r: CGRect, _ busy: [CGRect], _ room: CGRect) -> CGFloat {
            taken.reduce(0) { $0 + area($1.intersection(r)) } * 20 + busy.reduce(0) { $0 + area($1.intersection(r)) } + (area(r) - area(r.intersection(room))) * 60
        }
        for d in all {
            guard let room = screen(d.thing)?.insetBy(dx: 8, dy: 8) else { continue }
            let words = d.words.isEmpty ? nil : size(d.words)
            var lines = d.lines(in: room), label: CGRect?
            if d.shape == .arrow, d.points.isEmpty {
                let ways = arrows(to: d.thing, words: words)
                // The first ways look best, so a later one has to be clearly better.
                guard let best = ways.enumerated().min(by: { a, b in a.element.takes.reduce(CGFloat(a.offset) * 60) { $0 + cost($1, d.near, room) } < b.element.takes.reduce(CGFloat(b.offset) * 60) { $0 + cost($1, d.near, room) } })?.element else { continue }
                lines = arrow([best.tail, best.tip]); label = best.label
            } else if let words {
                let around = lines.isEmpty ? d.thing : Self.around(lines.flatMap { $0 }).union(d.thing)
                let places = d.shape == .arrow ? [spot(words, at: d.points[0], from: d.points[1])] : beside(around, words)
                label = places.enumerated().min { a, b in cost(a.element, d.near, room) + CGFloat(a.offset) * 60 < cost(b.element, d.near, room) + CGFloat(b.offset) * 60 }?.element
            }
            label = label.map { held($0, in: room) }
            if lines.isEmpty, label == nil { continue }
            taken += [label].compactMap { $0 } + (d.shape == .arrow ? [Self.around(lines.flatMap { $0 })] : [])
            out.marks.append(Placed(id: d.id, color: d.color, words: d.words, lines: lines, label: label))
        }
        let drawn = out.marks.flatMap { $0.lines.map(Self.around) + [$0.label].compactMap { $0 } }
        if let first = drawn.first, let room = screen(first)?.insetBy(dx: 4, dy: 4) {
            taken += drawn
            let whole = drawn.filter { $0.intersects(room) }.reduce(first) { $0.union($1) }, side = CGSize(width: button, height: button)
            // The corners first, the top right one before all.
            let places = [CGPoint(x: whole.maxX + 2, y: whole.minY - button - 2), CGPoint(x: whole.maxX + 4, y: whole.minY), CGPoint(x: whole.minX - button - 2, y: whole.minY - button - 2), CGPoint(x: whole.maxX + 2, y: whole.maxY + 2),
                          CGPoint(x: whole.minX - button - 2, y: whole.maxY + 2), CGPoint(x: room.maxX - button, y: room.minY)].map { CGRect(origin: $0, size: side) }
            out.clear = places.enumerated().min { a, b in cost(a.element, all.flatMap(\.near), room) + CGFloat(a.offset) * 60 < cost(b.element, all.flatMap(\.near), room) + CGFloat(b.offset) * 60 }.map { held($0.element, in: room) }
        }
        return out
    }
    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
    private static func held(_ r: CGRect, in room: CGRect) -> CGRect {
        CGRect(x: max(room.minX, min(r.minX, room.maxX - r.width)), y: max(room.minY, min(r.minY, room.maxY - r.height)), width: r.width, height: r.height)
    }

    /// The places for words beside something, the best ones first.
    static func beside(_ r: CGRect, _ s: CGSize) -> [CGRect] {
        let g: CGFloat = 7, x = r.midX - s.width / 2, y = r.midY - s.height / 2
        return [CGPoint(x: r.maxX + g, y: y), CGPoint(x: x, y: r.maxY + g), CGPoint(x: x, y: r.minY - g - s.height), CGPoint(x: r.minX - g - s.width, y: y),
                CGPoint(x: r.minX, y: r.maxY + g), CGPoint(x: r.minX, y: r.minY - g - s.height), CGPoint(x: r.maxX - s.width, y: r.maxY + g), CGPoint(x: r.maxX - s.width, y: r.minY - g - s.height),
                CGPoint(x: r.maxX + g, y: r.maxY + g), CGPoint(x: r.maxX + g, y: r.minY - g - s.height)].map { CGRect(origin: $0, size: s) }
    }
    /// Words at the end of a line that goes on to `next`: on the other side of that end.
    private static func spot(_ s: CGSize, at p: CGPoint, from next: CGPoint) -> CGRect {
        let far = max(hypot(p.x - next.x, p.y - next.y), 1), u = CGPoint(x: (p.x - next.x) / far, y: (p.y - next.y) / far)
        return CGRect(x: p.x + u.x * (s.width / 2 + 7) - s.width / 2, y: p.y + u.y * (s.height / 2 + 7) - s.height / 2, width: s.width, height: s.height)
    }

    /// The ways an arrow can come to a thing, with its words at its tail.
    private static func arrows(to r: CGRect, words: CGSize?) -> [(tip: CGPoint, tail: CGPoint, label: CGRect?, takes: [CGRect])] {
        [(1.0, 1.0), (-1, 1), (1, -1), (-1, -1), (0, 1), (1, 0), (0, -1), (-1, 0)].map { x, y in
            let far = hypot(x, y), u = CGPoint(x: x / far, y: y / far)
            // Out from the middle to just past the edge.
            let out = min(u.x == 0 ? .infinity : r.width / 2 / abs(u.x), u.y == 0 ? .infinity : r.height / 2 / abs(u.y)) + 7
            let tip = CGPoint(x: r.midX + u.x * out, y: r.midY + u.y * out), tail = CGPoint(x: tip.x + u.x * 62, y: tip.y + u.y * 62)
            let label = words.map { spot($0, at: tail, from: tip) }
            let shaft = [0.3, 0.65, 1].map { t in CGRect(x: tip.x + (tail.x - tip.x) * t - 7, y: tip.y + (tail.y - tip.y) * t - 7, width: 14, height: 14) }
            return (tip, tail, label, shaft + [label].compactMap { $0 })
        }
    }

    /// From just past the edge of one thing to just before another.
    static func between(_ a: CGRect, _ b: CGRect) -> [CGPoint] {
        func edge(_ r: CGRect, _ to: CGRect) -> CGPoint {
            let x = to.midX - r.midX, y = to.midY - r.midY, far = max(hypot(x, y), 1), u = CGPoint(x: x / far, y: y / far)
            let out = min(u.x == 0 ? .infinity : r.width / 2 / abs(u.x), u.y == 0 ? .infinity : r.height / 2 / abs(u.y), far / 2) + 5
            return CGPoint(x: r.midX + u.x * out, y: r.midY + u.y * out)
        }
        return [edge(a, b), edge(b, a)]
    }

    /// The lines of a shape whose place is known, all of them in the room there is.
    func lines(in room: CGRect) -> [[CGPoint]] {
        func hold(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x, room.minX), room.maxX), y: min(max(p.y, room.minY), room.maxY)) }
        func out(_ x: CGFloat, _ y: CGFloat) -> CGRect { let a = hold(CGPoint(x: thing.minX - x, y: thing.minY - y)), b = hold(CGPoint(x: thing.maxX + x, y: thing.maxY + y)); return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y) }
        switch shape {
        case .circle:
            let (a, b) = Self.oval(max(1, thing.width / 2), max(1, thing.height / 2)), r = out(a - thing.width / 2, b - thing.height / 2)
            // From the top left, once round, as a hand would.
            return [(0...96).map { i in let t = 2 * .pi * (Double(i) / 96 - 0.36); return CGPoint(x: r.midX + r.width / 2 * cos(t), y: r.midY + r.height / 2 * sin(t)) }]
        case .box:
            let r = out(6, 6), k = min(7, r.width / 2, r.height / 2)
            let corners = [(r.maxX - k, r.minY + k, -0.25), (r.maxX - k, r.maxY - k, 0), (r.minX + k, r.maxY - k, 0.25), (r.minX + k, r.minY + k, 0.5)]
            return [[CGPoint(x: r.minX + k, y: r.minY)] + corners.flatMap { x, y, from in (0...8).map { i in let t = 2 * .pi * (from + 0.25 * Double(i) / 8); return CGPoint(x: x + k * cos(t), y: y + k * sin(t)) } }]
        case .underline: return [[hold(CGPoint(x: thing.minX, y: thing.maxY + 3)), hold(CGPoint(x: thing.maxX, y: thing.maxY + 3))]]
        case .arrow: return Self.arrow(points.map(hold)).map { $0.map(hold) }
        case .ink: let line = Self.smooth(points.map(hold)).map(hold); return line.count > 1 ? [line] : []
        case .text: return []
        }
    }

    /// Half the width and height of an oval with a box's corners inside it: close along its long side, and never far too tall for it.
    static func oval(_ w: CGFloat, _ h: CGFloat) -> (CGFloat, CGFloat) {
        if h > w { let (b, a) = oval(h, w); return (a, b) }
        let a = w + min(max(w * 0.12, 9), 34), b = max(h / (1 - pow(w / a, 2)).squareRoot(), h + 6), most = 2.0.squareRoot() * h + 14
        return b <= most ? (a, b) : (max(a, w / (1 - pow(h / most, 2)).squareRoot()), most)
    }

    /// A line through every point with a head at its end. Between two points it is a little bent, as a hand would draw it.
    static func arrow(_ p: [CGPoint]) -> [[CGPoint]] {
        guard p.count > 1, let a = p.first, let tip = p.last else { return [] }
        let line = p.count > 2 ? smooth(p) : (0...20).map { i -> CGPoint in
            let t = Double(i) / 20, bend = 0.36 * t * (1 - t)
            return CGPoint(x: a.x + (tip.x - a.x) * t + (tip.y - a.y) * bend, y: a.y + (tip.y - a.y) * t - (tip.x - a.x) * bend)
        }
        let long = zip(line, line.dropFirst()).reduce(0) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
        guard line.count > 1, long > 4 else { return [] }
        // The head lies along the last stretch, not only the last bit of it.
        let from = line.last { hypot($0.x - tip.x, $0.y - tip.y) >= min(12, long / 3) } ?? a, turn = atan2(tip.y - from.y, tip.x - from.x), size = min(17, long * 0.45)
        func side(_ by: Double) -> CGPoint { CGPoint(x: tip.x - size * cos(turn + by), y: tip.y - size * sin(turn + by)) }
        return [line, [side(0.5), tip, side(-0.5)]]
    }

    /// A smooth line through every point, which never swings out far between two of them.
    static func smooth(_ given: [CGPoint]) -> [CGPoint] {
        let p = given.reduce(into: [CGPoint]()) { if let l = $0.last, hypot(l.x - $1.x, l.y - $1.y) < 1 { return }; $0.append($1) }
        guard p.count > 1 else { return [] }
        var line = [p[0]]
        for i in 0..<p.count - 1 {
            let b = p[i], c = p[i + 1], a = p[max(0, i - 1)], d = p[min(p.count - 1, i + 2)], far = hypot(c.x - b.x, c.y - b.y)
            func lean(_ from: CGPoint, _ to: CGPoint) -> CGPoint { let x = (to.x - from.x) / 2, y = (to.y - from.y) / 2, l = hypot(x, y), k = l > far ? far / l : 1; return CGPoint(x: x * k, y: y * k) }
            let u = lean(a, c), v = lean(b, d)
            for k in 1...24 {
                let t = Double(k) / 24, t2 = t * t, t3 = t2 * t
                func at(_ b: CGFloat, _ c: CGFloat, _ u: CGFloat, _ v: CGFloat) -> CGFloat { (2 * t3 - 3 * t2 + 1) * b + (t3 - 2 * t2 + t) * u + (3 * t2 - 2 * t3) * c + (t3 - t2) * v }
                line.append(CGPoint(x: at(b.x, c.x, u.x, v.x), y: at(b.y, c.y, u.y, v.y)))
            }
        }
        return line
    }
}
