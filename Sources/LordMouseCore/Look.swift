import AppKit
import ApplicationServices

/// The full look at an app's window, for the AI: every control, and also what isn't a standard named control but can
/// still be acted on: a button with only an icon, a clickable area like a message in a chat, a picture, plain text.
extension Screen {
    /// What a button the app didn't name is called. What follows says what is nearest to it.
    public static let noName = "(no name)"
    /// A window's red button. macOS gives it no name, and pressing it closes the window.
    static let redButton = "Close window (red button)"
    static func isRed(_ n: Node) -> Bool { n.subrole == "AXCloseButton" }
    /// What a box to type in is called when the app gave it no name.
    static let textBox = "the text box"
    static let textArea = "Text area"
    /// How many plain text lines the list carries at most: the first and last halves, since either end can matter.
    static let mostTexts = 120
    /// How many unnamed things are asked whether they can be pressed. Each question goes to the app and takes time.
    static let mostAsked = 500

    public struct View: Sendable {
        public var controls: [Control] = []
        /// How many of them are in something open on top of the window: a menu, a sheet or a popover.
        public var onTop = 0
        /// A browser that has described nothing of its page yet.
        public var pageUnread = false
        /// What wasn't read, like the rows of a long list that are out of view.
        public var left = Left()
        public init(controls: [Control] = [], onTop: Int = 0, pageUnread: Bool = false, left: Left = Left()) { self.controls = controls; self.onTop = onTop; self.pageUnread = pageUnread; self.left = left }
    }

    /// Everything that can be seen or acted on in the app's front window, what is open on top of it first.
    public static func everything(_ pid: pid_t, nodeLimit: Int = 6000, seconds: Double = 5) async -> View {
        if isChromium(pid) { for _ in 0..<20 { if pageIsReady(pid) || Task.isCancelled { break }; try? await Task.sleep(for: .milliseconds(150)) } }
        guard let win = window(pid) else { return View() }
        let reader = Reader(win, seconds: seconds)
        var walk = Walk(limit: nodeLimit, reader)
        let bounds = reader.node(win).frame
        var main = walk.list(win, bounds: bounds)
        // What the app has open on top comes first: a menu's entries, a sheet's buttons.
        var top: [Control] = []
        for m in openMenus(pid, found: walk.menus) { top += entries(of: m) }
        var i = 0
        while i < walk.tops.count { top += walk.list(walk.tops[i], bounds: node(walk.tops[i]).frame); i += 1 }
        let count = top.count
        main = top + main
        // The same thing reached twice is listed once.
        var seen = Set<String>()
        main = main.filter { seen.insert("\($0.role)|\($0.label)|\(Int($0.frame.minX))|\(Int($0.frame.minY))|\(Int($0.frame.width))").inserted }
        return View(controls: nameOnce(main), onTop: count, pageUnread: isChromium(pid) && !pageIsReady(pid), left: reader.left)
    }

    struct Walk {
        let limit: Int, reader: Reader
        var seen = 0, asked = 0
        /// Menus, and sheets and popovers, met inside the window. They are listed apart, before the rest.
        var menus: [AXUIElement] = [], tops: [AXUIElement] = []
        init(limit: Int, _ reader: Reader) { self.limit = limit; self.reader = reader }

        mutating func list(_ root: AXUIElement, bounds: CGRect) -> [Control] {
            let area = max(1, bounds.width * bounds.height)
            var stack: [(AXUIElement, CGRect)] = [(root, bounds)], found: [Control] = [], first = true
            while reader.goesOn(seen, limit, waiting: !stack.isEmpty), let (e, clip) = stack.popLast() {
                seen += 1
                let n = reader.node(e), frame = n.frame
                if !first {
                    if n.role == "AXMenu" { menus.append(e); continue }
                    if n.role == "AXSheet" || n.role == "AXPopover" { tops.append(e); continue }
                }
                first = false
                if n.role == "AXMenuBar" { continue }
                if frame.width >= 1, frame.height >= 1, let c = control(e, n, frame, clip: clip, area: area) { found.append(c) }
                // What is scrolled out of its own list isn't in view, even where the window goes on.
                var inner = clip
                if n.role == "AXScrollArea", frame.width > 1, frame.height > 1 { inner = clip.isEmpty ? frame : clip.intersection(frame) }
                if inner.isNull { inner = CGRect(x: -1e6, y: -1e6, width: 1, height: 1) }
                for k in reader.inside(e, n).reversed() { stack.append((k, inner)) }
            }
            var list = Screen.tidyList(found, area: area)
            Screen.byNeighbour(&list)
            return list
        }

