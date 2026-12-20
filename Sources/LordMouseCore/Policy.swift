import AppKit
import Carbon.HIToolbox

/// The person's rules for what LordMouse may do without asking, how fast it goes,
/// and which apps and websites it stays out of. Plain rules on purpose: a model never decides these.
public enum Policy {
    public enum Ask: String, CaseIterable, Sendable {
        case risky, everything, never
        public var title: String {
            switch self {
            case .risky: "Only when it matters"
            case .everything: "Before every step"
            case .never: "Never, except paying, quitting and closing"
            }
        }
    }
    public enum Pace: String, CaseIterable, Sendable {
        case deliberate, balanced, fast
        public var title: String { switch self { case .deliberate: "Deliberate"; case .balanced: "Balanced"; case .fast: "Fast" } }
        var gap: Int { switch self { case .deliberate: 700; case .balanced: 120; case .fast: 0 } }
    }
    /// What happens when the person uses the mouse or keyboard while a task runs.
    public enum Touch: String, CaseIterable, Sendable {
        case resume, stay, ignore
        public var title: String {
            switch self {
            case .resume: "Pause, and carry on when I stop"
            case .stay: "Pause until I say carry on"
            case .ignore: "Keep going"
            }
        }
    }

    /// These always ask, whatever the setting: money, and closing or quitting things.
    static let alwaysAsk: Set<String> = ["pay", "buy", "purchase", "order", "checkout", "check out", "transfer", "donate", "withdraw", "subscribe",
                                         "quit", "shut down", "restart", "erase", "empty", "uninstall", "format", "close all"]
    // Every key list is kept in KeyCombo's one spelling, and every check spells the keys the same way first,
    // so "opt+shift+cmd+delete" can't slip past "cmd+opt+shift+delete".
    public static let alwaysAskKeys: Set<String> = KeyCombo.set(["cmd+q", "cmd+w", "cmd+opt+w", "cmd+shift+w", "cmd+opt+q", "cmd+delete", "cmd+shift+delete", "cmd+opt+shift+delete"])
    /// Never sent at all: locking the screen, logging out, Force Quit.
    public static let forbiddenKeys: Set<String> = KeyCombo.set(["ctrl+cmd+q", "cmd+shift+q", "cmd+opt+shift+q", "cmd+opt+esc", "cmd+opt+shift+esc", "ctrl+cmd+power", "ctrl+opt+cmd+power"])
    /// Ask first in "Only when it matters": these send, delete or close. Return is handled on its own, because in a search box it only searches.
    public static let riskyKeys: Set<String> = alwaysAskKeys.union(KeyCombo.set(["cmd+return", "ctrl+return", "cmd+shift+d"]))   // ⇧⌘D is Send in Mail
    static let forbiddenNames = ["lock screen", "log out", "force quit", "logout"]

    /// Does this step need a yes first? `risk` is why it's risky, or nil if it isn't.
    public static func mustAsk(_ risk: String?) -> Bool {
        let level = Preferences.ask
        guard let risk else { return level == .everything }
        if level == .never { return alwaysAsk.contains(risk) }
        return true
    }
    /// Does pressing these keys need a yes first? The same answer whether a plain command, the AI, a phone or an agent asked.
    /// `inSearchField`: Return in a search or address box only searches, so it doesn't count as sending.
    public static func mustAsk(keys: String, inSearchField: Bool = false) -> Bool {
        guard let k = KeyCombo.canonical(keys) else { return true }      // LordMouse won't press it anyway; never guess it's safe
        if alwaysAskKeys.contains(k) { return true }
        switch Preferences.ask {
        case .everything: return true
        case .never: return false
        case .risky: return riskyKeys.contains(k) || (k == "return" && !inSearchField)
        }
    }
    /// True for keys LordMouse never sends, however they are written.
    public static func isForbidden(keys: String) -> Bool { KeyCombo.canonical(keys).map(forbiddenKeys.contains) ?? false }

