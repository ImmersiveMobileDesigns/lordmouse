import AppKit
import ApplicationServices

/// One thing the user could press or type into, as the app itself describes it.
public struct Control: @unchecked Sendable {
    public let ref: AXUIElement?
    public let role: String          // "Button", "TextField", "MenuItem" ...
    public var label: String         // unique within a screen
    public let value: String
    public let frame: CGRect
    public let secure: Bool
    public let enabled: Bool
    public let visible: Bool         // false when scrolled out of view; it can still be pressed
    public var isField: Bool { Control.fieldRoles.contains(role) }
    public var isMenu: Bool { role == "MenuItem" }
    /// Last part of a menu path: "File > Export as PDF" -> "Export as PDF"
    public var leaf: String { isMenu ? (label.components(separatedBy: " > ").last ?? label) : label }

    static let fieldRoles: Set<String> = ["TextField", "TextArea", "SearchField", "ComboBox"]

    public init(ref: AXUIElement? = nil, role: String, label: String, value: String = "", frame: CGRect = .zero, secure: Bool = false, enabled: Bool = true, visible: Bool = true) {
        self.ref = ref; self.role = role; self.label = label; self.value = value; self.frame = frame; self.secure = secure; self.enabled = enabled; self.visible = visible
    }
}

/// Reads apps through the macOS Accessibility API. Never takes a screenshot (that is Eyes, and only when allowed).
public enum Screen {
    static let names = ["AXRole", "AXSubrole", "AXTitle", "AXDescription", "AXValue", "AXPlaceholderValue", "AXHelp",
                        "AXEnabled", "AXPosition", "AXSize", "AXChildren", "AXIdentifier"]
    static let pressable: Set<String> = ["AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField",
        "AXTextArea", "AXSearchField", "AXComboBox", "AXLink", "AXSlider", "AXRow", "AXTab", "AXDisclosureTriangle", "AXSwitch", "AXCell"]

    public struct Node {
        let raw: [AnyObject?]
        func string(_ i: Int) -> String { (raw[i] as? String) ?? "" }
        var role: String { string(0) }
        var subrole: String { string(1) }
        var children: [AXUIElement] { (raw[10] as? [AXUIElement]) ?? [] }
        var enabled: Bool { (raw[7] as? Bool) ?? true }
        var value: String {
            if let s = raw[4] as? String { return s }
            if let n = raw[4] as? NSNumber { return n.stringValue }
            return ""
        }
        var frame: CGRect {
            var p = CGPoint.zero, s = CGSize.zero
            if let v = raw[8], CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
            if let v = raw[9], CFGetTypeID(v) == AXValueGetTypeID() { AXValueGetValue(v as! AXValue, .cgSize, &s) }
            return CGRect(origin: p, size: s)
        }
    }

    public static func node(_ e: AXUIElement) -> Node {
        var out: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(e, names as CFArray, AXCopyMultipleAttributeOptions(), &out) == .success,
              let a = out as? [AnyObject], a.count == names.count else { return Node(raw: Array(repeating: nil, count: names.count)) }
        return Node(raw: a.map { v in
            if CFGetTypeID(v) == AXValueGetTypeID(), AXValueGetType(v as! AXValue) == .axError { return nil }
            return v
        })
    }

