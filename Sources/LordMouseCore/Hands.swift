import AppKit
import ApplicationServices

/// What gets typed or pasted: words, and nothing that presses a key by itself.
enum Typing {
    /// Without the new lines at the end: in Terminal and in many chats they press Return, and nobody was asked about that.
    /// Other control characters are keys too (⌃O runs a command in Terminal), so they go as well.
    static func clean(_ text: String) -> String {
        let t = String(String.UnicodeScalarView(text.unicodeScalars.filter { ["\n", "\r", "\t"].contains($0) || $0.properties.generalCategory != .control }))
        let end = t.lastIndex { !$0.isWhitespace }.map(t.index(after:)) ?? t.startIndex
        return t[end...].firstIndex(where: \.isNewline).map { String(t[..<$0]) } ?? t
    }
    /// A new line inside the text runs what stands before it when it goes into a terminal, so it counts as Return there.
    static func pressesReturn(_ text: String, box: String?, pid: pid_t) -> Bool {
        guard text.contains(where: \.isNewline) else { return false }
        let app = NSRunningApplication(processIdentifier: pid)
        return isTerminal(app?.bundleIdentifier ?? "", name: app?.localizedName ?? "", box: box ?? Screen.focused(pid).map { Screen.name(Screen.node($0)) } ?? "")
    }
    /// Terminal apps, and the terminal inside a code editor or a web page, whose box says it is one.
    static func isTerminal(_ id: String, name: String, box: String) -> Bool {
        let id = id.lowercased(), names = " " + RiskWords.spell(name) + " " + RiskWords.spell(box) + " "
        return apps.contains(where: id.hasPrefix) || names.contains(" terminal ") || ["ターミナル", "터미널", "终端", "終端", "टर्मिनल"].map(RiskWords.spell).contains(where: names.contains)
    }
    private static let apps = ["com.apple.terminal", "com.googlecode.iterm2", "dev.warp.", "net.kovidgoyal.kitty", "org.alacritty", "io.alacritty", "com.github.wez.wezterm", "com.mitchellh.ghostty", "co.zeit.hyper",
                               "org.tabby", "com.termius", "dev.commandline.waveterm", "com.raphaelamorim.rio"]
}

