import AppKit
import Carbon.HIToolbox
import LordMouseCore
import SwiftUI

/// The talk shortcut. Starts as ⌃⌥Space; people can record their own in Settings.
struct Shortcut: Equatable {
    var key: Int, mods: Int      // Carbon key code and modifier flags

    static let standard = Shortcut(key: kVK_Space, mods: controlKey | optionKey)
    static var current: Shortcut {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "shortcut.key") != nil else { return standard }
            return Shortcut(key: d.integer(forKey: "shortcut.key"), mods: d.integer(forKey: "shortcut.mods"))
        }
        set {
            UserDefaults.standard.set(newValue.key, forKey: "shortcut.key"); UserDefaults.standard.set(newValue.mods, forKey: "shortcut.mods")
            NotificationCenter.default.post(name: .shortcutChanged, object: nil)
        }
    }

    /// Like "⌃⌥Space".
    var title: String {
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey != 0 { s += "⌥" }
        if mods & shiftKey != 0 { s += "⇧" }
        if mods & cmdKey != 0 { s += "⌘" }
        return s + Self.name(key)
    }
    /// Each key on its own, as printed on a keyboard: its symbol, if it has one, and its name.
    var caps: [(symbol: String, name: String)] {
        var c: [(String, String)] = []
        if mods & controlKey != 0 { c.append(("⌃", String(localized: "key.control", defaultValue: "Control", comment: "The name on the ⌃ key of a keyboard"))) }
        if mods & optionKey != 0 { c.append(("⌥", String(localized: "key.option", defaultValue: "Option", comment: "The name on the ⌥ key of a keyboard"))) }
        if mods & shiftKey != 0 { c.append(("⇧", String(localized: "key.shift", defaultValue: "Shift", comment: "The name on the ⇧ key of a keyboard"))) }
        if mods & cmdKey != 0 { c.append(("⌘", String(localized: "key.command", defaultValue: "Command", comment: "The name on the ⌘ key of a keyboard"))) }
        return c + [("", Self.name(key))]
    }

    /// Whether macOS has the same keys turned on for something of its own.
    var clash: KeyClash? {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let all = list?.takeRetainedValue() as? [[String: Any]] else { return nil }
        let used = Set(all.compactMap { d -> KeyClash.Keys? in
            guard d[kHISymbolicHotKeyEnabled] as? Bool == true, let k = d[kHISymbolicHotKeyCode] as? Int, let m = d[kHISymbolicHotKeyModifiers] as? Int else { return nil }
            return .init(key: k, mods: m)
        })
        let saved = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys") ?? [:]
        return KeyClash.find(.init(key: key, mods: mods), used: used, switching: KeyClash.switching(saved), languages: Self.keyboardLanguages)
    }
    /// How many keyboard languages the person can switch between.
    static var keyboardLanguages: Int {
        let only = [kTISPropertyInputSourceCategory: kTISCategoryKeyboardInputSource!, kTISPropertyInputSourceIsSelectCapable: true] as [CFString: Any]
        return (TISCreateInputSourceList(only as CFDictionary, false)?.takeRetainedValue() as? [TISInputSource])?.count ?? 1
    }
    #if DEBUG
    @MainActor static var pretend: String?      // the warning in test pictures; empty for none
    #endif
    /// What to tell the person about these keys, if anything.
    @MainActor var warning: String? {
        #if DEBUG
        if let p = Self.pretend { return p.isEmpty ? nil : p }
        #endif
        let app = NSApp.delegate as? AppDelegate
        if app?.key == nil { return String(localized: "\(title) is used by another app. Pick another.") }
        if self == app?.held, Self.current != self { return Self.stands(self, for: .current) }
        return Self.words(clash)
    }
    /// What to try when another app has the chosen keys, in this order.
    static let others = [standard, Shortcut(key: kVK_Space, mods: optionKey | shiftKey), Shortcut(key: kVK_Space, mods: controlKey | shiftKey), Shortcut(key: kVK_ANSI_L, mods: controlKey | optionKey)]
    /// The keys that work now: the chosen ones, or those that stand in for them.
    @MainActor static var working: Shortcut { (NSApp.delegate as? AppDelegate)?.held ?? current }
    static func stands(_ s: Shortcut, for wanted: Shortcut) -> String { String(localized: "\(wanted.title) is used by another app, so LordMouse uses \(s.title).") }
    static func words(_ c: KeyClash?) -> String? {
        switch c {
        case .languages: String(localized: "These keys also switch your keyboard language. Choose others to avoid mix-ups.")
        case .macOS: String(localized: "macOS uses these keys too. Choose others to avoid mix-ups.")
        case nil: nil
        }
    }

    static let functionKeys: Set<Int> = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                                         kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
    /// Why these can't be the new shortcut. A shortcut is taken from every app, so it can't be one that people type or work with all day.
    /// Only new ones are checked: nobody loses the keys they chose before.
    var trouble: String? {
        let k = KeyClash.Keys(key: key, mods: mods)
        if KeyClash.isTaken(k) { return String(localized: "Apps use \(title) all the time. Choose another key.") }
        if mods == optionKey || mods == optionKey | shiftKey, let c = KeyLayout.option(key, shift: mods != optionKey) { return String(localized: "\(title) types “\(c)” on your keyboard. Hold ⌃ or ⌘ with it too.") }
        return KeyClash.isBusy(k, function: Self.functionKeys.contains(key)) ? String(localized: "Apps use \(title) all the time. Hold one more of ⌃, ⌥, ⇧ or ⌘ with it.") : nil
    }

    static func name(_ key: Int) -> String {
        let named: [Int: String] = [
            kVK_Space: String(localized: "key.space", defaultValue: "Space", comment: "The space bar, in a shortcut like ⌃⌥Space"),
            kVK_Return: String(localized: "key.return", defaultValue: "Return", comment: "The Return key, in a shortcut like ⌃⌥Return"),
            kVK_Tab: String(localized: "key.tab", defaultValue: "Tab", comment: "The Tab key, in a shortcut like ⌃⌥Tab"),
            kVK_Escape: String(localized: "key.esc", defaultValue: "Esc", comment: "The Escape key, in a shortcut like ⌃⌥Esc"),
            kVK_Delete: String(localized: "key.delete", defaultValue: "Delete", comment: "The Delete key, in a shortcut like ⌃⌥Delete"),
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6", kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10",
            kVK_F11: "F11", kVK_F12: "F12", kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18", kVK_F19: "F19",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓", kVK_ANSI_Grave: "`"]
        if let n = named[key] { return n }
        // The character this key types on the person's keyboard layout.
        guard let src = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let ptr = TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) else { return String(localized: "Key \(key)") }
        let data = Unmanaged<CFData>.fromOpaque(ptr).takeUnretainedValue() as Data
        var dead: UInt32 = 0, len = 0, chars = [UniChar](repeating: 0, count: 4)
        let ok = data.withUnsafeBytes { raw in
            UCKeyTranslate(raw.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
                           OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &len, &chars)
        }
        return ok == noErr && len > 0 ? String(utf16CodeUnits: chars, count: len).uppercased() : String(localized: "Key \(key)")
    }

    /// From a key press in the recorder. Needs at least one of ⌃ ⌥ ⌘, or an F key, so it can't steal ordinary typing.
    init?(_ e: NSEvent) {
        var m = 0
        if e.modifierFlags.contains(.control) { m |= controlKey }
        if e.modifierFlags.contains(.option) { m |= optionKey }
        if e.modifierFlags.contains(.shift) { m |= shiftKey }
        if e.modifierFlags.contains(.command) { m |= cmdKey }
        let fKey = Self.functionKeys.contains(Int(e.keyCode))
        guard m & (controlKey | optionKey | cmdKey) != 0 || fKey else { return nil }
        self.init(key: Int(e.keyCode), mods: m)
    }
    init(key: Int, mods: Int) { self.key = key; self.mods = mods }
}