    /// A website the person didn't name needs a yes first: opening a made-up address is the easy way
    /// to carry what is on screen off to someone else's server.
    public static func webNeedsOK(_ url: URL, goal: String) -> Bool {
        guard var host = url.host()?.lowercased(), !host.isEmpty else { return true }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        let said = goal.lowercased().replacingOccurrences(of: " dot ", with: ".")
        // The whole name, not part of one: "le.com" isn't named by "apple.com".
        let named = "(?:^|[\\s/@.\"'“‘(])" + NSRegularExpression.escapedPattern(for: host) + "(?:$|[\\s/?#:,;!.\"'”’)])"
        guard said.range(of: named, options: .regularExpression) != nil else { return true }
        // Anything after the site's name has to have been said too.
        let path = url.path(percentEncoded: false)
        if path.count > 1, !said.contains(path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))) { return true }
        if let q = url.query(percentEncoded: false), !q.isEmpty, !said.contains(q.lowercased()) { return true }
        return false
    }
    /// Why a control may never be pressed, if it may not.
    public static func forbidden(_ c: Control) -> String? {
        let n = Language.norm(c.leaf)
        return forbiddenNames.contains(where: { n == $0 || n.hasPrefix($0 + " ") }) ? "LordMouse never locks the screen, logs out or force-quits apps. Do that yourself if you mean it." : nil
    }

    /// A short pause between steps at the chosen pace, and while the person has paused LordMouse.
    public static func beat() async {
        let gap = Preferences.pace.gap
        if gap > 0 { try? await Task.sleep(for: .milliseconds(gap)) }
        await Hold.shared.wait()
    }

    // MARK: apps and websites

    /// Password managers: LordMouse stays out of them unless the person removes them from the list.
    public static let passwordApps = ["com.apple.keychainaccess", "com.apple.Passwords", "com.1password.1password", "com.agilebits.onepassword7",
        "com.bitwarden.desktop", "com.lastpass.LastPass", "org.keepassxc.keepassxc", "in.sinew.Enpass-Desktop", "me.proton.pass.electron", "com.dashlane.dashlanephonefinal"]

    /// Why LordMouse won't work in this app or on this website, or nil if it may.
    public static func refusal(_ pid: pid_t) -> String? {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        let id = app.bundleIdentifier ?? "", name = app.localizedName ?? "this app"
        if Preferences.onlyListed { if !Preferences.allowedApps.contains(id) { return "LordMouse only works in the apps you listed, and \(name) isn't one. Change this in Settings > Apps & Sites." } }
        else if Preferences.blockedApps.contains(id) { return "LordMouse stays out of \(name). Change this in Settings > Apps & Sites." }
        if !Preferences.blockedSites.isEmpty, let host = Screen.site(pid), let d = blockedSite(host) { return "LordMouse stays out of \(d). Change this in Settings > Apps & Sites." }
        return nil
    }
    /// Why LordMouse won't open this app or website, if it won't.
    public static func refusal(_ t: Finder_.Target) -> String? {
        switch t {
        case .app(let url):
            let id = Bundle(url: url)?.bundleIdentifier ?? "", name = url.deletingPathExtension().lastPathComponent
            if Preferences.onlyListed { return Preferences.allowedApps.contains(id) ? nil : "LordMouse only works in the apps you listed, and \(name) isn't one. Change this in Settings > Apps & Sites." }
            return Preferences.blockedApps.contains(id) ? "LordMouse stays out of \(name). Change this in Settings > Apps & Sites." : nil
        case .web(let url): return refusal(url: url)
        case .folder: return nil
        }
    }
    public static func blockedSite(_ host: String) -> String? {
        let h = host.lowercased()
        return Preferences.blockedSites.first { d in let d = d.lowercased(); return h == d || h.hasSuffix("." + d) }
    }
    public static func refusal(url: URL) -> String? {
        guard let host = url.host(), let d = blockedSite(host) else { return nil }
        return "LordMouse stays out of \(d). Change this in Settings > Apps & Sites."
    }

    // MARK: privacy of pictures

    /// True while macOS is protecting what is typed, as in a password field: no pictures then.
    public static var secureInput: Bool { IsSecureEventInputEnabled() }
}

