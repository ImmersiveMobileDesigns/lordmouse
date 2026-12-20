import AppKit
import Carbon.HIToolbox

/// The person's rules for what LordMouse may do without asking, how fast it goes,
/// and which apps and websites it stays out of. Plain rules on purpose: a model never decides these.
public enum Policy {
    public enum Ask: String, CaseIterable, Sendable {
        case risky, everything, sending, never
        public var title: String {
            switch self {
            case .risky: "Only when it matters"
            case .everything: "Before every step"
            case .sending: "Before paying or sending"
            case .never: "Never, except paying"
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

    /// True inside a run that a lordmouse:// link started without the person saying yes on screen. Any web page can
    /// hold such a link, so "Never" doesn't reach that run. Tasks started inside it inherit this.
    @TaskLocal public static var unconfirmedLink = false
    /// The level in force here: the person's setting, never below "Only when it matters" for an unconfirmed link, or for what a phone
    /// asked, because nobody sees what that does.
    public static var level: Ask { let ask = Preferences.ask; return (unconfirmedLink || Run.current.phone != nil) && (ask == .never || ask == .sending) ? .risky : ask }

    /// Whether the task under way goes ahead with nearly everything: it asks before paying, and at "Before paying or sending" also before it sends
    /// something or opens a website nobody named. What the person chose, for what they ask here at the Mac. From a link, a phone or a voice AI
    /// neither is taken at its word.
    public static var goesAhead: Bool { level == .never || level == .sending }
    /// Whether it asks before a website that the person didn't name.
    static var asksForSites: Bool { level != .never }

    /// Money. These ask whatever the setting, and at "Never, except paying" no other reason does.
    static let paying: Set<String> = ["pay", "buy", "purchase", "order", "checkout", "check out", "transfer", "donate", "withdraw", "subscribe", "free trial", "upgrade", "place bid"]
    /// These stand on many pages that have nothing to do with them, like "Subscribe" to a newsletter.
    static let mildlyPaying: Set<String> = ["subscribe", "upgrade", "free trial", "donate"]
    /// What reaches other people and can't be called back. At "Before paying or sending" these ask too.
    static let reaching: Set<String> = ["send", "reply all", "submit", "post", "publish", "repost", "share", "invite", "call", "go live"]
    /// Closing, quitting and wiping: these ask at "Only when it matters" and "Before every step".
    static let ending: Set<String> = ["quit", "shut down", "restart", "erase", "empty", "uninstall", "format", "close all", "close window", "end task"]
    /// The reason to tell when a name gives several, as in "Quit and buy": money must never be told as something else, or nobody would be asked.
    static func weightiest<S: Sequence>(_ reasons: S) -> String? where S.Element == String {
        let all = Array(reasons)
        // "Confirm payment and subscribe" pays, whatever else it does.
        return all.first { paying.contains($0) && !mildlyPaying.contains($0) } ?? all.first(where: paying.contains) ?? all.first(where: reaching.contains) ?? all.first(where: ending.contains) ?? all.first
    }
    // Every key list is kept in KeyCombo's one spelling, and every check spells the keys the same way first,
    // so "opt+shift+cmd+delete" can't slip past "cmd+opt+shift+delete".
    /// Closing windows and deleting for good: these ask at "Only when it matters" and "Before every step".
    public static let closingKeys: Set<String> = KeyCombo.set(["cmd+q", "cmd+w", "cmd+opt+w", "cmd+shift+w", "cmd+opt+q", "cmd+delete", "cmd+shift+delete", "cmd+opt+shift+delete", "cmd+opt+delete"])   // ⌥⌘Delete: Finder's Delete Immediately
    /// Never sent at all, whoever asks: locking the screen, logging out, Force Quit. "Lock my Mac" is `Power`'s, which has rules of its own.
    public static let forbiddenKeys: Set<String> = KeyCombo.set(["ctrl+cmd+q", "cmd+shift+q", "cmd+opt+shift+q", "cmd+opt+esc", "cmd+opt+shift+esc", "ctrl+cmd+power", "ctrl+opt+cmd+power"])
    /// Ask first in "Only when it matters": these send, delete or close. Return, Delete and Space are handled on their own,
    /// because in a search box Return only searches, and in a text box Delete only removes a character and Space types one.
    public static let riskyKeys: Set<String> = closingKeys.union(KeyCombo.set(["cmd+shift+d",      // ⇧⌘D is Send in Mail
                                                                                  "cmd+d"]))         // ⌘D is Don't Save in a save sheet
        .union(KeyCombo.held("return") { $0.contains("cmd") || $0.contains("ctrl") })                // ⌘Return sends, and with more keys held (⇧⌘Return) it sends another way
    /// Keys that press Return in most apps: Shift and Option Return send in many chat apps. Control-M and Control-J are
    /// Return in Terminal, and Control-O runs the line there too.
    public static let returnKeys: Set<String> = KeyCombo.held("return") { !$0.contains("cmd") && !$0.contains("ctrl") }.union(KeyCombo.set(["ctrl+m", "ctrl+j", "ctrl+o"]))
    /// Keys that delete what is selected: in Mail, Finder and most lists they move it to the Trash.
    public static let deleteKeys: Set<String> = KeyCombo.set(["delete", "forwarddelete"])
    /// Keys that press the selected button, whatever it is: Send, Delete, Pay. In a text box they only type a space, and on a page
    /// itself or in a list they press nothing: see `Agent.Focus`.
    public static let spaceKeys: Set<String> = KeyCombo.set(["space", "shift+space", "ctrl+space"])
    /// Keys that send, whatever has the keyboard: ⇧⌘D in Mail, and Return with Command or Control.
    static let sendingKeys: Set<String> = KeyCombo.set(["cmd+shift+d"]).union(KeyCombo.held("return") { $0.contains("cmd") || $0.contains("ctrl") })
    static let forbiddenNames = ["lock screen", "force quit"]

    /// Does this step need a yes first? `risk` is why it's risky, or nil if it isn't.
    public static func mustAsk(_ risk: String?) -> Bool {
        let level = level
        guard let risk else { return level == .everything }
        switch level {
        case .never: return paying.contains(risk)
        case .sending: return paying.contains(risk) || reaching.contains(risk)
        case .risky, .everything: return true
        }
    }
    /// The same for a word read in a picture. The app doesn't say what is there, so LordMouse can't check it and the person does, as for any
    /// click by position. Where LordMouse goes ahead it still asks when the reading isn't sure: it may say "Pay" or "Send" after all.
    static func mustAsk(_ risk: String?, _ c: Control) -> Bool { mustAsk(risk) || c.seen.map { !goesAhead || !$0.sure } ?? false }
    /// Does pressing these keys need a yes first? The same answer whether a plain command, the AI, a phone or an agent asked.
    /// `inSearchField`: Return in a search or address box only searches, so it doesn't count as sending.
    /// `inTextField`: Delete in a text box only removes a character, so it doesn't count as deleting, and Space only types. For Space
    /// also true wherever it presses nothing. `Agent.mustAsk` finds both out.
    public static func mustAsk(keys: String, inSearchField: Bool = false, inTextField: Bool = false) -> Bool {
        guard let k = KeyCombo.canonical(keys) else { return true }      // LordMouse won't press it anyway; never guess it's safe
        switch level {
        case .everything: return true
        case .never: return false
        // Nobody can tell what Return does in another app, so it counts as sending, and Space as pressing the button that sends.
        case .sending: return sendingKeys.contains(k) || (returnKeys.contains(k) && !inSearchField) || (spaceKeys.contains(k) && !inTextField)
        case .risky: return riskyKeys.contains(k) || (returnKeys.contains(k) && !inSearchField) || ((deleteKeys.contains(k) || spaceKeys.contains(k)) && !inTextField)
        }
    }
    /// True for keys LordMouse never sends, however they are written.
    public static func isForbidden(keys: String) -> Bool { KeyCombo.canonical(keys).map(forbiddenKeys.contains) ?? false }

    /// A website the person didn't name needs a yes first: opening a made-up address is the easy way
    /// to carry what is on screen off to someone else's server.
    public static func webNeedsOK(_ url: URL, goal: String) -> Bool {
        guard let host = url.host().map(site), !host.isEmpty else { return true }
        let said = goal.lowercased().replacingOccurrences(of: " dot ", with: ".")
        // The whole name, not part of one: "le.com" isn't named by "apple.com", and "apple.com" isn't by "apple.com.au", so a
        // dot after it only counts where the name ends: "Open apple.com." Japanese, Korean and Chinese put no space around it: "apple.comを開いて".
        let cjk = "[\\p{Hiragana}\\p{Katakana}\\p{Hangul}\\p{Han}]"
        let named = "(?:^|[\\s/@.\"'“‘(「『„«]|\(cjk))" + NSRegularExpression.escapedPattern(for: host) + "(?:$|[\\s/?#:,;!\"'”’)」』“»、。，]|\\.++(?![\\p{L}\\p{N}-])|\(cjk))"
        guard said.range(of: named, options: .regularExpression) != nil else { return true }
        // Anything after the site's name has to have been said too.
        let path = url.path(percentEncoded: false)
        if path.count > 1, !said.contains(path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))) { return true }
        if let q = url.query(percentEncoded: false), !q.isEmpty, !said.contains(q.lowercased()) { return true }
        return false
    }
    /// Why a control may never be pressed, if it may not.
    public static func forbidden(_ c: Control) -> Said? {
        if let ways = c.readings { return ways.lazy.compactMap { forbidden($0) }.first }
        let n = Language.norm(c.leaf)
        if forbiddenNames.contains(where: { n == $0 || n.hasPrefix($0 + " ") }) || RiskWords.isNever(c.leaf) { return never }
        // Logging out of a website or an app loses nothing, so that only asks. Out of the Mac is `Power`'s.
        return MacsOwn.has(c) && (RiskWords.signsOut(c.leaf) || MacsOwn.leaves(c)) ? never : nil
    }
    static var never: Said { Said("LordMouse never presses Lock Screen, Force Quit or the Mac’s own Log Out itself. To lock or log out, say “lock my Mac” or “log out of my Mac”.") }