extension Notification.Name {
    static let shortcutChanged = Notification.Name("LordMouse.shortcutChanged")
    static let dockChanged = Notification.Name("LordMouse.dockChanged")
    static let wakeChanged = Notification.Name("LordMouse.wakeChanged")
    static let keysChanged = Notification.Name("LordMouse.keysChanged")
    static let phoneChanged = Notification.Name("LordMouse.phoneChanged")
    static let arrowChanged = Notification.Name("LordMouse.arrowChanged")
}

/// Waits for the person to press a new shortcut. Settings and Setup both use it.
@MainActor final class KeyRecorder: ObservableObject {
    @Published var current = Shortcut.working
    @Published private(set) var recording = false
    @Published var note = ""
    /// The one that is waiting now. The old shortcut still belongs to LordMouse then, so it arrives there and not here.
    private(set) static weak var waiting: KeyRecorder?
    private var monitor: Any?, leaving: [NSObjectProtocol] = []

    /// Looks at the keys as they are now: they, or macOS's own shortcuts, can have changed elsewhere.
    func look() { guard !recording else { return }; current = .working; note = current.warning ?? "" }
    func start() {
        guard !recording else { return }
        recording = true; note = ""; Self.waiting = self
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self else { return e }
            return MainActor.assumeIsolated { self.pressed(e) } ? nil : e
        }
        // The window closed, or the person went to another app: nobody is choosing keys any more.
        for n in [NSWindow.willCloseNotification, NSApplication.didResignActiveNotification] {
            leaving.append(NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.stop() } })
        }
    }
    private func pressed(_ e: NSEvent) -> Bool {
        if e.keyCode == UInt16(kVK_Escape), e.modifierFlags.intersection([.control, .option, .command]).isEmpty { stop(); return true }
        guard let s = Shortcut(e) else { note = String(localized: "Use ⌃, ⌥ or ⌘ with a key, or an F key."); return true }
        if let no = s.trouble { note = no; return true }
        stop(); save(s); return true
    }
    func stop() {
        guard recording else { return }
        recording = false; Self.waiting = nil
        if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil
        leaving.forEach(NotificationCenter.default.removeObserver); leaving = []
        look()
    }
    /// Keys that another app has are not taken, and the old ones stay.
    func save(_ s: Shortcut) {
        if let app = NSApp.delegate as? AppDelegate, app.held != s, HotKey(s.key, s.mods, { _ in }) == nil {
            look(); note = String(localized: "\(s.title) is used by another app. Choose other keys."); return
        }
        Shortcut.current = s; look()
    }
}