        mutating func pressable(_ e: AXUIElement) -> Bool {
            guard asked < Screen.mostAsked else { return false }
            asked += 1
            var acts: CFArray?
            AXUIElementCopyActionNames(e, &acts)
            return ((acts as? [String]) ?? []).contains { $0 == "AXPress" || $0 == "AXOpen" }
        }

        mutating func control(_ e: AXUIElement, _ n: Node, _ frame: CGRect, clip: CGRect, area: CGFloat) -> Control? {
            let visible = frame.height > 1 && (clip.isEmpty || frame.intersects(clip))
            let secure = n.subrole == "AXSecureTextField"
            if Screen.pressable.contains(n.role) {
                let role = n.subrole == "AXSearchField" ? "SearchField" : String(n.role.dropFirst(2))
                var label = Screen.name(n, id: false, reader)
                if label.isEmpty {
                    if Control.fieldRoles.contains(role) { label = Screen.textArea }
                    else if Screen.isRed(n) { label = Screen.redButton }
                    // A row or cell with nothing in it is only spacing, and what is out of view and nameless is no use.
                    else if ["Row", "Cell"].contains(role) || !visible || !n.enabled { return nil }
                    else { label = Screen.hint(n.string(11)) ?? Screen.noName }
                }
                return Control(ref: e, role: role, label: label, value: secure ? "" : String(n.value.prefix(60)), frame: frame, secure: secure, enabled: n.enabled, visible: visible)
            }
            guard visible, !secure, n.enabled else { return nil }
            let words = Screen.tidy(n.role == "AXStaticText" ? (n.value.isEmpty ? n.string(2) : n.value) : n.string(2).isEmpty ? n.string(3) : n.string(2))
            switch n.role {
            case "AXStaticText", "AXImage", "AXGroup", "AXUnknown", "AXGenericElement", "AXHeading", "AXLayoutItem":
                // A whole pane that happens to be clickable isn't a thing to press.
                if n.role != "AXHeading", frame.width * frame.height <= area * 0.35, pressable(e) {
                    let label = words.isEmpty ? Screen.tidy(Screen.text(in: n.children, reader)) : words
                    if !label.isEmpty { return Control(ref: e, role: "Item", label: label, frame: frame) }
                    // Small and wordless: an icon acting as a button.
                    if frame.width <= 72, frame.height <= 72 { return Control(ref: e, role: "Button", label: Screen.hint(n.string(11)) ?? Screen.noName, frame: frame) }
                    return nil
                }
                if words.isEmpty { return nil }
                if n.role == "AXStaticText" || (n.role == "AXHeading" && n.children.isEmpty) { return Control(ref: e, role: "Text", label: words, frame: frame) }
                return n.role == "AXImage" ? Control(ref: e, role: "Image", label: words, frame: frame) : nil
            default: return nil
            }
        }
    }

    /// Menus the app has open now: a shortcut menu, a drop-down's choices. Never the closed ones, which have no size.
    static func openMenus(_ pid: pid_t, found: [AXUIElement] = []) -> [AXUIElement] {
        let app = application(pid)
        var all = found + node(app).children.filter { node($0).role == "AXMenu" }
        // The entry the pointer or the arrow keys are on knows which menu it is in.
        var up = element(app, "AXFocusedUIElement")
        for _ in 0..<4 { guard let e = up else { break }; if node(e).role == "AXMenu" { all.append(e); break }; up = element(e, "AXParent") }
        var out: [AXUIElement] = []
        for m in all where node(m).frame.width > 1 && !out.contains(where: { CFEqual($0, m) }) { out.append(m) }
        return out
    }

    /// An open menu's entries, and those of a submenu open beside it.
    static func entries(of menu: AXUIElement, depth: Int = 0) -> [Control] {
        var out: [Control] = []
        for k in node(menu).children {
            let n = node(k), title = tidy(n.string(2).isEmpty ? n.string(3) : n.string(2))
            if title.isEmpty || n.frame.width <= 1 { continue }
            out.append(Control(ref: k, role: "MenuItem", label: title, frame: n.frame, enabled: n.enabled))
            if depth < 2, let sub = n.children.first, node(sub).frame.width > 1 { out += entries(of: sub, depth: depth + 1) }
        }
        return out
    }

