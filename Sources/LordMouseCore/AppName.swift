import AppKit

/// The app an AI agent named. Case, accents, spaces and most signs don't matter, but + and # do: "Notepad" isn't "Notepad++".
public enum AppName {
    private static func key(_ s: String) -> String {
        plain(s).folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).filter { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "#" }
    }
    private static func signs(_ s: String) -> String { s.filter { $0 == "+" || $0 == "#" } }
    /// "Notes.app" means Notes.
    private static func plain(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.lowercased().hasSuffix(".app") ? String(t.dropLast(4)) : t
    }
    public static func same(_ a: String, _ b: String) -> Bool { !key(b).isEmpty && key(a) == key(b) }

    /// An installed app with this name. The list of apps knows no signs, so what it finds is looked at again.
    public static func installed(_ name: String, apps: [String: URL] = Finder_.installed()) -> Finder_.Target? {
        guard case .app(let u)? = Finder_.resolve(plain(name), apps: apps) else { return nil }
        if signs(name) == signs(Finder_.Target.app(u).name) { return .app(u) }
        // The other one of the two may be beside it.
        let folder = u.deletingLastPathComponent()
        let beside = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).first { $0.hasSuffix(".app") && same($0, name) }
        return beside.map { .app(folder.appendingPathComponent($0)) }
    }

    /// Whether a window's title ends with the name as it was written, like "Report - Word" for "Word".
    static func ends(_ title: String, with name: String) -> Bool {
        let t = title.trimmingCharacters(in: .whitespaces).lowercased(), n = plain(name).lowercased()
        return !n.isEmpty && [" - ", " – ", " — "].contains { t.hasSuffix($0 + n) }
    }
    /// The one open app with such a window. Nothing is read in apps LordMouse stays out of, and two of them are none.
    public static func byWindow(_ name: String, among apps: [pid_t]) -> pid_t? {
        let found = apps.filter { Policy.refusal($0) == nil && ends(Screen.windowTitle($0), with: name) }
        return found.count == 1 ? found[0] : nil
    }
}
