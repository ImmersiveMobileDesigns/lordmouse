import AppKit
import ApplicationServices

public enum Outcome: Equatable, Sendable {
    case worked(String)
    case nothingChanged(String)
    case failed(String)
    case answer(String)                  // a reply to a question; nothing was pressed
    public var ok: Bool { switch self { case .worked, .answer: return true; default: return false } }
    public var message: String { switch self { case .worked(let m), .nothingChanged(let m), .failed(let m), .answer(let m): return m } }
}

/// Acts inside an app, in the background, and checks that something happened before saying so.
public enum Hands {
    static func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(25)) }
        return done()
    }

    public static func press(_ c: Control, pid: pid_t) async -> Outcome {
        guard let ref = c.ref else { return .failed("\(c.leaf) is gone.") }
        let before = Screen.fingerprint(pid)
        let running = NSRunningApplication(processIdentifier: pid)
        var acts: CFArray?
        AXUIElementCopyActionNames(ref, &acts)
        let actions = (acts as? [String]) ?? []
        var sent = false
        if c.isField { sent = AXUIElementSetAttributeValue(ref, "AXFocused" as CFString, kCFBooleanTrue) == .success }
        for a in ["AXPress", "AXOpen", "AXConfirm", "AXPick", "AXShowMenu"] where !sent && actions.contains(a) {
            let r = AXUIElementPerformAction(ref, a as CFString)
            // Some apps answer late when the press opens a dialog; the check below decides.
            sent = r == .success || r == .cannotComplete
        }
        if !sent { sent = AXUIElementSetAttributeValue(ref, "AXSelected" as CFString, kCFBooleanTrue) == .success }
        if !sent, let p = Screen.element(ref, "AXParent"), AXUIElementPerformAction(p, "AXPress" as CFString) == .success { sent = true }
        if !sent { return .failed("\(c.leaf) doesn't let other apps press it.") }
        let changed = await wait(1.5) { running?.isTerminated == true || Screen.fingerprint(pid) != before }
        return changed ? .worked(c.isField ? "Ready to type in \(c.leaf)" : "Pressed \(c.leaf)") : .nothingChanged("I pressed \(c.leaf), but I didn't see anything change.")
    }

    public static func type(_ text: String, into c: Control, pid: pid_t, submit: Bool = false) async -> Outcome {
        guard let ref = c.ref else { return .failed("\(c.leaf) is gone.") }
        if c.secure || Screen.node(ref).subrole == "AXSecureTextField" { return .failed("That's a password field. Please type it yourself.") }
        let old = Screen.node(ref).value
        // Documents and messages: add at the cursor. Single-line fields: replace what is there.
        let adds = c.role == "TextArea" && !old.isEmpty
        let count = old.components(separatedBy: text).count
        func landed() -> Bool {
            let v = Screen.node(ref).value
            return adds ? v.components(separatedBy: text).count > count : v.contains(text)
        }
        func cursorIsHere() -> Bool { Screen.element(Screen.application(pid), "AXFocusedUIElement").map { CFEqual($0, ref) } ?? false }

        AXUIElementSetAttributeValue(ref, "AXFocused" as CFString, kCFBooleanTrue)
        var here = await wait(0.6, until: cursorIsHere)
        if adds { AXUIElementSetAttributeValue(ref, "AXSelectedText" as CFString, text as CFString) }
        else { AXUIElementSetAttributeValue(ref, "AXValue" as CFString, text as CFString) }
        var ok = await wait(0.5, until: landed)
        if !ok {
            // Keys go wherever the cursor is, so never send them unless it is in this field.
            guard here else { return .failed("I couldn't put the cursor in \(c.leaf), so I typed nothing.") }
            if !adds { key("cmd+a", pid: pid); try? await Task.sleep(for: .milliseconds(60)) }
            await keystrokes(text, pid: pid)
            ok = await wait(1.0, until: landed)
        }
        if !ok { return .nothingChanged("I tried to type in \(c.leaf), but the text didn't appear.") }
        if !submit { return .worked("Typed “\(text)” in \(c.leaf)") }

        let before = Screen.fingerprint(pid)
        here = cursorIsHere()
        if here { key("return", pid: pid) } else { AXUIElementPerformAction(ref, "AXConfirm" as CFString) }
        if await wait(1.5, until: { Screen.fingerprint(pid) != before }) { return .worked("Searched for “\(text)” in \(c.leaf)") }
        return .nothingChanged("I typed “\(text)” in \(c.leaf), but nothing happened when I searched.")
    }

    /// Every event LordMouse sends carries this, so it can tell its own clicks and keys from the person's.
    public static let mark: Int64 = 0x4C4D_5345
    static func tagged(_ e: CGEvent?) -> CGEvent? { e?.setIntegerValueField(.eventSourceUserData, value: mark); return e }

    static func keystrokes(_ text: String, pid: pid_t) async {
        for ch in text {
            var u = Array(String(ch).utf16)
            for down in [true, false] {
                let e = tagged(CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down))
                e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u)
                e?.postToPid(pid)
            }
            try? await Task.sleep(for: .milliseconds(4))
        }
    }

    static let codes: [String: CGKeyCode] = ["a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
        "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37,
        "j": 38, "k": 40, "n": 45, "m": 46, "return": 36, "tab": 48, "space": 49, "delete": 51, "esc": 53, "left": 123, "right": 124, "down": 125, "up": 126, "pagedown": 121, "pageup": 116, "home": 115, "end": 119,
        "forwarddelete": 117, "-": 27, "=": 24, "[": 33, "]": 30, ";": 41, "'": 39, ",": 43, ".": 47, "/": 44, "\\": 42, "`": 50,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100, "f9": 101, "f10": 109, "f11": 103, "f12": 111]

    @discardableResult
    public static func key(_ raw: String, pid: pid_t) -> Bool {
        // The last line of defence, whoever asked: one spelling, no unknown modifiers, never a forbidden combination.
        guard let combo = KeyCombo.canonical(raw), !Policy.forbiddenKeys.contains(combo) else { return false }
        let parts = combo.split(separator: "+").map(String.init)
        guard let last = parts.last, let code = codes[last] else { return false }
        var flags: CGEventFlags = []
        for p in parts.dropLast() { switch p { case "cmd": flags.insert(.maskCommand); case "shift": flags.insert(.maskShift); case "opt": flags.insert(.maskAlternate); case "ctrl": flags.insert(.maskControl); default: return false } }
        for down in [true, false] {
            let e = tagged(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
            e?.flags = flags
            e?.postToPid(pid)
        }
        return true
    }

    public static func pressKeys(_ combo: String, pid: pid_t) async -> Outcome {
        if Policy.isForbidden(keys: combo) { return .failed("LordMouse never locks the screen, logs out or force-quits apps. Do that yourself if you mean it.") }
        let before = Screen.fingerprint(pid)
        guard key(combo, pid: pid) else { return .failed("I don't know the key \(combo).") }
        return await wait(1.0) { Screen.fingerprint(pid) != before } ? .worked("Pressed \(combo)") : .nothingChanged("I pressed \(combo), but I didn't see anything change.")
    }

    /// Clicks a point on screen and puts the pointer back. Only used when the AI can see the screen
    /// and the app doesn't name what is there; pressing by name is always tried first.
    public enum Button: String, Sendable { case left, right }

    public static func click(at p: CGPoint, pid: pid_t, label: String, button: Button = .left, count: Int = 1) async -> Outcome {
        let before = Screen.fingerprint(pid)
        let back = CGEvent(source: nil)?.location
        let src = CGEventSource(stateID: .hidSystemState)
        let (down, up): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        tagged(CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left))?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(15))
        for n in 1...max(1, min(count, 3)) {
            for type in [down, up] {
                let e = tagged(CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: button == .right ? .right : .left))
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                e?.post(tap: .cghidEventTap)
                try? await Task.sleep(for: .milliseconds(type == down ? 40 : 15))
            }
        }
        if let back { CGWarpMouseCursorPosition(back); CGAssociateMouseAndMouseCursorPosition(1) }
        let verb = button == .right ? "Right-clicked" : count == 2 ? "Double-clicked" : count >= 3 ? "Triple-clicked" : "Clicked"
        return await wait(1.5) { Screen.fingerprint(pid) != before } ? .worked("\(verb) \(label)") : .nothingChanged("I \(verb.lowercased()) \(label), but I didn't see anything change.")
    }

    /// Opens a control's shortcut menu without moving the pointer when the app allows it, otherwise right-clicks it.
    public static func rightClick(_ c: Control, pid: pid_t) async -> Outcome {
        if let ref = c.ref {
            var acts: CFArray?
            AXUIElementCopyActionNames(ref, &acts)
            if ((acts as? [String]) ?? []).contains("AXShowMenu") {
                let before = Screen.fingerprint(pid)
                if AXUIElementPerformAction(ref, "AXShowMenu" as CFString) == .success, await wait(1.0, until: { Screen.fingerprint(pid) != before }) { return .worked("Opened the menu for \(c.leaf)") }
            }
        }
        guard c.frame.width > 1 else { return .failed("\(c.leaf) has no place on screen to click.") }
        NSRunningApplication(processIdentifier: pid)?.activate()
        return await click(at: CGPoint(x: c.frame.midX, y: c.frame.midY), pid: pid, label: c.leaf, button: .right)
    }

    /// Double-clicks a control. Apps have no way to be asked for this, so the pointer moves there for a moment and comes back.
    public static func doubleClick(_ c: Control, pid: pid_t) async -> Outcome {
        guard c.frame.width > 1 else { return .failed("\(c.leaf) has no place on screen to click.") }
        NSRunningApplication(processIdentifier: pid)?.activate()
        try? await Task.sleep(for: .milliseconds(120))
        return await click(at: CGPoint(x: c.frame.midX, y: c.frame.midY), pid: pid, label: c.leaf, count: 2)
    }

    /// Drags from one point to another with the left button held, then puts the pointer back.
    public static func drag(from a: CGPoint, to b: CGPoint, pid: pid_t, label: String) async -> Outcome {
        let before = Screen.fingerprint(pid)
        let back = CGEvent(source: nil)?.location
        let src = CGEventSource(stateID: .hidSystemState)
        NSRunningApplication(processIdentifier: pid)?.activate()
        try? await Task.sleep(for: .milliseconds(120))
        func post(_ t: CGEventType, _ p: CGPoint) { tagged(CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left))?.post(tap: .cghidEventTap) }
        post(.mouseMoved, a); try? await Task.sleep(for: .milliseconds(30))
        post(.leftMouseDown, a); try? await Task.sleep(for: .milliseconds(120))
        for i in 1...12 {
            let t = CGFloat(i) / 12
            post(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            try? await Task.sleep(for: .milliseconds(25))
        }
        post(.leftMouseUp, b)
        try? await Task.sleep(for: .milliseconds(30))
        if let back { CGWarpMouseCursorPosition(back); CGAssociateMouseAndMouseCursorPosition(1) }
        return await wait(1.5) { Screen.fingerprint(pid) != before } ? .worked("Dragged \(label)") : .nothingChanged("I dragged \(label), but I didn't see anything change.")
    }

    // MARK: clipboard

    /// Puts text in the app through the clipboard, for long text, then puts the clipboard back as it was.
    public static func paste(_ text: String, pid: pid_t) async -> Outcome {
        let pb = NSPasteboard.general
        let saved = pb.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        } ?? []
        pb.clearContents(); pb.setString(text, forType: .string)
        let before = Screen.fingerprint(pid)
        key("cmd+v", pid: pid)
        let ok = await wait(1.5) { Screen.fingerprint(pid) != before }
        try? await Task.sleep(for: .milliseconds(150))
        pb.clearContents(); if !saved.isEmpty { pb.writeObjects(saved) }
        return ok ? .worked("Pasted \(text.count) characters") : .nothingChanged("I pasted, but I didn't see the text appear.")
    }

    /// Copies what is selected in the app and returns it as text.
    public static func copySelection(pid: pid_t) async -> String? {
        let pb = NSPasteboard.general, was = pb.changeCount
        key("cmd+c", pid: pid)
        guard await wait(1.0, until: { pb.changeCount != was }) else { return nil }
        return pb.string(forType: .string)
    }

    static func said(_ d: Language.Direction) -> String { d == .top || d == .bottom ? "Scrolled to the \(d.rawValue)" : "Scrolled \(d.rawValue)" }

    /// Scroll bars in the window, biggest area first.
    static func scrollBars(_ pid: pid_t) -> [(bar: AXUIElement, at: Double)] {
        guard let win = Screen.window(pid) else { return [] }
        var out: [(AXUIElement, Double, CGFloat)] = [], stack = [win], seen = 0
        while let e = stack.popLast(), seen < 1500 {
            seen += 1
            let n = Screen.node(e)
            if n.role == "AXScrollArea", let b = Screen.element(e, "AXVerticalScrollBar"), let v = (Screen.attribute(b, "AXValue") as? NSNumber)?.doubleValue { out.append((b, v, n.frame.width * n.frame.height)) }
            stack.append(contentsOf: n.children)
        }
        return out.sorted { $0.2 > $1.2 }.map { ($0.0, $0.1) }
    }
    static func setBar(_ bar: AXUIElement, _ v: Double) { AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: v)) }

    /// Moves the biggest scroll area's own scroll bar, so the pointer stays where it is.
    public static func scroll(_ d: Language.Direction, pid: pid_t) async -> Outcome {
        guard let win = Screen.window(pid) else { return .failed("That app has no open window.") }
        var best: (AXUIElement, CGRect)?, stack = [win], seen = 0
        while let e = stack.popLast(), seen < 1500 {
            seen += 1
            let n = Screen.node(e)
            if n.role == "AXScrollArea", Screen.element(e, "AXVerticalScrollBar") != nil, n.frame.width * n.frame.height > (best.map { $0.1.width * $0.1.height } ?? 0) { best = (e, n.frame) }
            stack.append(contentsOf: n.children)
        }
        if let (area, frame) = best, let bar = Screen.element(area, "AXVerticalScrollBar"), let now = (Screen.attribute(bar, "AXValue") as? NSNumber)?.doubleValue {
            let content = Screen.node(area).children.map { Screen.node($0).frame.height }.max() ?? 0
            let page = content > frame.height ? min(1, frame.height * 0.85 / (content - frame.height)) : 0.2
            let goal: Double = switch d { case .down: min(1, now + page); case .up: max(0, now - page); case .top: 0; case .bottom: 1 }
            if abs(goal - now) < 0.0005 { return .worked("Already at the \(d == .up || d == .top ? "top" : "bottom")") }
            AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: goal))
            if await wait(0.4, until: { abs(((Screen.attribute(bar, "AXValue") as? NSNumber)?.doubleValue ?? now) - now) > 0.0005 }) { return .worked(said(d)) }
        }
        let before = Screen.fingerprint(pid)
        key(["down": "pagedown", "up": "pageup", "top": "home", "bottom": "end"][d.rawValue]!, pid: pid)
        return await wait(0.8) { Screen.fingerprint(pid) != before } ? .worked(said(d)) : .nothingChanged("I tried to scroll, but nothing moved.")
    }
}

