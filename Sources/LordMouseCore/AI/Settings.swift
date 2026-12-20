import Foundation
import Security

/// API keys live in the login keychain, never in a file or in preferences.
public enum Keys {
    static let service = "app.lordmouse.mac.api-key"

    public static func get(_ p: Cloud.Provider) -> String {
        if let env = ProcessInfo.processInfo.environment["LORDMOUSE_KEY_" + p.rawValue.uppercased()], !env.isEmpty { return env }   // tests and the command-line tool
        var out: CFTypeRef?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }

    @discardableResult public static func set(_ key: String, for p: Cloud.Provider) -> Bool {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue]
        SecItemDelete(base as CFDictionary)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if k.isEmpty { return true }
        var add = base
        add[kSecValueData as String] = Data(k.utf8)
        add[kSecAttrLabel as String] = "LordMouse \(p.short) key"
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }
}

/// What the person chose in Settings.
public struct Preferences: Sendable {
    static var d: UserDefaults { .standard }

    public static var provider: Cloud.Provider {
        get { Cloud.Provider(rawValue: d.string(forKey: "ai.provider") ?? "") ?? .onDevice }
        set { d.set(newValue.rawValue, forKey: "ai.provider"); if newValue != .onDevice { d.set(newValue.rawValue, forKey: "ai.lastCloud") } }
    }
    /// The cloud AI used most recently, for switching back from Private.
    public static var lastCloud: Cloud.Provider { Cloud.Provider(rawValue: d.string(forKey: "ai.lastCloud") ?? "") ?? .claude }
    public static func model(_ p: Cloud.Provider) -> String { d.string(forKey: "ai.model." + p.rawValue) ?? p.defaultModel }
    public static func setModel(_ m: String, _ p: Cloud.Provider) { d.set(m.trimmingCharacters(in: .whitespaces), forKey: "ai.model." + p.rawValue) }
    public static func address(_ p: Cloud.Provider) -> String { d.string(forKey: "ai.url." + p.rawValue) ?? p.defaultURL }
    public static func setAddress(_ u: String, _ p: Cloud.Provider) { d.set(u.trimmingCharacters(in: .whitespaces), forKey: "ai.url." + p.rawValue) }

    /// Off by default: send a picture of the front window to the AI.
    public static var sees: Bool { get { d.bool(forKey: "ai.sees") } set { d.set(newValue, forKey: "ai.sees") } }
    /// Say answers out loud.
    public static var speaks: Bool { get { d.object(forKey: "ai.speaks") as? Bool ?? false } set { d.set(newValue, forKey: "ai.speaks") } }
    /// Off by default: let Claude Code and other MCP clients ask LordMouse to do things.
    public static var agents: Bool { get { d.bool(forKey: "mcp.on") } set { d.set(newValue, forKey: "mcp.on") } }

    /// The language to listen in, like "fr-FR". Empty: the Mac's own.
    public static var listenLanguage: String { get { d.string(forKey: "voice.language") ?? "" } set { d.set(newValue, forKey: "voice.language") } }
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

    /// The cloud AI to use, or nil for Apple Intelligence on this Mac.
    public static func cloud() -> Cloud? { cloud(provider) }
    public static func cloud(_ p: Cloud.Provider) -> Cloud? {
        guard p != .onDevice else { return nil }
        let m = model(p)
        guard !m.isEmpty, !p.needsKey || !Keys.get(p).isEmpty, !address(p).isEmpty else { return nil }
        return Cloud(.init(provider: p, model: m, baseURL: address(p), key: Keys.get(p), effort: effort))
    }
    public static func backupCloud() -> Cloud? { backup == provider ? nil : cloud(backup) }

    /// Why the chosen AI can't be used yet, if it can't.
    public static func problem() -> String? {
        let p = provider
        if p == .onDevice { return nil }
        if p.needsKey && Keys.get(p).isEmpty { return "Add your \(p.short) key in LordMouse Settings." }
        if model(p).isEmpty { return "Pick a \(p.short) model in LordMouse Settings." }
        if address(p).isEmpty { return "Add the server address in LordMouse Settings." }
        return nil
    }
}