    public static func attribute(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func element(_ e: AXUIElement, _ name: String) -> AXUIElement? {
        guard let v = attribute(e, name), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }

    public static func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 1.0)
        return app
    }

    /// From macOS 27.3 people choose which apps LordMouse may control.
    /// Apps they left out answer every question with "API disabled".
    public static func blocked(_ pid: pid_t) -> Bool {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(application(pid), kAXRoleAttribute as CFString, &v) == .apiDisabled
    }

    static func isChromium(_ pid: pid_t) -> Bool {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier?.lowercased() else { return false }
        return ["chrome", "chromium", "edgemac", "brave", "thebrowser", "vivaldi", "opera"].contains(where: id.contains)
    }

    /// Chromium and Electron apps only describe their pages after being asked to.
    /// Asking again makes them forget the page for a couple of seconds, so ask once.
    public static func wake(_ pid: pid_t) {
        let app = application(pid), name = isChromium(pid) ? "AXEnhancedUserInterface" : "AXManualAccessibility"
        if (attribute(app, name) as? NSNumber)?.boolValue != true { AXUIElementSetAttributeValue(app, name as CFString, kCFBooleanTrue) }
    }

    /// True once a browser has described the page in its front window.
    static func pageIsReady(_ pid: pid_t) -> Bool {
        guard let win = window(pid) else { return false }
        var stack = [win], seen = 0
        while let e = stack.popLast(), seen < 1500 {
            seen += 1
            let n = node(e)
            if n.role == "AXWebArea", !((attribute(e, "AXURL") as? NSURL)?.absoluteString?.hasPrefix("chrome://omnibox") ?? false), !n.children.isEmpty { return true }
            stack.append(contentsOf: n.children)
        }
        return false
    }

    /// Reads the controls, giving a browser up to three seconds to describe a new page.
    public static func settled(_ pid: pid_t) async -> [Control] {
        if isChromium(pid) { for _ in 0..<20 { if pageIsReady(pid) { break }; try? await Task.sleep(for: .milliseconds(150)) } }
        return controls(pid)
    }

    public static func window(_ pid: pid_t) -> AXUIElement? {
        let app = application(pid)
        return element(app, "AXFocusedWindow") ?? element(app, "AXMainWindow") ?? (attribute(app, "AXWindows") as? [AXUIElement])?.first
    }

    public static func windowTitle(_ pid: pid_t) -> String {
        window(pid).flatMap { attribute($0, "AXTitle") as? String } ?? ""
    }

    /// The website in a browser's front window, like "apple.com", or nil if it isn't showing one.
    public static func site(_ pid: pid_t) -> String? {
        guard let win = window(pid) else { return nil }
        if let doc = attribute(win, "AXDocument") as? String, let u = URL(string: doc), let h = u.host(), u.scheme?.hasPrefix("http") == true { return h }
        var stack = [win], seen = 0
        while let e = stack.popLast(), seen < 800 {
            seen += 1
            let n = node(e)
            if n.role == "AXWebArea", let u = attribute(e, "AXURL") as? NSURL, let h = u.host, u.scheme?.hasPrefix("http") == true { return h }
            if n.role == "AXTextField", Language.norm(name(n)).contains("address") {
                let v = n.value.trimmingCharacters(in: .whitespaces)
                if v.contains("."), !v.contains(" "), let h = URL(string: v.hasPrefix("http") ? v : "https://" + v)?.host() { return h }
            }
            stack.append(contentsOf: n.children)
        }
        return nil
    }

    /// Frames of the password fields in the front window, so pictures can black them out.
    public static func secureFrames(_ pid: pid_t) -> [CGRect] {
        guard let win = window(pid) else { return [] }
        var stack = [win], seen = 0, out: [CGRect] = []
        while let e = stack.popLast(), seen < 4000 {
            seen += 1
            let n = node(e)
            if n.subrole == "AXSecureTextField" { out.append(n.frame) }
            stack.append(contentsOf: n.children)
        }
        return out
    }

    /// Everything pressable in the app's front window.
    public static func controls(_ pid: pid_t, nodeLimit: Int = 6000) -> [Control] {
        guard let win = window(pid) else { return [] }
        let bounds = node(win).frame
        var stack = [win], seen = 0, found: [Control] = []
        while let e = stack.popLast(), seen < nodeLimit {
            seen += 1
            let n = node(e)
            let frame = n.frame
            if pressable.contains(n.role), n.enabled, frame.width >= 1, frame.height >= 1 {
                let secure = n.subrole == "AXSecureTextField"
                let role = n.subrole == "AXSearchField" ? "SearchField" : String(n.role.dropFirst(2))
                let label = name(n)
                if !label.isEmpty || Control.fieldRoles.contains(role) {
                    found.append(Control(ref: e, role: role, label: label.isEmpty ? "Text area" : label,
                                         value: secure ? "" : String(n.value.prefix(60)), frame: frame, secure: secure,
                                         visible: frame.height > 1 && (bounds.isEmpty || frame.intersects(bounds))))
                }
            }
            stack.append(contentsOf: n.children.reversed())
        }
        return unique(found)
    }

    static func name(_ n: Node) -> String {
        for i in [2, 3, 5] where !n.string(i).isEmpty { return tidy(n.string(i)) }
        if let t = Optional(text(in: n.children)), !t.isEmpty { return tidy(t) }
        for i in [6, 11] where !n.string(i).isEmpty { return tidy(n.string(i)) }
        return ""
    }

    static func tidy(_ s: String) -> String {
        String(s.split(whereSeparator: { $0.isNewline || $0 == "\t" }).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(70))
    }

    static func text(in kids: [AXUIElement], depth: Int = 0) -> String {
        if depth > 4 { return "" }
        var parts: [String] = []
        for k in kids.prefix(6) {
            let n = node(k)
            let t = n.role == "AXStaticText" ? (n.value.isEmpty ? n.string(2) : n.value) : text(in: n.children, depth: depth + 1)
            if !t.isEmpty { parts.append(t) }
            if parts.count > 2 { break }
        }
        return parts.joined(separator: ", ")
    }

    /// The words in the front window: labels, headings, values. Never the contents of password fields.
    public static func text(_ pid: pid_t, limit: Int = 3000, nodeLimit: Int = 4000) -> String {
        guard let win = window(pid) else { return "" }
        var out: [String] = [], seen = Set<String>(), total = 0, stack = [win], visited = 0
        while let e = stack.popLast(), visited < nodeLimit, total < limit {
            visited += 1
            let n = node(e)
            if n.subrole == "AXSecureTextField" { continue }
            var t = ""
            switch n.role {
            case "AXStaticText": t = n.value.isEmpty ? n.string(2) : n.value
            case "AXHeading": t = n.string(2)
            case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": t = n.value
            default: break
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, seen.insert(t).inserted { let piece = String(t.prefix(limit - total)); out.append(piece); total += piece.count + 1 }
            stack.append(contentsOf: n.children.reversed())
        }
        return out.joined(separator: "\n")
    }

    /// What the app has at a point on screen, so a click by position can still be checked against the rules.
    /// With `pid`, only that app's windows are looked at, so the answer is what a click sent to that app would hit.
    public static func control(at p: CGPoint, in pid: pid_t? = nil) -> Control? {
        var e: AXUIElement?
        let root = pid.map(application) ?? AXUIElementCreateSystemWide()
        guard AXUIElementCopyElementAtPosition(root, Float(p.x), Float(p.y), &e) == .success, let e else { return nil }
        let n = node(e)
        return Control(ref: e, role: String(n.role.dropFirst(2)), label: name(n), value: n.subrole == "AXSecureTextField" ? "" : n.value,
                       frame: n.frame, secure: n.subrole == "AXSecureTextField", enabled: n.enabled)
    }

    /// The app an element belongs to.
    public static func owner(of e: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(e, &pid) == .success ? pid : nil
    }

    /// The nearest control around an unnamed element that has a name, like the button an icon sits in.
    /// Stops at the window: a window's title says nothing about what was clicked.
    public static func namedAncestor(of e: AXUIElement, levels: Int = 5) -> Control? {
        var next = element(e, "AXParent")
        for _ in 0..<levels {
            guard let p = next else { return nil }
            let n = node(p), role = String(n.role.dropFirst(2))
            if role == "Window" || role == "Application" { return nil }
            let label = name(n)
            if !label.isEmpty, !["Group", "Unknown", "ScrollArea", "SplitGroup", "Image", "LayoutArea", ""].contains(role) {
                return Control(ref: p, role: role, label: label, frame: n.frame, enabled: n.enabled)
            }
            next = element(p, "AXParent")
        }
        return nil
    }

    /// Two "Delete" buttons become "Delete" and "Delete #2", so a name always means one control.
    public static func unique(_ list: [Control]) -> [Control] {
        var count: [String: Int] = [:]
        return list.map { c in
            var c = c
            let k = (count[c.label] ?? 0) + 1
            count[c.label] = k
            if k > 1 { c.label += " #\(k)" }
            return c
        }
    }

    /// Every command in the app's menu bar except the Apple menu. Greyed-out ones are kept so they can be named honestly.
    public static func menus(_ pid: pid_t) -> [Control] {
        guard let bar = element(application(pid), "AXMenuBar") else { return [] }
        var out: [Control] = []
        func walk(_ e: AXUIElement, _ path: String, _ depth: Int) {
            for k in node(e).children {
                let n = node(k)
                if n.role == "AXMenu" { walk(k, path, depth); continue }
                let title = tidy(n.string(2))
                if title.isEmpty { continue }
                let full = path.isEmpty ? title : path + " > " + title
                if let sub = n.children.first, depth < 3 { walk(sub, full, depth + 1) }
                else if depth > 0 { out.append(Control(ref: k, role: "MenuItem", label: full, enabled: n.enabled)) }
            }
        }
        for top in node(bar).children.dropFirst() {
            let title = tidy(node(top).string(2))
            for m in node(top).children { walk(m, title, 1) }
        }
        return unique(out)
    }

    /// A summary of what the app shows, compared before and after an action to see whether it did anything.
    public static func fingerprint(_ pid: pid_t, nodeLimit: Int = 2500) -> Int {
        var h = Hasher()
        let app = application(pid)
        let windows = (attribute(app, "AXWindows") as? [AXUIElement]) ?? []
        h.combine(windows.count)
        if let f = element(app, "AXFocusedUIElement") {
            h.combine(CFHash(f))
            // Selection and styling (bold, size) don't show up in plain text.
            if let r = attribute(f, "AXSelectedTextRange") { h.combine("\(r)".components(separatedBy: "value =").last ?? "") }
            if let r = attribute(f, "AXVisibleCharacterRange") {
                var styled: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(f, "AXAttributedStringForRange" as CFString, r, &styled) == .success, let t = styled as? NSAttributedString, t.length < 20000 {
                    t.enumerateAttributes(in: NSRange(location: 0, length: t.length)) { a, range, _ in
                        h.combine(range.location); h.combine(range.length)
                        for k in a.keys.map(\.rawValue).sorted() { h.combine(k); h.combine("\(a[NSAttributedString.Key(k)]!)".replacingOccurrences(of: #"0x[0-9a-f]+"#, with: "", options: .regularExpression)) }
                    }
                }
            }
        }
        var stack = window(pid).map { [$0] } ?? [], seen = 0
        while let e = stack.popLast(), seen < nodeLimit {
            seen += 1
            let n = node(e)
            h.combine(n.role); h.combine(n.string(2)); h.combine(n.string(3)); h.combine(n.value); h.combine(n.enabled)
            h.combine(Int(n.frame.minY))
            stack.append(contentsOf: n.children)
        }
        return h.finalize()
    }
}