/// Finds apps and folders by the name people actually say.
public enum Finder_ {
    static let aliases = ["chrome": "google chrome", "vs code": "visual studio code", "vscode": "visual studio code", "code": "visual studio code", "word": "microsoft word",
        "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "outlook": "microsoft outlook", "teams": "microsoft teams", "edge": "microsoft edge",
        "settings": "system settings", "system preferences": "system settings", "app store": "app store", "brave": "brave browser", "zoom": "zoom us"]
    static let folders: [String: FileManager.SearchPathDirectory] = ["downloads": .downloadsDirectory, "documents": .documentDirectory, "desktop": .desktopDirectory,
        "pictures": .picturesDirectory, "movies": .moviesDirectory, "music folder": .musicDirectory, "applications": .applicationDirectory]

    public static func installed() -> [String: URL] {
        let fm = FileManager.default
        var out: [String: URL] = [:]
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities", "/Applications/Utilities", NSHomeDirectory() + "/Applications", "/System/Library/CoreServices"]
        for root in roots {
            for item in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
                let url = URL(fileURLWithPath: root).appendingPathComponent(item)
                if item.hasSuffix(".app") { let n = Language.norm(String(item.dropLast(4))); if out[n] == nil { out[n] = url } }
                else if !root.contains("CoreServices"), !item.hasPrefix("."), url.hasDirectoryPath || item.range(of: ".") == nil {
                    for sub in ((try? fm.contentsOfDirectory(atPath: url.path)) ?? []).prefix(40) where sub.hasSuffix(".app") {
                        let n = Language.norm(String(sub.dropLast(4))); if out[n] == nil { out[n] = url.appendingPathComponent(sub) }
                    }
                }
            }
        }
        return out
    }

    public enum Target: Equatable { case app(URL), folder(URL), web(URL) }

    public static func resolve(_ spoken: String, apps: [String: URL]) -> Target? {
        let n = Language.norm(spoken)
        if let d = folders[n], let u = FileManager.default.urls(for: d, in: d == .applicationDirectory ? .localDomainMask : .userDomainMask).first { return .folder(u) }
        for k in [n, aliases[n] ?? n, n.replacingOccurrences(of: " ", with: "")] { if let u = apps[k] { return .app(u) } }
        if let k = apps.keys.first(where: { $0.replacingOccurrences(of: " ", with: "") == n.replacingOccurrences(of: " ", with: "") }) { return .app(apps[k]!) }
        let s = spoken.lowercased().replacingOccurrences(of: " dot ", with: ".").trimmingCharacters(in: .whitespaces)
        if s.range(of: #"^(?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/\S*)?$"#, options: .regularExpression) != nil, !s.hasSuffix(".app") {
            return URL(string: s.hasPrefix("http") ? s : "https://" + s).map { .web($0) }
        }
        return nil
    }

    @MainActor public static func open(_ t: Target) async -> (Outcome, pid_t?) {
        switch t {
        case .app(let url):
            let name = url.deletingPathExtension().lastPathComponent
            do {
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
                for _ in 0..<60 { if app.isFinishedLaunching, Screen.window(app.processIdentifier) != nil { break }; try? await Task.sleep(for: .milliseconds(50)) }
                return (app.isTerminated ? .failed("\(name) closed again right away.") : .worked("Opened \(name)"), app.processIdentifier)
            } catch { return (.failed("\(name) wouldn't open: \(error.localizedDescription)"), nil) }
        case .folder(let url), .web(let url):
            let ok = NSWorkspace.shared.open(url)
            try? await Task.sleep(for: .milliseconds(600))
            let name = url.isFileURL ? url.lastPathComponent : (url.host() ?? url.absoluteString)
            return (ok ? .worked("Opened \(name)") : .failed("macOS couldn't open \(name)."), NSWorkspace.shared.frontmostApplication?.processIdentifier)
        }
    }
}