/// Acts inside an app, in the background, and checks that something happened before saying so.
public enum Hands {
    static func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(25)) }
        return done()
    }

    /// Thrown instead of pressing something whose name has changed since it was read. `now` has the new one.
    struct Renamed: Error { let now: Control }

    /// Does something to a thing by the name it has at that very moment. `rules` decides whether it may be done, and asks when it has
    /// to: it returns what to stop with, or nil to go on. When `act` finds another name, the rules run again on that one first.
    static func asNamed<T>(_ c: Control, rules: (_ c: Control, _ was: String?) async -> T?, act: (Control) async throws -> T, never: (Control) -> T) async -> T {
        var c = c, was: String?
        for _ in 0..<4 {
            if let stop = await rules(c, was) { return stop }
            do { return try await act(c) }
            catch let r as Renamed { was = c.named; c = r.now }
            catch { break }
        }
        return never(c)
    }
    static func keepsChanging(_ c: Control) -> Outcome { .failed("The name of \(c.named) keeps changing, so I didn't press it.") }
    /// Under a question about something that was renamed.
    static func wasCalled(_ was: String?) -> String? { was.map { w in Said("A moment ago this was called “\(w)”.").text } }
    /// The same, and why it asks about a word that was read in a picture.
    static func detail(_ c: Control, _ was: String?) -> String? {
        let lines = [wasCalled(was), Sight.detail(c)?.text].compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// `how`: "press", "double" or "right".
    static func press(_ c: Control, how: String, pid: pid_t) async throws -> Outcome {
        try await Journal.press(c, how: how, pid: pid) { try await pressing(c, how: how, pid: pid) }
    }
    private static func pressing(_ c: Control, how: String, pid: pid_t) async throws -> Outcome {
        if c.seen != nil { return try await Sight.click(c, how: how, pid: pid) }
        switch how {
        case "double": return try await doubleClick(c, pid: pid)
        case "right": return try await rightClick(c, pid: pid)
        default: return try await press(c, pid: pid)
        }
    }

    static func press(_ c: Control, pid: pid_t) async throws -> Outcome {
        guard let ref = c.ref else { return .failed("\(c.named) is gone.") }
        let before = Screen.fingerprint(pid)
        let running = NSRunningApplication(processIdentifier: pid)
        if Screen.nowAt(c) == nil { return .failed("\(c.named) isn't on screen any more.") }
        AXUIElementSetMessagingTimeout(ref, 1.5)          // a press that opens a menu answers only when the menu closes
        var acts: CFArray?
        AXUIElementCopyActionNames(ref, &acts)
        let actions = (acts as? [String]) ?? []
        // Words, pictures and clickable areas: their own press if they have one, else a click, as a person would.
        if c.isPlain || c.role == "Item", !actions.contains("AXPress"), !actions.contains("AXOpen") { return try await clickOn(c, pid: pid) }
        if let now = Screen.renamed(c) { throw Renamed(now: now) }
        var sent = false
        if c.isField { sent = AXUIElementSetAttributeValue(ref, "AXFocused" as CFString, kCFBooleanTrue) == .success }
        for a in ["AXPress", "AXOpen", "AXConfirm", "AXPick", "AXShowMenu"] where !sent && actions.contains(a) {
            let r = AXUIElementPerformAction(ref, a as CFString)
            // Some apps answer late when the press opens a dialog; the check below decides.
            sent = r == .success || r == .cannotComplete
        }
        // Mac apps say yes to this for any button, also for one that can't be selected at all, and then nothing happens.
        if !sent, AXUIElementSetAttributeValue(ref, "AXSelected" as CFString, kCFBooleanTrue) == .success {
            var can = DarwinBoolean(false)
            // A click in the middle of a slider would move it.
            sent = c.role == "Slider" || AXUIElementIsAttributeSettable(ref, "AXSelected" as CFString, &can) == .success && can.boolValue || (Screen.attribute(ref, "AXSelected") as? NSNumber)?.boolValue == true
        }
        if !sent, let p = Screen.element(ref, "AXParent"), AXUIElementPerformAction(p, "AXPress" as CFString) == .success { sent = true }
        if !sent { return c.visible && c.frame.width > 1 ? try await clickOn(c, pid: pid) : .failed("\(c.named) doesn't let other apps press it.") }
        let changed = await wait(1.5) { running?.isTerminated == true || Screen.fingerprint(pid) != before }
        if changed { return c.isField ? .worked("Ready to type in \(c.named)") : .worked("Pressed \(c.named)") }
        return .nothingChanged("I pressed \(c.named), but I didn't see anything change.")
    }

    /// Whether LordMouse's own panel would take a click at a spot, and what moves it out of the way (true) and back (false).
    nonisolated(unsafe) public static var ownPanelAt: @Sendable (CGPoint) async -> Bool = { _ in false }
    nonisolated(unsafe) public static var aside: @Sendable (Bool) async -> Void = { _ in }
    /// Does something with the real pointer at a spot. LordMouse's own panel makes room if it lies there, and stays where it is if it doesn't.
    static func clear<T>(at p: CGPoint, _ body: () async throws -> T) async rethrows -> T {
        guard await ownPanelAt(p) else { return try await body() }
        await aside(true)
        do { let out = try await body(); await aside(false); return out } catch { await aside(false); throw error }
    }

    /// Clicks the middle of something, but only while this app is what is really there.
    static func clickOn(_ c: Control, pid: pid_t, button: Button = .left, count: Int = 1) async throws -> Outcome {
        guard let f = Screen.nowAt(c), f.width > 1 else { return .failed("\(c.named) has no place on screen to click.") }
        return try await Behind.inFront(pid, Step.click(c.named, right: button == .right, count: count), f, keeps: button == .right) {
            try await clear(at: CGPoint(x: f.midX, y: f.midY)) { try await clickingOn(c, f, pid: pid, button: button, count: count) }
        }
    }
    private static func clickingOn(_ c: Control, _ f: CGRect, pid: pid_t, button: Button, count: Int) async throws -> Outcome {
        try? await Task.sleep(for: .milliseconds(120))
        let p = CGPoint(x: f.midX, y: f.midY)
        if let owner = owner(at: p), owner != pid, isOrdinary(owner) {
            return .failed("Another app's window is in front of \(c.named), so I didn't click.")
        }
        if let now = Screen.renamed(c) { throw Renamed(now: now) }
        return await click(at: p, pid: pid, label: Said(name: c.named), button: button, count: count)
    }

    /// Points at something without clicking and leaves the pointer there, for what only shows under the pointer.
    public static func hover(at p: CGPoint, pid: pid_t, label: Said) async -> Outcome {
        await Behind.inFront(pid, Said("Point at \(label.words)"), keeps: true) { await hovering(at: p, pid: pid, label: label) }
    }
    private static func hovering(at p: CGPoint, pid: pid_t, label: Said) async -> Outcome {
        try? await Task.sleep(for: .milliseconds(200))
        let before = Screen.fingerprint(pid), src = CGEventSource(stateID: .hidSystemState)
        // Two small moves: some apps only notice a pointer that is moving.
        for d in [CGFloat(3), 0] {
            post(tagged(CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: p.x - d, y: p.y), mouseButton: .left)))
            try? await Task.sleep(for: .milliseconds(40))
        }
        return await wait(1.2) { Screen.fingerprint(pid) != before } ? .worked("Pointed at \(label.words)") : .nothingChanged("I pointed at \(label.words), but nothing new appeared.")
    }

    public static func type(_ text: String, into c: Control, pid: pid_t, submit: Bool = false) async -> Outcome {
        guard Behind.isBehind(pid) else { return await typing(text, into: c, pid: pid, submit: submit) }
        // Behind other windows a box of the app's own can be filled in. A web page only notices real keys, and so does Return.
        if !submit, c.ref.map(Screen.isWeb) != true {
            let o = await typing(text, into: c, pid: pid, submit: false, keys: false)
            if case .nothingChanged = o {} else { return o }
        }
        return await Behind.inFront(pid, Said("Type in \(c.named)"), c.frame) { await typing(text, into: c, pid: pid, submit: submit) }
    }
    /// `keys`: it may use the keyboard when the app doesn't take the words otherwise.
    private static func typing(_ text: String, into c: Control, pid: pid_t, submit: Bool, keys: Bool = true) async -> Outcome {
        let text = Typing.clean(text), lines = text.contains(where: \.isNewline)
        guard let ref = c.ref else { return .failed("\(c.named) is gone.") }
        if c.secure || Screen.node(ref).subrole == "AXSecureTextField" { return .failed("That's a password field. Please type it yourself.") }
        let old = Screen.node(ref).value, was = Journal.contents(ref)
        // Documents and messages: add at the cursor. Single-line fields: replace what is there.
        let adds = c.role == "TextArea" && !old.isEmpty
        let count = old.components(separatedBy: text).count
        func has(_ v: String) -> Bool { adds ? v.components(separatedBy: text).count > count : v.contains(text) }
        // Web apps often swap in a fresh copy of a box when it gets the cursor: then the text lands in the box that
        // has the cursor now, not in the copy read before. They also only notice real keys, not a value set from outside.
        let web = Screen.isWeb(ref)
        func landed() -> Bool {
            if has(Screen.node(ref).value) { return true }
            guard web, let f = Screen.focused(pid), Control.fieldRoles.contains(String(Screen.node(f).role.dropFirst(2))) else { return false }
            return has(Screen.node(f).value) || has(Screen.text(in: Screen.node(f).children))
        }
        func cursorIsHere() -> Bool { Screen.focused(pid).map { CFEqual($0, ref) } ?? false }

        AXUIElementSetAttributeValue(ref, "AXFocused" as CFString, kCFBooleanTrue)
        var here = await wait(0.6, until: cursorIsHere), ok = false
        if web, !here, c.visible, c.frame.width > 1 {
            // Clicking into the box, as a person would, puts the cursor there for certain.
            _ = try? await clickOn(c, pid: pid)
            here = await wait(0.8) { cursorIsHere() || Screen.focused(pid).map { e in let n = Screen.node(e); return Control.fieldRoles.contains(String(n.role.dropFirst(2))) && n.frame.intersects(c.frame) } ?? false }
        }
        // Where the words go in and what they replace, to take them back.
        let spot = adds ? selection(ref) : nil, cut = adds ? (Screen.attribute(ref, "AXSelectedText") as? String ?? "") : ""
        if !web {
            if adds { AXUIElementSetAttributeValue(ref, "AXSelectedText" as CFString, text as CFString) }
            else { AXUIElementSetAttributeValue(ref, "AXValue" as CFString, text as CFString) }
            ok = await wait(0.5, until: landed)
        }
        let keyed = !ok
        if keyed, !keys { return .nothingChanged("I tried to type in \(c.named), but the text didn't appear.") }
        if !ok {
            // Keys go wherever the cursor is, so never send them unless it is in this field.
            guard here else { return .failed("I couldn't put the cursor in \(c.named), so I typed nothing.") }
            func clear() async { if !adds { key("cmd+a", pid: pid); try? await Task.sleep(for: .milliseconds(web ? 150 : 60)) } }
            if web { try? await Task.sleep(for: .milliseconds(150)) }
            // A new line typed into a chat box would send the message, so more than one line goes in as a paste.
            if !lines {
                await clear()
                await keystrokes(text, pid: pid)
                ok = await wait(1.2, until: landed)
            }
            // Web boxes drop typed letters now and then; pasting the same words works there.
            if !ok, web || lines, !Task.isCancelled, cursorIsHere() || Screen.focused(pid) != nil, !Agent.cursorInPassword(pid) {
                await clear()
                _ = await paste(text, pid: pid)
                ok = await wait(1.0, until: landed) || (lines && landedLoosely())
            }
        }
        /// A page can show pasted lines with other spacing than they were given in.
        func landedLoosely() -> Bool { Language.norm(Screen.focused(pid).map { Screen.node($0).value } ?? "").contains(Language.norm(text)) }
        if !ok { return .nothingChanged("I tried to type in \(c.named), but the text didn't appear.") }
        let typed = Said("Typed “\(text)” in \(c.named)")
        if (submit && !Agent.searchish(c)) || (keyed && Typing.pressesReturn(text, box: c.label, pid: pid)) { Journal.shared.add(.init(what: typed, place: .init(pid), way: .never(Said("It has been sent.")))) }
        else {
            let box = web && !has(Screen.node(ref).value) ? Screen.focused(pid) ?? ref : ref
            Journal.shared.add(.init(what: typed, place: .init(pid), way: .text(.init(box: box, control: c, typed: text, old: adds ? nil : old, before: was.hashValue, after: Journal.contents(box).hashValue,
                                                                                  spot: spot, cut: cut, keyed: keyed, web: web))))
        }
        if !submit { return .worked(typed) }

        let before = Screen.fingerprint(pid)
        here = cursorIsHere()
        if here { key("return", pid: pid) } else { AXUIElementPerformAction(ref, "AXConfirm" as CFString) }
        if await wait(1.5, until: { Screen.fingerprint(pid) != before }) { return .worked("Searched for “\(text)” in \(c.named)") }
        return .nothingChanged("I typed “\(text)” in \(c.named), but nothing happened when I searched.")
    }

    /// Where the cursor is in a box, and how much is selected.
    static func selection(_ e: AXUIElement) -> CFRange? {
        guard let v = Screen.attribute(e, "AXSelectedTextRange"), CFGetTypeID(v) == AXValueGetTypeID() else { return nil }
        var r = CFRange()
        return AXValueGetValue(v as! AXValue, .cfRange, &r) ? r : nil
    }

    /// Every event LordMouse sends carries this, so it can tell its own clicks and keys from the person's.
    public static let mark: Int64 = 0x4C4D_5345
    public static func tagged(_ e: CGEvent?) -> CGEvent? { if e?.type == .keyDown { PersonTyping.isForLordMouse() }; e?.setIntegerValueField(.eventSourceUserData, value: mark); return e }

    /// Sends one to the whole Mac, as a mouse or a keyboard does: whatever is in front there gets it.
    public static func post(_ e: CGEvent?) {
        guard let e else { return }
        #if DEBUG
        if let stage { return stage.post(e) }
        #endif
        e.post(tap: .cghidEventTap)
    }
    /// Puts the pointer back where it was, without a click or a drag of anything on the way.
    public static func putPointer(at p: CGPoint) {
        #if DEBUG
        if stage != nil { return }
        #endif
        CGWarpMouseCursorPosition(p); CGAssociateMouseAndMouseCursorPosition(1)
    }
    /// An app with windows of its own, and not a helper that draws a part of another one.
    private static func isOrdinary(_ pid: pid_t) -> Bool {
        #if DEBUG
        if let stage { return stage.apps.contains(pid) }
        #endif
        return NSRunningApplication(processIdentifier: pid)?.activationPolicy == .regular
    }
    /// Whose thing is at a spot of the screen.
    private static func owner(at p: CGPoint) -> pid_t? {
        #if DEBUG
        if stage != nil { return Drawing.windows().first { $0.frame.contains(p) }?.pid }
        #endif
        return Screen.control(at: p)?.ref.flatMap(Screen.owner(of:))
    }
    #if DEBUG
    /// For the app's own checks, on windows that nobody sees: what would go to the whole Mac goes to `post`, the pointer stays where the person
    /// has it, and `apps` are the ordinary ones. Without the Dock icon that an ordinary app has, a check's own app isn't one to macOS.
    public struct Stage: Sendable {
        let apps: Set<pid_t>, post: @Sendable (CGEvent) -> Void
        public init(apps: Set<pid_t>, post: @escaping @Sendable (CGEvent) -> Void) { self.apps = apps; self.post = post }
    }
    nonisolated(unsafe) public static var stage: Stage?
    #endif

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

    /// Where the keys are on an American keyboard. `code` finds those with a character on them on the person's own.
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
        guard let last = parts.last, let (code, shift) = code(last, command: parts.contains("cmd")) else { return false }
        var flags: CGEventFlags = shift ? .maskShift : []
        for p in parts.dropLast() { switch p { case "cmd": flags.insert(.maskCommand); case "shift": flags.insert(.maskShift); case "opt": flags.insert(.maskAlternate); case "ctrl": flags.insert(.maskControl); default: return false } }
        for down in [true, false] {
            let e = tagged(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down))
            e?.flags = flags
            e?.postToPid(pid)
        }
        return true
    }

    /// Lets go of Control in an app, for what it keeps open while the key is down. `key` only says that it was held.
    public static func controlUp(pid: pid_t) {
        let e = tagged(CGEvent(keyboardEventSource: nil, virtualKey: 59, keyDown: false))
        e?.type = .flagsChanged; e?.flags = []
        e?.postToPid(pid)
    }

    /// ⌃⌘Q, macOS's own shortcut for locking the screen. Only for `Power`, after its own rules: `key` never sends it.
    static func lockKeys() {
        guard let q = code("q", command: true)?.code else { return }
        for down in [true, false] {
            let e = tagged(CGEvent(keyboardEventSource: nil, virtualKey: q, keyDown: down))
            e?.flags = [.maskControl, .maskCommand]
            e?.post(tap: .cghidEventTap)
        }
    }

    public static func pressKeys(_ combo: String, pid: pid_t) async -> Outcome {
        if Policy.isForbidden(keys: combo) { return .failed(Policy.never) }
        return await Journal.keys(combo, pid: pid) { await pressingKeys(combo, pid: pid) }
    }
    private static func pressingKeys(_ combo: String, pid: pid_t) async -> Outcome {
        let before = Screen.fingerprint(pid)
        if Behind.isBehind(pid) {
            if Behind.choose(combo, pid: pid) {
                return await wait(1.0) { Screen.fingerprint(pid) != before } ? .worked("Pressed \(combo)") : .nothingChanged("I pressed \(combo), but I didn't see anything change.")
            }
            return await Behind.inFront(pid, Step.keys(combo)) { await pressingKeys(combo, pid: pid) }
        }
        guard key(combo, pid: pid) else { return codes[KeyCombo.canonical(combo)?.components(separatedBy: "+").last ?? ""] != nil && !has(combo) ? .failed("Your keyboard has no key for \(combo).") : .failed("I don't know the key \(combo).") }
        return await wait(1.0) { Screen.fingerprint(pid) != before } ? .worked("Pressed \(combo)") : .nothingChanged("I pressed \(combo), but I didn't see anything change.")
    }

    /// Clicks a point on screen and puts the pointer back. Only used when the AI can see the screen
    /// and the app doesn't name what is there; pressing by name is always tried first.
    public enum Button: String, Sendable { case left, right }

    public static func click(at p: CGPoint, pid: pid_t, label: Said, button: Button = .left, count: Int = 1) async -> Outcome {
        await click(at: p, pid: pid, label: label, button: button, count: count, still: nil)
    }
    /// `still`: how the window looked before, when the app may not say itself what changed.
    static func click(at p: CGPoint, pid: pid_t, label: Said, button: Button = .left, count: Int = 1, still: Sight.Still?) async -> Outcome {
        if button == .right { return await clicking(at: p, pid: pid, label: label, button: button, count: count, still) }      // only opens a menu
        return await Journal.own(clicked(label, button, count).said, pid: pid, risky: Risk.reason(Control(role: "Button", label: label.english), request: "") != nil) {
            await clicking(at: p, pid: pid, label: label, button: button, count: count, still)
        }
    }
    private static func clicking(at p: CGPoint, pid: pid_t, label: Said, button: Button, count: Int, _ still: Sight.Still?) async -> Outcome {
        let before = Screen.fingerprint(pid)
        guard await shows(pid, at: p) else { return .failed("Another window is in the way, so I clicked nothing.") }
        await tap(at: p, button: button, count: count)
        if await came(pid, before, still) { return clicked(label, button, count) }
        return still?.moves == true ? .nothingChanged("I clicked \(label.words). This window moves by itself, so I can't tell whether that did anything.")
            : .nothingChanged("I clicked \(label.words), but I didn't see anything change.")
    }
    private static func came(_ pid: pid_t, _ mark: Int, _ still: Sight.Still?) async -> Bool {
        if let still { return await Sight.came(pid, mark, still) }
        return await wait(1.5) { Screen.fingerprint(pid) != mark }
    }
    static func clicked(_ label: Said, _ button: Button, _ count: Int) -> Outcome {
        button == .right ? .worked("Right-clicked \(label.words)") : count >= 2 ? .worked("Double-clicked \(label.words)") : .worked("Clicked \(label.words)")
    }

    /// The click itself, without a look at what comes of it.
    /// Whether the pointer would reach this app at a spot. macOS may keep an app behind another one, and then a click would be in that one.
    private static func shows(_ pid: pid_t, at p: CGPoint) async -> Bool {
        #if DEBUG
        if pretendMouse != nil { return true }
        #endif
        func covered() -> Bool {
            covers(p, pid, Drawing.windows()) { $0 != getpid() && isOrdinary($0) }
        }
        if !covered() { return true }
        return await wait(1) { !covered() }
    }
    /// The front one of the ordinary windows at a spot is another app's. `isApp`: helpers, which draw a part of the app itself, don't count.
    static func covers(_ p: CGPoint, _ pid: pid_t, _ all: [Drawing.Window], isApp: (pid_t) -> Bool) -> Bool {
        guard let top = all.first(where: { $0.alpha > 0.05 && $0.frame.contains(p) && ($0.pid == pid || ($0.layer == 0 && isApp($0.pid))) }) else { return false }
        return top.pid != pid
    }

    #if DEBUG
    /// What a test puts in place of the mouse, so that no test ever moves the person's: where it clicks, and for a drag where it lets go.
    @TaskLocal static var pretendMouse: (@Sendable (CGPoint, CGPoint?) -> Void)?
    /// Where one of the app's own checks gets its clicks instead of the person's pointer: see `Pretended`.
    nonisolated(unsafe) static var tapped: (@Sendable (CGPoint) async -> Void)?
    #endif

    static func tap(at p: CGPoint, button: Button, count: Int) async {
        #if DEBUG
        if let pretendMouse { return pretendMouse(p, nil) }
        if let tapped { return await tapped(p) }
        #endif
        let back = CGEvent(source: nil)?.location
        let src = CGEventSource(stateID: .hidSystemState)
        let (down, up): (CGEventType, CGEventType) = button == .right ? (.rightMouseDown, .rightMouseUp) : (.leftMouseDown, .leftMouseUp)
        post(tagged(CGEvent(mouseEventSource: src, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)))
        try? await Task.sleep(for: .milliseconds(15))
        for n in 1...max(1, min(count, 3)) {
            for type in [down, up] {
                let e = tagged(CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: button == .right ? .right : .left))
                e?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                post(e)
                try? await Task.sleep(for: .milliseconds(type == down ? 40 : 15))
            }
        }
        if let back { putPointer(at: back) }
    }

    /// Opens a control's shortcut menu without moving the pointer when the app allows it, otherwise right-clicks it.
    static func rightClick(_ c: Control, pid: pid_t) async throws -> Outcome {
        if let ref = c.ref {
            var acts: CFArray?
            AXUIElementCopyActionNames(ref, &acts)
            if ((acts as? [String]) ?? []).contains("AXShowMenu") {
                let before = Screen.fingerprint(pid)
                AXUIElementSetMessagingTimeout(ref, 1.0)
                let r = AXUIElementPerformAction(ref, "AXShowMenu" as CFString)
                // A menu that opened answers only when it closes, so no answer in time is what usually happens.
                if r == .success || r == .cannotComplete, await wait(1.0, until: { Screen.fingerprint(pid) != before }) { return .worked("Opened the menu for \(c.named)") }
            }
        }
        return try await clickOn(c, pid: pid, button: .right)
    }

    /// Double-clicks a control. Apps have no way to be asked for this, so the pointer moves there for a moment and comes back.
    static func doubleClick(_ c: Control, pid: pid_t) async throws -> Outcome {
        try await clickOn(c, pid: pid, count: 2)
    }

    /// Drags from one point to another with the left button held, then puts the pointer back.
    /// `again`: where both are now, once the app is in front. Nil: one of them is gone.
    public static func drag(from a: CGPoint, to b: CGPoint, pid: pid_t, label: Said, onto: Said? = nil, again: (() -> (CGPoint, CGPoint)?)? = nil) async -> Outcome {
        await drag(from: a, to: b, pid: pid, label: label, onto: onto, still: nil, again: again)
    }
    static func drag(from a: CGPoint, to b: CGPoint, pid: pid_t, label: Said, onto: Said? = nil, still: Sight.Still?, again: (() -> (CGPoint, CGPoint)?)? = nil) async -> Outcome {
        await Behind.inFront(pid, Step.drag(label.words, onto: onto?.words)) {
            var (a, b) = (a, b)
            if let again { guard let now = again() else { return .failed("Cancelled. Nothing was done.") }; (a, b) = now }
            return await Journal.own(dragged(label, onto), pid: pid) { await dragging(from: a, to: b, pid: pid, label: label, onto: onto, still) }
        }
    }
    private static func dragged(_ label: Said, _ onto: Said?) -> Said { onto.map { o in Said("Dragged \(label.words) onto \(o.words)") } ?? Said("Dragged \(label.words)") }
    private static func dragging(from a: CGPoint, to b: CGPoint, pid: pid_t, label: Said, onto: Said?, _ still: Sight.Still?) async -> Outcome {
        let before = Screen.fingerprint(pid)
        try? await Task.sleep(for: .milliseconds(120))
        // Both ends: what is let go over another app's window would be dropped there.
        guard await shows(pid, at: a), await shows(pid, at: b) else { return .failed("Another window is in the way, so I dragged nothing.") }
        await pull(from: a, to: b)
        if await came(pid, before, still) { return .worked(dragged(label, onto)) }
        return still?.moves == true ? .nothingChanged("I dragged \(label.words). This window moves by itself, so I can't tell whether that did anything.")
            : .nothingChanged("I dragged \(label.words), but I didn't see anything change.")
    }
    private static func pull(from a: CGPoint, to b: CGPoint) async {
        #if DEBUG
        if let pretendMouse { return pretendMouse(a, b) }
        #endif
        let back = CGEvent(source: nil)?.location, src = CGEventSource(stateID: .hidSystemState)
        func send(_ t: CGEventType, _ p: CGPoint) { post(tagged(CGEvent(mouseEventSource: src, mouseType: t, mouseCursorPosition: p, mouseButton: .left))) }
        send(.mouseMoved, a); try? await Task.sleep(for: .milliseconds(30))
        send(.leftMouseDown, a); try? await Task.sleep(for: .milliseconds(120))
        for i in 1...12 {
            let t = CGFloat(i) / 12
            send(.leftMouseDragged, CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t))
            try? await Task.sleep(for: .milliseconds(25))
        }
        send(.leftMouseUp, b)
        try? await Task.sleep(for: .milliseconds(30))
        if let back { putPointer(at: back) }
    }

    // MARK: clipboard

    /// Puts text in the app through the clipboard, for long text, then puts the clipboard back as it was.
    public static func paste(_ text: String, pid: pid_t) async -> Outcome {
        Behind.isBehind(pid) ? await Behind.inFront(pid, Step.keys("cmd+v")) { await pasting(text, pid: pid) } : await pasting(text, pid: pid)
    }
    /// Puts back what was on the clipboard, unless something was copied since: that is newer, and theirs. A clipboard tool may have written
    /// LordMouse's words once more, so when the count has moved the words themselves tell.
    static func giveBack(_ saved: [NSPasteboardItem], after text: String, count: Int, on pb: NSPasteboard) {
        guard pb.changeCount == count || pb.string(forType: .string) == text else { return }
        pb.clearContents(); if !saved.isEmpty { pb.writeObjects(saved) }
    }
    private static func pasting(_ text: String, pid: pid_t) async -> Outcome {
        let text = Typing.clean(text), box = Screen.focused(pid), pb = NSPasteboard.general
        let was = box.map(Journal.contents)
        let saved = pb.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let copy = NSPasteboardItem()
            for t in item.types { if let d = item.data(forType: t) { copy.setData(d, forType: t) } }
            return copy
        } ?? []
        pb.clearContents(); pb.setString(text, forType: .string)
        let mine = pb.changeCount, before = Screen.fingerprint(pid)
        key("cmd+v", pid: pid)
        let ok = await wait(1.5) { Screen.fingerprint(pid) != before }
        try? await Task.sleep(for: .milliseconds(150))
        giveBack(saved, after: text, count: mine, on: pb)
        guard ok else { return .nothingChanged("I pasted, but I didn't see the text appear.") }
        let o = Outcome.worked("Pasted \(text.count) characters")
        if let box, let was, case let n = Screen.node(box), Control.fieldRoles.contains(String(n.role.dropFirst(2))), !Typing.pressesReturn(text, box: Screen.name(n), pid: pid) {
            let c = Control(ref: box, role: String(n.role.dropFirst(2)), label: Screen.name(n).isEmpty ? Screen.textBox : Screen.name(n), frame: n.frame)
            Journal.shared.add(.init(what: o.said, place: .init(pid), way: .text(.init(box: box, control: c, typed: text, old: nil, before: was.hashValue, after: Journal.contents(box).hashValue,
                                                                                    spot: nil, cut: "", keyed: true, web: Screen.isWeb(box)))))
        } else { Journal.shared.add(.init(what: o.said, place: .init(pid), way: .never())) }
        return o
    }

    /// Copies what is selected in the app and returns it as text.
    public static func copySelection(pid: pid_t) async -> String? {
        let pb = NSPasteboard.general, was = pb.changeCount
        if !Behind.isBehind(pid) || !Behind.choose("cmd+c", pid: pid) { key("cmd+c", pid: pid) }
        guard await wait(1.0, until: { pb.changeCount != was }) else { return nil }
        return pb.string(forType: .string)
    }

    static func said(_ d: Language.Direction) -> Said {
        switch d { case .up: Said("Scrolled up"); case .down: Said("Scrolled down"); case .top: Said("Scrolled to the top"); case .bottom: Said("Scrolled to the bottom") }
    }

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
    /// `inside`: something in the part of the window that is meant, when more than one part scrolls.
    public static func scroll(_ d: Language.Direction, pid: pid_t, inside: CGRect? = nil, by: Double = Preferences.scrollBy.factor) async -> Outcome {
        guard let win = Screen.window(pid) else { return .failed("That app has no open window.") }
        var best: (AXUIElement, CGRect)?, stack = [win], seen = 0
        while let e = stack.popLast(), seen < 1500 {
            seen += 1
            let n = Screen.node(e)
            if n.role == "AXScrollArea", Screen.element(e, "AXVerticalScrollBar") != nil {
                let size = n.frame.width * n.frame.height, most = best.map { $0.1.width * $0.1.height }
                // The biggest one, or the smallest one around the thing that was named.
                if let inside { if n.frame.contains(CGPoint(x: inside.midX, y: inside.midY)), size < (most ?? .infinity) { best = (e, n.frame) } }
                else if size > (most ?? 0) { best = (e, n.frame) }
            }
            stack.append(contentsOf: n.children)
        }
        if let (area, frame) = best, let bar = Screen.element(area, "AXVerticalScrollBar"), let now = (Screen.attribute(bar, "AXValue") as? NSNumber)?.doubleValue {
            let content = Screen.node(area).children.map { Screen.node($0).frame.height }.max() ?? 0
            let page = content > frame.height ? min(1, frame.height * 0.85 * by / (content - frame.height)) : 0.2 * by
            let goal: Double = switch d { case .down: min(1, now + page); case .up: max(0, now - page); case .top: 0; case .bottom: 1 }
            if abs(goal - now) < 0.0005 { return d == .up || d == .top ? .worked("Already at the top") : .worked("Already at the bottom") }
            AXUIElementSetAttributeValue(bar, "AXValue" as CFString, NSNumber(value: goal))
            if await wait(0.4, until: { abs(((Screen.attribute(bar, "AXValue") as? NSNumber)?.doubleValue ?? now) - now) > 0.0005 }) { return moved(d, pid, .bar(bar, was: now)) }
        }
        let before = Screen.fingerprint(pid)
        // The app doesn't let that part be scrolled by its bar: the scroll wheel over the thing that was named does it.
        if let inside { return await Behind.inFront(pid, Step.scroll(d), inside) {
            await clear(at: CGPoint(x: inside.midX, y: inside.midY)) { await wheel(d, inside, pid: pid, before: before) }
        } }
        func page() async -> Bool {
            key(["down": "pagedown", "up": "pageup", "top": "home", "bottom": "end"][d.rawValue]!, pid: pid)
            return await wait(0.8) { Screen.fingerprint(pid) != before }
        }
        if await page() { return moved(d, pid, otherWay(d, nil)) }
        if Behind.isBehind(pid) { return await Behind.inFront(pid, Step.scroll(d)) { await page() ? moved(d, pid, otherWay(d, nil)) : .nothingChanged("I tried to scroll, but nothing moved.") } }
        return .nothingChanged("I tried to scroll, but nothing moved.")
    }
    private static func wheel(_ d: Language.Direction, _ inside: CGRect, pid: pid_t, before: Int) async -> Outcome {
        let p = CGPoint(x: inside.midX, y: inside.midY), back = CGEvent(source: nil)?.location
        try? await Task.sleep(for: .milliseconds(150))
        guard await shows(pid, at: p) else { return .failed("Another window is in the way, so I didn’t scroll.") }
        post(tagged(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)))
        let step: Int32 = d == .down || d == .bottom ? -120 : 120
        for _ in 0..<(d == .top || d == .bottom ? 80 : 5) {
            let e = tagged(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: d == .top || d == .bottom ? step * 5 : step, wheel2: 0, wheel3: 0))
            e?.location = p
            post(e)
            try? await Task.sleep(for: .milliseconds(12))
        }
        let moved = await wait(0.8) { Screen.fingerprint(pid) != before }
        if let back { putPointer(at: back) }
        return moved ? Self.moved(d, pid, otherWay(d, inside)) : .nothingChanged("I tried to scroll there, but nothing moved.")
    }
    private static func moved(_ d: Language.Direction, _ pid: pid_t, _ way: Journal.Way) -> Outcome {
        Journal.shared.add(.init(what: said(d), place: .init(pid), way: way, minor: true))
        return .worked(said(d))
    }
    /// A page back the other way. From the top or the bottom nobody knows where it was.
    private static func otherWay(_ d: Language.Direction, _ part: CGRect?) -> Journal.Way { d == .down ? .scroll(.up, inside: part) : d == .up ? .scroll(.down, inside: part) : .never() }
}