    /// The developer's own name for an unnamed button, when it reads like words: "closeButton", not "_NS:41".
    static func hint(_ id: String) -> String? {
        let id = id.trimmingCharacters(in: .whitespaces)
        guard !id.isEmpty, id.count <= 40, !id.contains(":"), !id.contains(where: \.isNumber), id.filter(\.isLetter).count * 2 >= id.count else { return nil }
        let words = tidy(String(id.map { $0.isLetter ? $0 : " " }).split(separator: " ").joined(separator: " "))
        return words.isEmpty ? nil : "\(noName) \(words)"
    }

    static func inside(_ a: CGRect, _ b: CGRect) -> Bool { b.insetBy(dx: -2, dy: -2).contains(a) }

    /// Two "Delete" buttons become "Delete" and "Delete #2", so a name always means one thing.
    /// Real controls get their names first, plain text and pictures after: a caption never takes its control's name.
    static func nameOnce(_ list: [Control]) -> [Control] {
        var list = list, count: [String: Int] = [:]
        for plain in [false, true] {
            for i in list.indices where list[i].isPlain == plain {
                let k = (count[list[i].label] ?? 0) + 1
                count[list[i].label] = k
                if k > 1 { list[i].label += " #\(k)" }
            }
        }
        return list
    }

    /// A button the app didn't name is described by the named thing nearest to it: "(no name) by hii 12:34 PM".
    /// Things on the same line count as nearer, since a message's or row's own buttons sit beside it.
    static func byNeighbour(_ list: inout [Control]) {
        let named = list.filter { !$0.label.hasPrefix(noName) && $0.visible && !$0.frame.isEmpty && $0.frame.width * $0.frame.height < 400_000 }
        for i in list.indices where list[i].label == noName {
            let x = list[i].frame.midX, y = list[i].frame.midY
            func away(_ r: CGRect) -> CGFloat { max(r.minX - x, x - r.maxX, 0) + 3 * max(r.minY - y, y - r.maxY, 0) }
            if let near = named.map({ ($0.label, away($0.frame)) }).filter({ $0.1 <= 240 }).min(by: { $0.1 < $1.1 }) { list[i].label = "\(noName) by \(near.0.prefix(32))" }
        }
    }

    /// Drops what only repeats something else in the list.
    static func tidyList(_ found: [Control], area: CGFloat) -> [Control] {
        // A clickable area wrapped in other clickable areas that say the same: keep the innermost, where a click lands best.
        let items = found.enumerated().filter { $0.element.role == "Item" }
        let wraps = Set(items.filter { a in items.contains { b in b.offset != a.offset && b.element.label == a.element.label && inside(b.element.frame, a.element.frame)
            && b.element.frame.width * b.element.frame.height < a.element.frame.width * a.element.frame.height } }.map(\.offset))
        // Text that is the wording of a listed control or item: pressing that is the way to it.
        let covers = found.enumerated().filter { !$0.element.isPlain && !wraps.contains($0.offset) && $0.element.visible && $0.element.frame.width * $0.element.frame.height <= area * 0.35 }.map(\.element.frame)
        // Text that only repeats a control's name is its caption ("Name" beside the Name box).
        let names = Set(found.filter { !$0.isPlain }.map { Language.norm($0.label) })
        // A clickable area that only wraps one named control and says the same: the control is the thing to press.
        let real = found.filter { !$0.isPlain && $0.role != "Item" }
        var kept = found.enumerated().filter { i, c in
            if wraps.contains(i) { return false }
            if c.role == "Text", covers.contains(where: { inside(c.frame, $0) }) || names.contains(Language.norm(c.label)) { return false }
            return !(c.role == "Item" && real.contains { $0.label == c.label && inside($0.frame, c.frame) })
        }.map(\.element)
        let texts = kept.filter { $0.role == "Text" }.count
        if texts > mostTexts {
            var seen = 0
            kept = kept.filter { c in if c.role != "Text" { return true }; seen += 1; return seen <= mostTexts / 2 || seen > texts - mostTexts / 2 }
        }
        return kept
    }

    /// Waits until the window stops changing, or the time is up.
    public static func calm(_ pid: pid_t, ms: Int) async {
        let end = Date().addingTimeInterval(Double(ms) / 1000)
        var last = prints(pid), still = 0
        while Date() < end {
            try? await Task.sleep(for: .milliseconds(120))
            if Task.isCancelled { return }
            let now = prints(pid)
            // Three looks with the same things to use in the same places, while only words change, is as still as a chat being written in gets.
            still = now.bones == last.bones ? still + 1 : 0
            if now.all == last.all || still >= 2 { return }
            last = now
        }
    }