/// "Press the new shortcut" button for Settings.
struct ShortcutRecorder: View {
    @StateObject private var r = KeyRecorder()

    var body: some View {
        LabeledContent("Shortcut") {
            HStack {
                Button(r.recording ? String(localized: "Press the new shortcut…") : r.current.title) { r.recording ? r.stop() : r.start() }
                    .frame(minWidth: 120)
                if r.current != .standard, !r.recording { Button("Reset") { r.save(.standard) } }
            }
        }
        .onAppear { r.look() }.onDisappear { r.stop() }
        if !r.note.isEmpty { Text(r.note).font(.callout).foregroundStyle(.orange) }
    }
}

/// Notices when the person uses the mouse or keyboard while LordMouse works, so it can step aside.
@MainActor final class TouchWatch {
    private var monitor: Any?, hand = Steady()
    private(set) var lastTouch = Date.distantPast
    var onTouch: () -> Void = {}

    func start() {
        guard monitor == nil, !Unseen.on else { return }
        // With a shaky pointer the movements in between tell a click that is meant from a stray one.
        let steady = Preferences.steady
        hand = Steady()
        var kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel, .leftMouseDragged]
        if steady { kinds.formUnion([.mouseMoved, .rightMouseDragged, .otherMouseDragged, .leftMouseUp, .rightMouseUp, .otherMouseUp]) }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] e in
            // LordMouse's own clicks and keys carry a mark; only the person's count.
            let own = e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Hands.mark
            if steady, e.type != .keyDown {
                MainActor.assumeIsolated { if self?.isMeant(e, own: own) == true { self?.lastTouch = Date(); self?.onTouch() } }
                return
            }
            if own { return }
            if e.type == .scrollWheel, abs(e.scrollingDeltaY) + abs(e.scrollingDeltaX) < 2 { return }
            MainActor.assumeIsolated { self?.lastTouch = Date(); self?.onTouch() }
        }
    }
    private func isMeant(_ e: NSEvent, own: Bool) -> Bool {
        if own { hand.ours(e.timestamp); return false }
        let did: Steady.Did = switch e.type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: .press
        case .leftMouseUp, .rightMouseUp, .otherMouseUp: .release
        // A mouse's wheel counts in lines, a trackpad in points.
        case .scrollWheel: .wheel((e.scrollingDeltaY + e.scrollingDeltaX) * (e.hasPreciseScrollingDeltas ? 1 : 10))
        default: .move
        }
        return hand.uses(e.timestamp, NSEvent.mouseLocation, did)
    }
    func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    var idle: TimeInterval { Date().timeIntervalSince(lastTouch) }
}
