import Foundation
import Security

/// API keys live in the login keychain, never in a file or in preferences.
public enum Keys {
    static let service = TestData.isCopy ? "app.lordmouse.mac.test.api-key" : "app.lordmouse.mac.api-key"

    public static func get(_ p: Cloud.Provider) -> String {
        if let env = ProcessInfo.processInfo.environment["LORDMOUSE_KEY_" + p.rawValue.uppercased()], !env.isEmpty { return env }   // tests and the command-line tool
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    /// Whether a key is saved, without reading it, so macOS never asks for the keychain password just to look.
    public static func has(_ p: Cloud.Provider) -> Bool {
        if let env = ProcessInfo.processInfo.environment["LORDMOUSE_KEY_" + p.rawValue.uppercased()], !env.isEmpty { return true }
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue,
                                kSecReturnAttributes as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult public static func set(_ key: String, for p: Cloud.Provider) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue]
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty { return [errSecSuccess, errSecItemNotFound].contains(vault.delete(base)) }
        // Over the old one, which stays when the keychain says no.
        let new: [String: Any] = [kSecValueData as String: Data(k.utf8), kSecAttrLabel as String: "LordMouse \(p.short) key"]
        let changed = vault.update(base, new)
        guard changed == errSecItemNotFound else { return changed == errSecSuccess }
        return vault.add(base.merging(new) { $1 }.merging([kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlocked]) { $1 }) == errSecSuccess
    }

    /// What writes to the keychain. Tests put their own in its place.
    struct Vault: Sendable {
        var update: @Sendable ([String: Any], [String: Any]) -> OSStatus = { SecItemUpdate($0 as CFDictionary, $1 as CFDictionary) }
        var add: @Sendable ([String: Any]) -> OSStatus = { SecItemAdd($0 as CFDictionary, nil) }
        var delete: @Sendable ([String: Any]) -> OSStatus = { SecItemDelete($0 as CFDictionary) }
    }
    @TaskLocal static var vault = Vault()
}

/// What the person chose in Settings. "Off by default" is what a setting means that was never set; what a new Mac begins with is in `NewMac`.
public struct Preferences: Sendable {
    static var d: UserDefaults { .standard }

    public static var provider: Cloud.Provider {
        get { Cloud.Provider(rawValue: d.string(forKey: "ai.provider") ?? "") ?? .onDevice }
        set { NewMac.aiIsUnchecked = false; d.set(newValue.rawValue, forKey: "ai.provider"); if newValue != .onDevice { d.set(newValue.rawValue, forKey: "ai.lastCloud") } }
    }
    /// The one requests go to. Until the person has seen in Setup what a new Mac's AI is sent, nothing goes to it: this Mac answers.
    public static var using: Cloud.Provider { NewMac.aiIsUnchecked ? .onDevice : provider }
    /// The cloud AI used most recently, for switching back from Private.
    public static var lastCloud: Cloud.Provider { Cloud.Provider(rawValue: d.string(forKey: "ai.lastCloud") ?? "") ?? .claude }
    public static func model(_ p: Cloud.Provider) -> String { d.string(forKey: "ai.model." + p.rawValue) ?? p.defaultModel }
    public static func setModel(_ m: String, _ p: Cloud.Provider) { d.set(m.trimmingCharacters(in: .whitespaces), forKey: "ai.model." + p.rawValue) }
    public static func address(_ p: Cloud.Provider) -> String { d.string(forKey: "ai.url." + p.rawValue) ?? p.defaultURL }
    public static func setAddress(_ u: String, _ p: Cloud.Provider) { d.set(u.trimmingCharacters(in: .whitespaces), forKey: "ai.url." + p.rawValue) }

    /// Whether requests to this AI leave this Mac, at the address it's set to now.
    public static func isRemote(_ p: Cloud.Provider) -> Bool { Cloud.isRemote(p, address: address(p)) }

