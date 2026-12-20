import Carbon.HIToolbox
import Foundation

/// Which key types which character on the person's own keyboard. On a German one Y and Z have changed places, on a French one A and Q,
/// so a key found by its place on an American keyboard would be another shortcut.
public struct KeyLayout: Sendable {
    /// What the keys type alone, with ⌘ and with ⇧. With ⌘ held a Russian or Greek keyboard types Latin letters, and "Dvorak - QWERTY ⌘" those of QWERTY.
    var plain: [String: CGKeyCode] = [:], command: [String: CGKeyCode] = [:], shifted: [String: CGKeyCode] = [:]

    init(_ source: TISInputSource) {
        guard let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data, kind = UInt32(LMGetKbdType())
        func table(_ mods: Int) -> [String: CGKeyCode] {
            var all: [String: CGKeyCode] = [:]
            // The number pad comes after 50. Key 10 is the extra one of European keyboards: only for what no other key types.
            for k in (0...50).filter({ $0 != 10 }) + [10] {
                var dead: UInt32 = 0, n = 0, c = [UniChar](repeating: 0, count: 4)
                let ok = data.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(k), UInt16(kUCKeyActionDown), UInt32(mods >> 8 & 0xff), kind, OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &c) }
                let s = String(utf16CodeUnits: c, count: n).lowercased()
                if ok == noErr, !s.isEmpty, all[s] == nil { all[s] = CGKeyCode(k) }
            }
            return all
        }
        plain = table(0); command = table(cmdKey); shifted = table(shiftKey)
    }

    /// The key for one character, and whether it needs ⇧. Nil when this keyboard has no key for it: another one would do something else.
    func key(_ c: String, command held: Bool) -> (code: CGKeyCode, shift: Bool)? {
        if let k = held ? command[c] ?? plain[c] : plain[c] ?? command[c] { return (k, false) }
        // "Zoom in" is written ⌘=, but it is + that people press for it.
        if c == "=", let k = plain["+"] { return (k, false) }
        // macOS uses the key in this place, whatever it types.
        if c == "`" { return (50, false) }
        // A French keyboard types its numbers with ⇧, and its shortcuts have them without.
        return shifted[c].map { ($0, !c.allSatisfy(\.isNumber)) }
    }

    /// The character that ⌥ with this key types, like "€" or an accent, or nil for one that shows nothing. `shift`: ⌥⇧.
    public static func option(_ key: Int, shift: Bool, on source: TISInputSource? = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()) -> String? {
        guard let source, let p = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data
        var dead: UInt32 = 0, n = 0, c = [UniChar](repeating: 0, count: 4)
        let mods = UInt32((optionKey | (shift ? shiftKey : 0)) >> 8 & 0xff)
        _ = data.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDown), mods, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, 4, &n, &c) }
        let s = String(utf16CodeUnits: c, count: n)
        return s.unicodeScalars.contains { !$0.properties.isWhitespace && $0.properties.generalCategory != .control && !(0xF700...0xF8FE ~= $0.value) } ? s : nil
    }

    // MARK: the person's own

    private final class Kept: @unchecked Sendable { let lock = NSLock(); var now: KeyLayout?, watching = false }
    private static let kept = Kept()
    /// The keyboard that is chosen now, or nil when macOS doesn't say in time.
    static var current: KeyLayout? {
        func known() -> KeyLayout? { kept.lock.withLock { kept.now } }
        if let k = known() { return k }
        // macOS answers this only on the main thread.
        if Thread.isMainThread { read(); return known() }
        let done = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { read(); done.signal() }
        _ = done.wait(timeout: .now() + 0.5)
        return known()
    }
    private static func read() {
        let sources = [TISCopyCurrentKeyboardLayoutInputSource(), TISCopyCurrentASCIICapableKeyboardLayoutInputSource()].compactMap { $0?.takeRetainedValue() }
        // An old keyboard layout can come without its table, and one for another script without Latin letters.
        let found = sources.lazy.map(KeyLayout.init).first { $0.key("a", command: true) != nil }
        let watch = kept.lock.withLock { kept.now = found; defer { kept.watching = true }; return !kept.watching }
        guard watch else { return }
        DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { _ in read() }
    }
}

extension Hands {
    /// The key for the last part of a shortcut, on the person's keyboard. Only the keys LordMouse has names for: the rules for shortcuts know no others.
    static func code(_ key: String, command: Bool, on layout: KeyLayout? = .current) -> (code: CGKeyCode, shift: Bool)? {
        guard let fixed = codes[key] else { return nil }
        guard key.count == 1, let layout else { return (fixed, false) }
        return layout.key(key, command: command)
    }
    /// Whether the person's keyboard has these keys at all. A German one has no key for ⌘⇧].
    public static func has(_ keys: String) -> Bool {
        let parts = KeyCombo.canonical(keys)?.split(separator: "+").map(String.init) ?? []
        return parts.last.flatMap { code($0, command: parts.contains("cmd")) } != nil
    }
}

extension KeyClash {
    /// Whether people press these all day, so that LordMouse must not take them from every app: ⌘C, ⌥⌫, ⌃A. Space and the F keys are free with any modifier.
    public static func isBusy(_ k: Keys, function: Bool) -> Bool { !function && k.key != kVK_Space && [command, command | shift, control, option].contains(k.mods) }
    /// Tab, Delete and Esc do something of their own with nearly every modifier.
    public static func isTaken(_ k: Keys) -> Bool { [kVK_Tab, kVK_Delete, kVK_ForwardDelete, kVK_Escape].contains(k.key) }
}
