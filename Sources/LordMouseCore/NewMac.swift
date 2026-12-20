import Foundation

/// What a Mac that never had LordMouse starts with: much is on, and it asks before it
/// sends something and before a website nobody named. They are written once, before
/// anything reads a setting. Everywhere else a setting that says nothing still means the careful thing, so an update turns nothing on.
/// Live voice, screen memory and working behind other windows stay a choice of their own.
public enum NewMac {
    static let choices: [String: Any] = [
        "ai.provider": Cloud.Provider.claudeCode.rawValue, "ai.lastCloud": Cloud.Provider.claudeCode.rawValue,
        "ai.sees": true, "ai.seesWhole": true, "sight.reads": true,
        "talk.keep": true, "wake.on": true, "mcp.on": true, "phone.on": true,
        "panel.capture": true, "ask": Policy.Ask.sending.rawValue, "pace": Policy.Pace.fast.rawValue,
        "touch.steady": true, "update.auto": true,
        "files.told": true, "tabs.reuse": true, "history.ai": true,
        given: true, unchecked: true, login: true]
    private static let given = "start.given", unchecked = "start.ai", login = "start.login"

    /// Only when there is surely nothing of LordMouse here. `kept`: its settings, nil when none could be read. What macOS notes in there by itself
    /// doesn't count. `file` and `folder`: whether there is a file with settings, and a folder with its History.
    static func isNew(kept: [String: Any]?, file: Bool, folder: Bool) -> Bool {
        if folder || (kept == nil && file) { return false }
        return (kept ?? [:]).keys.allSatisfy { k in ["NS", "Apple", "com.apple."].contains { k.hasPrefix($0) } }
    }
    static func begin(_ d: UserDefaults) { for (k, v) in choices { d.set(v, forKey: k) } }

    /// Before LordMouse looks at any setting. A program without an identifier of its own, as in development, is never new.
    public static func beginIfNew() {
        guard let id = Bundle.main.bundleIdentifier else { return }
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        let folder = TestData.folder ?? library.appendingPathComponent("Application Support/LordMouse")
        func there(_ u: URL) -> Bool { (try? u.checkResourceIsReachable()) == true || FileManager.default.fileExists(atPath: u.path) }
        if isNew(kept: UserDefaults.standard.persistentDomain(forName: id), file: there(library.appendingPathComponent("Preferences/\(id).plist")), folder: there(folder)) { begin(.standard) }
    }

    /// Whether this Mac started that way, so Setup says what is on.
    public static var started: Bool { UserDefaults.standard.bool(forKey: given) }
    /// The AI was chosen by nobody yet: Setup still has to check it, and passing that step picks what works without it.
    public static var aiIsUnchecked: Bool { get { UserDefaults.standard.bool(forKey: unchecked) } set { UserDefaults.standard.set(newValue ? true : nil, forKey: unchecked) } }
    /// It is to open at login, once it is in the Applications folder.
    public static var wantsLogin: Bool { get { UserDefaults.standard.bool(forKey: login) } set { UserDefaults.standard.set(newValue ? true : nil, forKey: login) } }
}