/// One spelling for every key combination: known modifiers in a fixed order (ctrl, opt, shift, cmd), then the key.
/// "Option+Shift+Command+Backspace", "cmd+opt+shift+delete" and "shift + opt + cmd + delete" all become "opt+shift+cmd+delete".
public enum KeyCombo {
    static let modifiers = ["ctrl", "opt", "shift", "cmd"]
    static let aliases: [String: String] = ["command": "cmd", "⌘": "cmd", "option": "opt", "alt": "opt", "⌥": "opt", "control": "ctrl", "⌃": "ctrl",
                                            "⇧": "shift", "backspace": "delete", "enter": "return", "escape": "esc", "spacebar": "space"]

    /// The one spelling of these keys, or nil when a modifier is unknown (like fn) or repeated, or there is no key.
    public static func canonical(_ raw: String) -> String? {
        let parts = raw.lowercased().replacingOccurrences(of: " ", with: "")
            .split(separator: "+", omittingEmptySubsequences: false).map { aliases[String($0)] ?? String($0) }
        guard let key = parts.last, !key.isEmpty, !modifiers.contains(key) else { return nil }
        let mods = parts.dropLast()
        guard mods.allSatisfy(modifiers.contains), Set(mods).count == mods.count else { return nil }
        return (modifiers.filter(mods.contains) + [key]).joined(separator: "+")
    }
    static func set(_ list: [String]) -> Set<String> { Set(list.compactMap(canonical)) }
}

/// Paused while the person uses the mouse or keyboard. Every step waits here first.
public final class Hold: @unchecked Sendable {
    public static let shared = Hold()
    private let lock = NSLock()
    private var on = false
    public var paused: Bool {
        get { lock.lock(); defer { lock.unlock() }; return on }
        set { lock.lock(); on = newValue; lock.unlock() }
    }
    public func wait() async { while paused, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) } }
}

extension Preferences {
    public static var ask: Policy.Ask {
        get { Policy.Ask(rawValue: d.string(forKey: "ask") ?? "") ?? .risky }
        set { d.set(newValue.rawValue, forKey: "ask") }
    }
    public static var pace: Policy.Pace {
        get { Policy.Pace(rawValue: d.string(forKey: "pace") ?? "") ?? .balanced }
        set { d.set(newValue.rawValue, forKey: "pace") }
    }
    public static var touch: Policy.Touch {
        get { Policy.Touch(rawValue: d.string(forKey: "touch") ?? "") ?? .resume }
        set { d.set(newValue.rawValue, forKey: "touch") }
    }
    public static var maxSteps: Int {
        get { let n = d.integer(forKey: "maxSteps"); return n > 0 ? n : 30 }
        set { d.set(newValue, forKey: "maxSteps") }
    }
    /// Apps LordMouse stays out of, by bundle ID. Starts with the password managers.
    public static var blockedApps: [String] {
        get { d.stringArray(forKey: "apps.blocked") ?? Policy.passwordApps }
        set { d.set(newValue, forKey: "apps.blocked") }
    }
    /// When on, LordMouse works only in `allowedApps`.
    public static var onlyListed: Bool { get { d.bool(forKey: "apps.only") } set { d.set(newValue, forKey: "apps.only") } }
    public static var allowedApps: [String] { get { d.stringArray(forKey: "apps.allowed") ?? [] } set { d.set(newValue, forKey: "apps.allowed") } }
    /// Websites LordMouse stays out of, like "bank.com". Subdomains count too.
    public static var blockedSites: [String] { get { d.stringArray(forKey: "sites.blocked") ?? [] } set { d.set(newValue, forKey: "sites.blocked") } }
}