    /// Off by default: send a picture of the front window to the AI.
    public static var sees: Bool { get { d.bool(forKey: "ai.sees") } set { d.set(newValue, forKey: "ai.sees") } }
    /// Off by default: read the words in a picture of the window on this Mac, where an app doesn't name what is in it. No picture is sent for it.
    /// Whoever lets the AI see the screen had this with it, so until it is set by itself it goes along with that.
    public static var readsWords: Bool { get { d.object(forKey: "sight.reads") as? Bool ?? sees } set { d.set(newValue, forKey: "sight.reads") } }
    /// Off by default: send the whole screen instead of the window. Only counts while the AI may see the screen at all.
    public static var seesWhole: Bool { get { d.bool(forKey: "ai.seesWhole") } set { d.set(newValue, forKey: "ai.seesWhole") } }
    /// On unless it was turned off: read answers out loud.
    public static var speaks: Bool {
        get {
            #if DEBUG
            if let pretendSpeaks { return pretendSpeaks }
            #endif
            return d.object(forKey: "ai.speaks") as? Bool ?? true
        }
        set { d.set(newValue, forKey: "ai.speaks") }
    }
    #if DEBUG
    /// For a check: whatever is set, also with the command.
    nonisolated(unsafe) public static var pretendSpeaks: Bool?
    #endif
    /// Off by default: let Claude Code and other MCP clients ask LordMouse to do things.
    public static var agents: Bool { get { d.bool(forKey: "mcp.on") } set { d.set(newValue, forKey: "mcp.on") } }

    /// The language to listen in, like "fr-FR". Empty: the Mac's own.
    public static var listenLanguage: String { get { d.string(forKey: "voice.language") ?? "" } set { d.set(newValue, forKey: "voice.language") } }
    /// Off by default: who writes down what is said with the shortcut held, on the person's own key: "openAI" or "groq" (see `OwnKey`). Empty: this Mac.
    public static var ownKey: String { get { d.string(forKey: "voice.ownKey") ?? "" } set { d.set(newValue, forKey: "voice.ownKey") } }
    /// The voice for spoken answers. Empty: the one in System Settings > Accessibility > Spoken Content.
    public static var voice: String { get { d.string(forKey: "voice.id") ?? "" } set { d.set(newValue, forKey: "voice.id") } }
    /// 0 to 1, slowest to fastest. Used with a voice picked here.
    public static var voiceSpeed: Float { get { d.object(forKey: "voice.speed") as? Float ?? 0.5 } set { d.set(newValue, forKey: "voice.speed") } }

    /// How hard a cloud AI thinks before each step.
    public static var effort: Cloud.Effort {
        get { Cloud.Effort(rawValue: d.string(forKey: "ai.effort") ?? "") ?? .low }
        set { d.set(newValue.rawValue, forKey: "ai.effort") }
    }
    /// Another AI to switch to when the chosen one fails. Apple Intelligence means none.
    public static var backup: Cloud.Provider {
        get { Cloud.Provider(rawValue: d.string(forKey: "ai.backup") ?? "") ?? .onDevice }
        set { d.set(newValue.rawValue, forKey: "ai.backup") }
    }
    /// A request soon after another in the same app carries on from it, so "now the next one" works.
    public static var followUps: Bool { get { d.object(forKey: "ai.followups") as? Bool ?? true } set { d.set(newValue, forKey: "ai.followups") } }