    /// Saying no to a box that asks for consent (cookies, notifications, tracking) gives nothing away and changes
    /// nothing, so it needs no question first. Rejecting or declining anything else does: an invitation, a request, an
    /// expense, also one with "privacy" or "newsletter" in it. It is a consent box only if, right around the button, there is
    /// the yes it is the no to, and words saying what the consent is for. How many of those it takes depends on the button:
    /// "Reject all" is only ever a consent box's, "Decline" is an invitation's too.
    /// `choices`: the other things to press near it. `words`: the text near it.
    public static func declinesConsent(_ label: String, choices: [String], words: String) -> Bool {
        Words.declinesConsent(label, choices: choices, words: words)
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

    /// LordMouse is closing: no step begins any more, so that none is left of which nobody knows.
    nonisolated(unsafe) public static var closing = false

    /// Why LordMouse won't work in this app or on this website, or nil if it may.
    public static func refusal(_ pid: pid_t) -> Said? {
        // Its settings say what an AI, a phone, an agent, a link or a schedule may do, so nobody but the person's own hand presses anything there.
        if closing { return Said("Stopped.") }
        if pid == me { return itself }
        guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
        let id = app.bundleIdentifier ?? "", name = app.localizedName ?? Said("this app").text
        if isItself(id) { return itself }
        if Preferences.onlyListed { if !Preferences.allowedApps.contains(id) { return notListed(name) } }
        else if Preferences.blockedApps.contains(id) { return staysOut(name) }
        if !Preferences.blockedSites.isEmpty, let host = Screen.site(pid), let d = blockedSite(host) { return staysOut(d) }
        return nil
    }
    /// LordMouse's own process. Tests, which stand for the app they work in, put another here.
    @TaskLocal static var me = getpid()
    private static func isItself(_ id: String) -> Bool { id == "app.lordmouse" || id.hasPrefix("app.lordmouse.") }
    private static var itself: Said { Run.current.atTheMac ? Said("LordMouse doesn’t work in its own Settings, so I stopped there. They are yours to change.") : onlyThePerson }
    public static var onlyThePerson: Said { Said("Only the person at this Mac can open LordMouse’s own Settings.") }
    private static func staysOut(_ name: String) -> Said { Said("LordMouse stays out of \(name). Change this in Settings > Apps & Sites.") }
    private static func notListed(_ name: String) -> Said { Said("LordMouse only works in the apps you listed, and \(name) isn't one. Change this in Settings > Apps & Sites.") }
    /// Why LordMouse won't open this app or website, if it won't.
    public static func refusal(_ t: Finder_.Target) -> Said? {
        switch t {
        case .app(let url):
            let id = Bundle(url: url)?.bundleIdentifier ?? "", name = url.deletingPathExtension().lastPathComponent
            if isItself(id), !Run.current.atTheMac { return onlyThePerson }
            if Preferences.onlyListed { return Preferences.allowedApps.contains(id) ? nil : notListed(name) }
            return Preferences.blockedApps.contains(id) ? staysOut(name) : nil
        case .web(let url): return refusal(url: url)
        // Its pages are System Settings', which can be off limits like any app.
        case .pane: return refusal(.app(URL(fileURLWithPath: "/System/Applications/System Settings.app")))
        // What LordMouse may do is the person's to see and change, and nobody else's.
        case .own: return Run.current.atTheMac ? nil : onlyThePerson
        case .folder: return nil
        }
    }
    public static func blockedSite(_ host: String) -> String? {
        let h = site(host)
        return Preferences.blockedSites.first { d in let d = site(d); return !d.isEmpty && (h == d || h.hasSuffix("." + d)) }
    }
    /// A site as it is compared. With "www.bank.com" or "https://bank.com/login" on the list all of bank.com is meant, and a dot at the end
    /// of a name, as in "bank.com.", changes nothing about where it leads.
    static func site(_ name: String) -> String {
        var n = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let r = n.range(of: "://") { n.removeSubrange(..<r.upperBound) }
        n = String(n.prefix { !"/?#:".contains($0) })
        while n.hasSuffix(".") { n.removeLast() }
        return n.hasPrefix("www.") ? String(n.dropFirst(4)) : n
    }
    public static func refusal(url: URL) -> Said? {
        guard let host = url.host(), let d = blockedSite(host) else { return nil }
        return staysOut(d)
    }

    /// The words in an app's window, or nil while that app or the site in it is off limits. For what looks again and again,
    /// like "tell me when…": the person may go to a blocked site in the same window in between.
    public static func words(_ pid: pid_t, limit: Int) -> String? { words(refused: { refusal(pid) != nil }, read: { Screen.text(pid, limit: limit) }) }
    static func words(refused: () -> Bool, read: () -> String) -> String? {
        if refused() { return nil }
        let t = read()
        return refused() ? nil : t      // the page can change while it is being read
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
                                            "⇧": "shift", "backspace": "delete", "⌫": "delete", "fwddelete": "forwarddelete", "del": "forwarddelete", "enter": "return", "escape": "esc", "spacebar": "space"]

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
    /// This key with every choice of modifiers that fits, none included: "return", "shift+return", "shift+cmd+return"…
    static func held(_ key: String, _ fits: ([String]) -> Bool) -> Set<String> {
        let all = modifiers.reduce([[String]()]) { sets, m in sets + sets.map { $0 + [m] } }
        return set(all.filter(fits).map { ($0 + [key]).joined(separator: "+") })
    }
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
    #if DEBUG
    /// The level for one test. The setting is one for all, and other tests change it at the same time.
    @TaskLocal static var askHere: Policy.Ask?
    #endif
    public static var ask: Policy.Ask {
        get {
            #if DEBUG
            if let a = askHere { return a }
            #endif
            return Policy.Ask(rawValue: d.string(forKey: "ask") ?? "") ?? .risky
        }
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
