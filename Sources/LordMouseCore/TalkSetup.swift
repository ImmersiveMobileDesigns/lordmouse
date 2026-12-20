import Foundation

/// What still stands between the person and talking to LordMouse. Setup shows it as one row with one button.
public enum VoiceState: Equatable, Sendable {
    case on
    /// Nothing is refused: one button asks macOS for what's missing and gets the speech files.
    case off
    case noMicrophone
    /// The person said no before. macOS doesn't ask twice, so only they can change it, in System Settings.
    case microphoneRefused, speechRefused
    /// Before macOS 26 the speech files come with Dictation.
    case needsDictation
    case noLanguage

    public static func now(microphone: Bool, hearing: Voice.Access, speech: Voice.Access, files: Voice.Files) -> VoiceState {
        if files == .noLanguage { return .noLanguage }
        if !microphone { return .noMicrophone }
        if hearing == .refused { return .microphoneRefused }
        if speech == .refused { return .speechRefused }
        if hearing == .notAsked || speech == .notAsked || files == .canGet { return .off }
        return files == .withDictation ? .needsDictation : .on
    }
    /// Where in System Settings the person can put it right.
    public var settings: URL? {
        switch self {
        case .on, .off, .noLanguage: nil
        case .noMicrophone: URL(string: "x-apple.systempreferences:com.apple.Sound-Settings.extension?input")
        case .microphoneRefused: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
        case .speechRefused: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_SpeechRecognition")
        case .needsDictation: URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")
        }
    }
}

/// Whether macOS uses the same keys as LordMouse's shortcut.
public enum KeyClash: Equatable, Sendable {
    /// They also switch between keyboard languages. ⌃⌥Space is one of macOS's own choices for that.
    case languages
    /// Another macOS shortcut, like Spotlight's.
    case macOS

    /// A key and its modifiers, in Carbon's numbers.
    public struct Keys: Hashable, Sendable {
        public var key: Int, mods: Int
        public init(key: Int, mods: Int) { self.key = key; self.mods = mods }
    }

    /// `used`: the macOS shortcuts that are turned on. `switching`: the keys set for switching languages, on or off.
    /// With one keyboard language there's nothing to switch, so those keys do nothing and there's no clash.
    public static func find(_ k: Keys, used: Set<Keys>, switching: Set<Keys>, languages: Int) -> KeyClash? {
        guard used.contains(k) else { return nil }
        if switching.contains(k) { return languages > 1 ? .languages : nil }
        return .macOS
    }

    /// The keys for "previous" and "next source in Input menu", from macOS's own list (`AppleSymbolicHotKeys`).
    /// It only holds what was ever changed; the rest is as macOS sets it, ⌃Space and ⌃⌥Space.
    public static func switching(_ saved: [String: Any]) -> Set<Keys> {
        let standard = ["60": Keys(key: 49, mods: control), "61": Keys(key: 49, mods: control | option)]
        return Set(standard.map { id, k in
            guard let v = (saved[id] as? [String: Any])?["value"] as? [String: Any], let p = v["parameters"] as? [Int], p.count == 3 else { return k }
            return Keys(key: p[1], mods: carbon(p[2]))
        })
    }
    static let command = 1 << 8, shift = 1 << 9, option = 1 << 11, control = 1 << 12
    /// That list has AppKit's modifier numbers.
    static func carbon(_ m: Int) -> Int {
        (m & 1 << 17 != 0 ? shift : 0) | (m & 1 << 18 != 0 ? control : 0) | (m & 1 << 19 != 0 ? option : 0) | (m & 1 << 20 != 0 ? command : 0)
    }
}