/// Finds apps and folders by the name people actually say.
public enum Finder_ {
    static let aliases = ["chrome": "google chrome", "vs code": "visual studio code", "vscode": "visual studio code", "code": "visual studio code", "word": "microsoft word",
        "excel": "microsoft excel", "powerpoint": "microsoft powerpoint", "outlook": "microsoft outlook", "teams": "microsoft teams", "edge": "microsoft edge",
        "settings": "system settings", "system preferences": "system settings", "app store": "app store", "brave": "brave browser", "zoom": "zoom us"]
    static let folders: [String: FileManager.SearchPathDirectory] = ["downloads": .downloadsDirectory, "documents": .documentDirectory, "desktop": .desktopDirectory,
        "pictures": .picturesDirectory, "photos folder": .picturesDirectory, "movies": .moviesDirectory, "videos": .moviesDirectory, "music folder": .musicDirectory, "applications": .applicationDirectory]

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
        // "Rechner" and "計算機" are Calculator too. A name in English comes first.
        for (_, url) in out { for n in localNames(url) where out[n] == nil { out[n] = url } }
        return out
    }

    /// What an app is called in the other languages LordMouse speaks. Read once, from the app itself.
    private static func localNames(_ app: URL) -> [String] {
        names.lock.lock(); defer { names.lock.unlock() }
        if let known = names.found[app.path] { return known }
        let res = app.appendingPathComponent("Contents/Resources")
        let all = (try? Data(contentsOf: res.appendingPathComponent("InfoPlist.loctable"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        var out: [String] = []
        for l in ["de", "es", "fr", "hi", "it", "ja", "ko", "nl", "pt_BR", "pt-BR", "pt", "zh_CN", "zh-Hans"] {
            let d = all?[l] as? [String: Any] ?? (all == nil ? NSDictionary(contentsOf: res.appendingPathComponent(l + ".lproj/InfoPlist.strings")) as? [String: Any] : nil)
            for k in ["CFBundleDisplayName", "CFBundleName"] {
                if let n = (d?[k] as? String).map(Words.plain), !n.isEmpty, !out.contains(n) { out.append(n) }
            }
        }
        names.found[app.path] = out
        return out
    }
    private final class Names: @unchecked Sendable { let lock = NSLock(); var found: [String: [String]] = [:] }
    private static let names = Names()

    /// Well-known websites by the name people call them. An installed app with that exact name comes first.
    static let sites = ["youtube": "https://www.youtube.com", "gmail": "https://mail.google.com", "google": "https://www.google.com",
        "google maps": "https://www.google.com/maps", "google drive": "https://drive.google.com", "google docs": "https://docs.google.com",
        "google sheets": "https://sheets.google.com", "google calendar": "https://calendar.google.com", "google translate": "https://translate.google.com",
        "google meet": "https://meet.google.com", "google photos": "https://photos.google.com", "facebook": "https://www.facebook.com",
        "instagram": "https://www.instagram.com", "whatsapp": "https://web.whatsapp.com", "whatsapp web": "https://web.whatsapp.com",
        "twitter": "https://x.com", "linkedin": "https://www.linkedin.com", "github": "https://github.com", "netflix": "https://www.netflix.com",
        "wikipedia": "https://www.wikipedia.org", "reddit": "https://www.reddit.com", "chatgpt": "https://chatgpt.com",
        "telegram": "https://web.telegram.org", "spotify": "https://open.spotify.com"]

    /// The address of a site's own search results, for "search youtube for lofi".
    public static func siteSearch(_ site: String, _ words: String, language: String = "en") -> String? {
        let q = words.split(whereSeparator: \.isWhitespace).joined(separator: " ").utf8.map { b -> String in
            let c = Character(UnicodeScalar(b))
            return c.isASCII && (c.isLetter || c.isNumber || "-_.~".contains(c)) ? String(c) : c == " " ? "+" : String(format: "%%%02X", b)
        }.joined()
        if q.isEmpty { return nil }
        switch site.lowercased() {
        case "google": return "https://www.google.com/search?q=\(q)"
        case "youtube": return "https://www.youtube.com/results?search_query=\(q)"
        case "bing": return "https://www.bing.com/search?q=\(q)"
        case "wikipedia": return "https://\(language).wikipedia.org/w/index.php?search=\(q)"
        case "google maps", "maps": return "https://www.google.com/maps/search/\(q)"
        default: return nil
        }
    }

    public enum Target: Equatable {
        case app(URL), folder(URL), web(URL)
        /// A page of System Settings, and one of LordMouse's own Settings.
        case pane(String, URL), own(Int)
        /// "Calculator", "Downloads" or "apple.com".
        public var name: String {
            switch self { case .app(let u): u.deletingPathExtension().lastPathComponent; case .folder(let u): u.path == NSHomeDirectory() ? "home folder" : u.lastPathComponent; case .web(let u): u.host() ?? u.absoluteString; case .pane(let n, _): n; case .own: Said("LordMouse Settings").text }
        }
    }

    /// How the names of files end that no website's name does.
    private static let files: Set<String> = ["js", "ts", "jsx", "tsx", "json", "txt", "pdf", "html", "htm", "css", "xml", "csv", "png", "jpg", "jpeg", "gif", "docx", "xlsx", "pptx", "exe", "dmg", "php", "cpp", "swift"]
    /// The website a browser opens for these words in its address bar, or nil when it searches for them. Browsers take spaces and line breaks
    /// after a site's name too, so those hide nothing.
    static func address(_ text: String) -> URL? {
        // As browsers read it: without what can't be seen, wide letters and dots like the narrow ones, and what is behind "view-source:".
        let seen = String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.properties.generalCategory != .format && !CharacterSet.newlines.contains($0) && $0 != "\t" }))
        let t = seen.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: #"^(?:view-source:\s*)+"#, with: "", options: [.regularExpression, .caseInsensitive])
        let hasWay = t.range(of: #"^https?:[/\\]*"#, options: [.regularExpression, .caseInsensitive]), rest = hasWay.map { String(t[$0.upperBound...]) } ?? t
        let place = rest.prefix { !"/?#\\".contains($0) }, host = place.split(separator: "@").last.map(String.init) ?? ""
        guard !host.isEmpty, !host.contains(where: \.isWhitespace) else { return nil }
        let dotted = host.replacingOccurrences(of: "。", with: "."), more = place.count < rest.count || dotted.contains(":")
        // "3.14" and "node.js" are searched for, unless something after them says otherwise.
        let named = dotted.range(of: #"^(?:[\p{L}\p{M}\p{N}_-]+\.)+(?:[\p{L}\p{M}]{2,}|xn--[a-z0-9-]+)\.?(?::\d+)?$"#, options: [.regularExpression, .caseInsensitive]) != nil
            && (more || !files.contains(dotted.lowercased().split(separator: ".").last.map(String.init) ?? ""))
            || dotted.range(of: more ? #"^\d+(?:\.\d+)+(?::\d+)?$"# : #"^\d+(?:\.\d+){3}$"#, options: .regularExpression) != nil
        guard named || hasWay != nil || host.range(of: #"^(?:[\p{L}\p{N}-]+|\[[0-9a-f:.]+\]):\d+$"#, options: [.regularExpression, .caseInsensitive]) != nil else { return nil }
        return URL(string: "https://" + rest.replacingOccurrences(of: "\\", with: "/").replacingOccurrences(of: "。", with: "."), encodingInvalidCharacters: true)
    }

    public static func resolve(_ spoken: String, apps: [String: URL]) -> Target? {
        if let t = find(spoken, apps: apps) { return t }
        // The same without "the" and "app" in other languages: "die Notizen-App", "メモアプリ".
        for s in Words.bare(spoken) { if let t = find(s, apps: apps) { return t } }
        // Only a website opens in a new tab at once: for an app it takes knowing the app.
        if let site = asksAnew(spoken), case .web(let u)? = resolve(site, apps: apps) { return .web(u) }
        return nil
    }

    private static func find(_ spoken: String, apps: [String: URL]) -> Target? {
        if let page = page(spoken) { return page }
        let said = Language.norm(spoken), n = said.hasPrefix("my ") && isFolder(String(said.dropFirst(3))) ? String(said.dropFirst(3)) : said
        if let u = homeFolder(n) { return .folder(u) }
        let plain = Words.plain(spoken), known = Words.english[plain]
        if let d = folders[n] ?? known.flatMap({ folders[$0] }), let u = FileManager.default.urls(for: d, in: d == .applicationDirectory ? .localDomainMask : .userDomainMask).first { return .folder(u) }
        for k in [n, aliases[n] ?? n, n.replacingOccurrences(of: " ", with: ""), plain, known ?? n] { if let u = apps[k] { return .app(u) } }
        if let k = apps.keys.first(where: { $0.replacingOccurrences(of: " ", with: "") == n.replacingOccurrences(of: " ", with: "") }) { return .app(apps[k]!) }
        // "gmail" is Gmail, not a misspelling of the Mail app.
        if let u = (sites[n] ?? known.flatMap { sites[$0] }).flatMap(URL.init(string:)) { return .web(u) }
        // A site's own search address holds words as they were said, capitals and all.
        if spoken.hasPrefix("https://"), !spoken.contains(" "), let u = URL(string: spoken), u.host() != nil { return .web(u) }
        let s = Words.dots(spoken.lowercased().replacingOccurrences(of: " dot ", with: ".")).trimmingCharacters(in: .whitespaces)
        if s.range(of: #"^(?:https?://)?(?:[a-z0-9-]+\.)+[a-z]{2,}(?:/\S*)?$"#, options: .regularExpression) != nil, !s.hasSuffix(".app") {
            return URL(string: s.hasPrefix("http") ? s : "https://" + s).map { .web($0) }
        }
        return nil
    }

    /// `anew`: a website gets a tab of its own, even if it is open already.
    @MainActor public static func open(_ t: Target, inFront: Bool = true, anew: Bool = false) async -> (Outcome, pid_t?) {
        switch t {
        case .own(let tab):
            guard Run.current.atTheMac, let showOwn else { return (.failed(Policy.onlyThePerson), nil) }
            showOwn(tab)
            return (.worked("Opened LordMouse Settings"), nil)
        case .app(let url):
            let name = url.deletingPathExtension().lastPathComponent
            do {
                let how = NSWorkspace.OpenConfiguration(); how.activates = inFront
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: how), pid = app.processIdentifier
                // Its window can only be waited for in an app LordMouse may look at.
                for _ in 0..<60 { if app.isFinishedLaunching, !AXIsProcessTrusted() || Screen.blocked(pid) || Screen.window(pid) != nil { break }; try? await Task.sleep(for: .milliseconds(50)) }
                return (app.isTerminated ? .failed("\(name) closed again right away.") : .worked("Opened \(name)"), app.processIdentifier)
            } catch { return (.failed("\(name) wouldn't open: \(error.localizedDescription)"), nil) }
        case .pane(let name, let url): return await openPane(name, url, inFront: inFront)
        case .folder(let url), .web(let url):
            if inFront || Behind.on, !anew, !url.isFileURL, let (o, pid) = await OpenTabs.go(url) { return (o, pid) }
            // Without coming to the front, for a task that is done behind the person's other windows.
            if !inFront, let with = NSWorkspace.shared.urlForApplication(toOpen: url) {
                let how = NSWorkspace.OpenConfiguration(); how.activates = false
                do {
                    let app = try await NSWorkspace.shared.open([url], withApplicationAt: with, configuration: how)
                    try? await Task.sleep(for: .milliseconds(600))
                    return (.worked("Opened \(t.name)"), app.processIdentifier)
                } catch { return (.failed("macOS couldn't open \(t.name)."), nil) }
            }
            let ok = NSWorkspace.shared.open(url)
            try? await Task.sleep(for: .milliseconds(600))
            // A browser that has to start first takes longer to come to the front.
            if ok, let app = NSWorkspace.shared.urlForApplication(toOpen: url)?.standardizedFileURL {
                for _ in 0..<50 { if NSWorkspace.shared.frontmostApplication?.bundleURL?.standardizedFileURL == app { break }; try? await Task.sleep(for: .milliseconds(100)) }
            }
            let name = url.isFileURL ? t.name : (url.host() ?? url.absoluteString)
            return (ok ? .worked("Opened \(name)") : .failed("macOS couldn't open \(name)."), NSWorkspace.shared.frontmostApplication?.processIdentifier)
        }
    }
}

extension Result where Failure == any Error {
    init(_ body: () async throws -> Success) async { do { self = .success(try await body()) } catch { self = .failure(error) } }
}