    /// Where something is right now, or nil when the app has taken it away since it was read.
    public static func nowAt(_ c: Control) -> CGRect? {
        guard let ref = c.ref else { return c.frame }
        var v: CFTypeRef?
        if AXUIElementCopyAttributeValue(ref, kAXRoleAttribute as CFString, &v) == .invalidUIElement { return nil }
        let f = node(ref).frame
        return f.isEmpty ? c.frame : f
    }

    /// The same thing under the name it has right now, when that isn't the one it was read with: a page can turn "Continue"
    /// into "Pay now" while a question waits. Nil when nothing has changed.
    static func renamed(_ c: Control) -> Control? {
        guard let ref = c.ref, !c.isField else { return nil }
        let n = node(ref), title = tidy(n.string(2).isEmpty ? n.string(3) : n.string(2))
        // Put together the way it was when it was read.
        if c.isMenu { return c.renamed(to: title) }
        if pressable.contains(n.role) {
            let now = name(n, id: false), id = now.isEmpty ? name(n) : ""
            if now.isEmpty, isRed(n) { return c.renamed(to: redButton) }
            return c.renamed(to: !id.isEmpty && c.label.hasPrefix(id) ? id : now)
        }
        let words = n.role == "AXStaticText" && !n.value.isEmpty ? tidy(n.value) : title
        return c.renamed(to: words.isEmpty ? tidy(text(in: n.children)) : words)
    }

    /// Whether something is part of a web page, in a browser or in an app made of web pages.
    static func isWeb(_ e: AXUIElement) -> Bool {
        var up: AXUIElement? = e
        for _ in 0..<60 { guard let n = up else { return false }; if attribute(n, "AXRole") as? String == "AXWebArea" { return true }; up = element(n, "AXParent") }
        return false
    }
    /// The page this is in, the outermost one: a page can hold others.
    static func webArea(of e: AXUIElement) -> AXUIElement? { pageNow(of: e).page }
    /// `busy`: the app didn't answer on the way, so it may be in one that isn't told of here.
    static func pageNow(of e: AXUIElement) -> (page: AXUIElement?, busy: Bool) {
        var up: AXUIElement? = e, page: AXUIElement?
        for _ in 0..<60 {
            guard let n = up else { break }
            var role: CFTypeRef?, parent: CFTypeRef?
            if AXUIElementCopyAttributeValue(n, "AXRole" as CFString, &role) == .cannotComplete { return (page, true) }
            if role as? String == "AXWebArea" { page = n }
            if AXUIElementCopyAttributeValue(n, "AXParent" as CFString, &parent) == .cannotComplete { return (page, true) }
            up = parent.flatMap { CFGetTypeID($0) == AXUIElementGetTypeID() ? ($0 as! AXUIElement) : nil }
        }
        return (page, false)
    }

    static func focused(_ pid: pid_t) -> AXUIElement? { element(application(pid), "AXFocusedUIElement") }
}

extension Control {
    /// This under another name, or nil when `now` is the name it already has. Without a name it becomes "(no name)", which asks.
    func renamed(to now: String) -> Control? {
        if isField { return nil }      // pressing a box only puts the cursor in it
        let was = label.replacingOccurrences(of: #" #\d+$"#, with: "", options: .regularExpression)      // "Reply #2" is the second Reply
        if label.hasPrefix(Screen.noName) ? now.isEmpty : [label, was].contains(now) || (isMenu && [label, was].contains { $0.hasSuffix(" > " + now) }) { return nil }
        let path = isMenu ? label.components(separatedBy: " > ").dropLast() : []
        return Control(ref: ref, role: role, label: (path + [now.isEmpty ? Screen.noName : now]).joined(separator: " > "), value: value, frame: frame, secure: secure, enabled: enabled, visible: visible)
    }

    /// Words or a picture rather than something to press.
    public var isPlain: Bool { role == "Text" || role == "Image" }

    /// What to call it when the app gave it no name, in words people use: "a menu", not macOS's own "a popupbutton".
    var kindInWords: String {
        switch role {
        case "Button": Said("a button").words
        case "Link": Said("a link").words
        case "Slider": Said("a slider").words
        case "Tab": Said("a tab").words
        case "Switch": Said("a switch").words
        case "CheckBox": Said("a checkbox").words
        case "PopUpButton", "MenuButton": Said("a menu").words
        case "RadioButton": Said("an option").words
        case "DisclosureTriangle": Said("an arrow").words
        default: Said("something").words
        }
    }
}
