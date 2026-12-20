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
        let fKey = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10, kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15,
                    kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20].contains(Int(e.keyCode))
        guard m & (controlKey | optionKey | cmdKey) != 0 || fKey else { return nil }
        self.init(key: Int(e.keyCode), mods: m)
    }
    init(key: Int, mods: Int) { self.key = key; self.mods = mods }
}

extension Notification.Name {
    static let shortcutChanged = Notification.Name("LordMouse.shortcutChanged")
    static let dockChanged = Notification.Name("LordMouse.dockChanged")
    static let wakeChanged = Notification.Name("LordMouse.wakeChanged")
    static let phoneChanged = Notification.Name("LordMouse.phoneChanged")
}

/// "Press the new shortcut" button for Settings.
struct ShortcutRecorder: View {
    @State private var current = Shortcut.current
    @State private var recording = false
    @State private var note = ""
    @State private var monitor: Any?

    var body: some View {
        LabeledContent("Shortcut") {
            HStack {
                Button(recording ? String(localized: "Press the new shortcut…") : current.title) { recording ? stop() : start() }
                    .frame(minWidth: 120)
                if current != .standard, !recording { Button("Reset") { save(.standard) } }
            }
        }
        if !note.isEmpty { Text(note).font(.callout).foregroundStyle(.orange) }
    }
    func start() {
        recording = true; note = ""
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            if e.keyCode == UInt16(kVK_Escape), e.modifierFlags.intersection([.control, .option, .command]).isEmpty { stop(); return nil }
            guard let s = Shortcut(e) else { note = String(localized: "Use ⌃, ⌥ or ⌘ with a key, or an F key."); return nil }
            save(s); stop(); return nil
        }
    }
    func stop() { recording = false; if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    func save(_ s: Shortcut) {
        Shortcut.current = s; current = s
        if (NSApp.delegate as? AppDelegate)?.key == nil { note = String(localized: "\(s.title) is used by another app. Pick another.") }
    }
}

/// Notices when the person uses the mouse or keyboard while LordMouse works, so it can step aside.
@MainActor final class TouchWatch {
    private var monitor: Any?
    private(set) var lastTouch = Date.distantPast
    var onTouch: () -> Void = {}

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown, .scrollWheel, .leftMouseDragged]) { [weak self] e in
            // LordMouse's own clicks and keys carry a mark; only the person's count.
            if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == Hands.mark { return }
            if e.type == .scrollWheel, abs(e.scrollingDeltaY) + abs(e.scrollingDeltaX) < 2 { return }
            MainActor.assumeIsolated { self?.lastTouch = Date(); self?.onTouch() }
        }
    }
    func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }
    var idle: TimeInterval { Date().timeIntervalSince(lastTouch) }
}