    /// The panel stays after a task, with a box to reply or ask for the next thing.
    /// Off by default: after the shortcut is let go, LordMouse goes on listening, as a conversation.
    public static var keepsListening: Bool { get { d.bool(forKey: "talk.keep") } set { d.set(newValue, forKey: "talk.keep") } }
    /// Names LordMouse should expect to hear, as the person typed them: one a line, or with commas.
    public static var expected: String { get { d.string(forKey: "talk.names") ?? "" } set { d.set(newValue, forKey: "talk.names") } }
    public static var expectedNames: [String] {
        expected.split { $0 == "," || $0 == "、" || $0 == "，" || $0.isNewline }.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }.prefix(60).map { String($0.prefix(60)) }
    }
    /// Off by default: stray clicks and nudges of the wheel don't pause a task. See `Steady`.
    public static var steady: Bool { get { d.bool(forKey: "touch.steady") } set { d.set(newValue, forKey: "touch.steady") } }
    /// Off by default, as macOS asks before an app may look in these folders: the AI is told of files its steps made. See `NewFiles`.
    public static var tellsOfFiles: Bool { get { d.bool(forKey: "files.told") } set { d.set(newValue, forKey: "files.told") } }
    /// Off by default: "open YouTube" goes to the tab that has it already. See `OpenTabs`.
    public static var reusesTabs: Bool { get { d.bool(forKey: "tabs.reuse") } set { d.set(newValue, forKey: "tabs.reuse") } }
    /// The person was asked whether they want that, or has chosen in Settings.
    static var offeredTabs: Bool { get { d.bool(forKey: "tabs.offered") || d.object(forKey: "tabs.reuse") != nil } set { d.set(newValue, forKey: "tabs.offered") } }
    /// Off by default: the AI may look up what was asked before in History.
    public static var pastTasks: Bool { get { d.bool(forKey: "history.ai") } set { d.set(newValue, forKey: "history.ai") } }
    /// On: in a conversation, what sounds like people talking to each other is left alone or asked about. See `Meant`.
    public static var tellsPeople: Bool { get { d.object(forKey: "talk.meant") as? Bool ?? true } set { d.set(newValue, forKey: "talk.meant") } }
    /// How far "scroll down" goes, and how fast "keep scrolling" is.
    public enum ScrollBy: String, CaseIterable, Sendable { case short, normal, long
        public var factor: Double { switch self { case .short: 0.5; case .normal: 1; case .long: 2 } }
    }
    public enum ScrollSpeed: String, CaseIterable, Sendable { case slower, normal, faster
        public var factor: Double { switch self { case .slower: 0.5; case .normal: 1; case .faster: 2 } }
    }
    public static var scrollBy: ScrollBy { get { ScrollBy(rawValue: d.string(forKey: "scroll.by") ?? "") ?? .normal } set { d.set(newValue.rawValue, forKey: "scroll.by") } }
    public static var scrollSpeed: ScrollSpeed { get { ScrollSpeed(rawValue: d.string(forKey: "scroll.speed") ?? "") ?? .normal } set { d.set(newValue.rawValue, forKey: "scroll.speed") } }
    public static var stayOpen: Bool { get { d.object(forKey: "panel.stay") as? Bool ?? true } set { d.set(newValue, forKey: "panel.stay") } }
    /// Off by default: LordMouse's own panel and marks are left out of screenshots and shared screens.
    public static var showInCapture: Bool { get { d.bool(forKey: "panel.capture") } set { d.set(newValue, forKey: "panel.capture") } }

    /// Guide Mode is on: LordMouse shows where, and presses nothing.
    public static var guide: Bool { d.bool(forKey: "practice") }

    /// Off by default: live voice, where one AI hears the person and answers at once.
    public static var live: Bool { get { d.bool(forKey: "live.on") } set { d.set(newValue, forKey: "live.on") } }
    /// The company the person agreed to have hear them. If LordMouse ever uses another, it asks again.
    public static var liveAgreed: String { get { d.string(forKey: "live.agreed") ?? "" } set { d.set(newValue, forKey: "live.agreed") } }
    public static var liveModel: String { get { d.string(forKey: "live.model") ?? "" } set { d.set(newValue, forKey: "live.model") } }
    public static var liveVoice: String { get { d.string(forKey: "live.voice") ?? "" } set { d.set(newValue, forKey: "live.voice") } }
    /// Off by default, and apart from `sees`: that is for the AI chosen for requests.
    public static var livePictures: Bool { get { d.bool(forKey: "live.pictures") } set { d.set(newValue, forKey: "live.pictures") } }

    /// The cloud AI to use, or nil for Apple Intelligence on this Mac.
    public static func cloud() -> Cloud? {
        let provider = using
        if let c = cloud(provider) { return c }
        // Without the program, a backup AI that is ready takes over, as it does when the program fails.
        return provider.runsProgram && backupCloud() != nil ? Cloud(.init(provider: provider, model: model(provider), effort: effort)) : nil
    }
    public static func cloud(_ p: Cloud.Provider) -> Cloud? {
        guard p != .onDevice else { return nil }
        let m = model(p)
        if notInstalled(p) != nil { return nil }
        guard !m.isEmpty, !p.needsKey || !Keys.get(p).isEmpty, !address(p).isEmpty else { return nil }
        return Cloud(.init(provider: p, model: m, baseURL: address(p), key: Keys.get(p), effort: effort))
    }
    public static func backupCloud() -> Cloud? { backup == provider ? nil : cloud(backup) }
    /// Why a program that runs an AI on a plan can't start: it isn't on this Mac.
    static func notInstalled(_ p: Cloud.Provider) -> Said? {
        switch p {
        case .claudeCode: ClaudeCode.program() == nil ? ClaudeCode.notFound : nil
        case .codex: Codex.program() == nil ? Codex.notFound : nil
        default: nil
        }
    }

    /// Why the chosen AI can't be used yet, if it can't.
    public static func problem() -> Said? {
        let p = using
        return switch missing(p) {
        case .program: backupCloud() == nil ? notInstalled(p) : nil
        case .key: Said("Add your \(p.short) key in LordMouse Settings.")
        case .model: Said("Pick a model for \(p.short) in LordMouse Settings.")
        case .address: Said("Add the server address in LordMouse Settings.")
        case nil: nil
        }
    }
}
