import AppKit

/// The pages of System Settings, and LordMouse's own, by the names people say: "Bluetooth settings", "night light settings".
/// And whether a website is to get a tab of its own: "youtube in a new tab".
extension Finder_ {
    struct Pane { let name: String, id: String, said: [String]; var vague = false }

    /// `vague`: an app or a website has settings of that name too, so the AI looks which are meant, unless they say it is the Mac's.
    /// A page has kept its id since macOS 13. One that isn't there opens the front page: see `openPane`.
    static let panes: [Pane] = [
        .init(name: "Wi-Fi settings", id: "com.apple.wifi-settings-extension", said: ["wifi", "wi fi", "wireless"]),
        .init(name: "Bluetooth settings", id: "com.apple.BluetoothSettings", said: ["bluetooth"]),
        .init(name: "Network settings", id: "com.apple.Network-Settings.extension", said: ["network", "ethernet", "internet", "firewall"]),
        .init(name: "VPN settings", id: "com.apple.NetworkExtensionSettingsUI.NESettingsUIExtension", said: ["vpn"]),
        .init(name: "Notification settings", id: "com.apple.Notifications-Settings.extension", said: ["notification", "notifications"]),
        .init(name: "Sound settings", id: "com.apple.Sound-Settings.extension", said: ["sound", "volume", "audio", "speaker", "speakers"]),
        .init(name: "Focus settings", id: "com.apple.Focus-Settings.extension", said: ["focus", "do not disturb"]),
        .init(name: "Screen Time settings", id: "com.apple.Screen-Time-Settings.extension", said: ["screen time"]),
        .init(name: "General settings", id: "com.apple.systempreferences.GeneralSettings", said: ["general"], vague: true),
        .init(name: "Appearance settings", id: "com.apple.Appearance-Settings.extension", said: ["appearance", "dark mode", "theme", "accent color"], vague: true),
        .init(name: "Accessibility settings", id: "com.apple.Accessibility-Settings.extension", said: ["accessibility"]),
        .init(name: "Control Center settings", id: "com.apple.ControlCenter-Settings.extension", said: ["control center", "control centre", "menu bar"]),
        .init(name: "Siri settings", id: "com.apple.Siri-Settings.extension", said: ["siri", "apple intelligence"]),
        .init(name: "Spotlight settings", id: "com.apple.Spotlight-Settings.extension", said: ["spotlight"]),
        .init(name: "Privacy & Security settings", id: "com.apple.settings.PrivacySecurity.extension", said: ["privacy", "security", "privacy and security", "security and privacy", "permission", "permissions"]),
        .init(name: "Desktop & Dock settings", id: "com.apple.Desktop-Settings.extension", said: ["dock", "desktop", "desktop and dock", "mission control", "hot corners", "stage manager", "widgets"]),
        .init(name: "Display settings", id: "com.apple.Displays-Settings.extension", said: ["display", "displays", "screen", "monitor", "resolution", "brightness", "night light", "nightlight", "night shift"]),
        .init(name: "Wallpaper settings", id: "com.apple.Wallpaper-Settings.extension", said: ["wallpaper", "desktop background", "background", "screen saver", "screensaver"]),
        .init(name: "Battery settings", id: "com.apple.Battery-Settings.extension", said: ["battery", "power", "energy", "energy saver", "low power mode", "sleep"]),
        .init(name: "Lock Screen settings", id: "com.apple.Lock-Screen-Settings.extension", said: ["lock screen"]),
        .init(name: "Touch ID & Password settings", id: "com.apple.Touch-ID-Settings.extension", said: ["touch id", "fingerprint", "touch id and password", "login password"]),
        .init(name: "Users & Groups settings", id: "com.apple.Users-Groups-Settings.extension", said: ["users", "users and groups", "user accounts"]),
        .init(name: "Internet Accounts settings", id: "com.apple.Internet-Accounts-Settings.extension", said: ["internet accounts"]),
        .init(name: "Game Center settings", id: "com.apple.Game-Center-Settings.extension", said: ["game center"]),
        .init(name: "Wallet & Apple Pay settings", id: "com.apple.WalletSettingsExtension", said: ["apple pay", "wallet", "wallet and apple pay"]),
        .init(name: "Keyboard settings", id: "com.apple.Keyboard-Settings.extension", said: ["keyboard", "dictation", "keyboard shortcuts", "input sources"]),
        .init(name: "Mouse settings", id: "com.apple.Mouse-Settings.extension", said: ["mouse"]),
        .init(name: "Trackpad settings", id: "com.apple.Trackpad-Settings.extension", said: ["trackpad", "touchpad"]),
        .init(name: "Printers & Scanners settings", id: "com.apple.Print-Scan-Settings.extension", said: ["printer", "printers", "scanner", "printers and scanners"]),
        .init(name: "About this Mac", id: "com.apple.SystemProfiler.AboutExtension", said: ["about"], vague: true),
        .init(name: "AirDrop & Handoff settings", id: "com.apple.AirDrop-Handoff-Settings.extension", said: ["airdrop", "handoff", "airplay", "airdrop and handoff"]),
        .init(name: "Date & Time settings", id: "com.apple.Date-Time-Settings.extension", said: ["date and time", "date", "time", "clock", "time zone"]),
        .init(name: "Language & Region settings", id: "com.apple.Localization-Settings.extension", said: ["language and region", "region"]),
        .init(name: "Language & Region settings", id: "com.apple.Localization-Settings.extension", said: ["language", "languages"], vague: true),
        .init(name: "Login Items settings", id: "com.apple.LoginItems-Settings.extension", said: ["login items", "startup items", "startup apps", "startup"]),
        .init(name: "Sharing settings", id: "com.apple.Sharing-Settings.extension", said: ["file sharing", "screen sharing"]),
        .init(name: "Sharing settings", id: "com.apple.Sharing-Settings.extension", said: ["sharing"], vague: true),
        .init(name: "Software Update", id: "com.apple.Software-Update-Settings.extension", said: ["software update", "software updates", "macos update"]),
        .init(name: "Startup Disk settings", id: "com.apple.Startup-Disk-Settings.extension", said: ["startup disk"]),
        .init(name: "Storage settings", id: "com.apple.settings.Storage", said: ["storage", "disk space"]),
        .init(name: "Time Machine settings", id: "com.apple.Time-Machine-Settings.extension", said: ["time machine", "backup"]),
        .init(name: "Apple Account settings", id: "com.apple.systempreferences.AppleIDSettings", said: ["apple account", "apple id", "icloud"]),
        .init(name: "Family settings", id: "com.apple.Family-Settings.extension", said: ["family sharing"]),
    ]
    /// Said without "settings" they can only be the page: there is no app of that name.
    private static let bare: Set<String> = ["bluetooth", "software update", "software updates", "login items", "night shift"]

    /// A page of System Settings, or LordMouse's own Settings. Nil for anything else.
    static func page(_ spoken: String) -> Target? {
        var n = Language.norm(spoken.replacingOccurrences(of: "&", with: " and "))
        while let p = ["the ", "my ", "open "].first(where: n.hasPrefix) { n.removeFirst(p.count) }
        if let own = ownSettings(spoken) { return .own(own) }
        let macs = ["system settings ", "system ", "macos ", "mac s ", "macs ", "mac "].first { n.hasPrefix($0) }
        if let macs, n != "system settings", n != "system preferences" { n.removeFirst(macs.count) }
        let end = [" settings", " setting", " preferences", " options"].first { n.hasSuffix($0) }
        guard end != nil || bare.contains(n) else { return nil }
        let name = String(n.dropLast(end?.count ?? 0)).trimmingCharacters(in: .whitespaces)
        guard let p = panes.first(where: { $0.said.contains(name) && (!$0.vague || macs != nil) }), let u = URL(string: "x-apple.systempreferences:" + p.id) else { return nil }
        return .pane(p.name, u)
    }

    // MARK: opening them

    /// The pages this macOS has, by their ids. Read once, when the first is opened.
    private static let there: Set<String> = {
        let folder = URL(fileURLWithPath: "/System/Library/ExtensionKit/Extensions")
        return Set(((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).compactMap { Bundle(url: $0)?.bundleIdentifier })
    }()
    /// General is a page System Settings makes itself, so it isn't in that folder.
    static func has(_ pane: String) -> Bool { there.isEmpty || there.contains(pane) || pane == "com.apple.systempreferences.GeneralSettings" }

    @MainActor static func openPane(_ name: String, _ url: URL, inFront: Bool = true) async -> (Outcome, pid_t?) {
        let settings = "com.apple.systempreferences", id = String(url.absoluteString.drop { $0 != ":" }.dropFirst())
        // Another macOS may have it elsewhere. Its front page has them all.
        let here = has(id)
        let how = NSWorkspace.OpenConfiguration(); how.activates = inFront
        var ok = false
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: settings) {
            ok = here ? (try? await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: how)) != nil : (try? await NSWorkspace.shared.openApplication(at: app, configuration: how)) != nil
        }
        guard ok else { return (.failed("macOS couldn't open \(name)."), nil) }
        for _ in 0..<50 where inFront { if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == settings { break }; try? await Task.sleep(for: .milliseconds(100)) }
        try? await Task.sleep(for: .milliseconds(400))       // the page comes a moment after its window
        let app = NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == settings }
        return (here ? .worked("Opened \(name)") : .worked("Opened System Settings"), app?.processIdentifier)
    }

    // MARK: a tab of its own

    private static let anew = [
        #"(?i)^(.+?)\s+(?:in|into|on)\s+(?:(?:a\s+)?(?:brand[- ]new|new|separate|fresh)|another)\s+(?:browser\s+)?tab$"#
            + #"|^(.+?)\s+in\s+(?:einem\s+neuen|neuem)(?:\s+tab)?$|^(.+?)\s+en\s+(?:una\s+)?(?:nueva\s+pestaña|pestaña\s+nueva)$"#
            + #"|^(.+?)\s+dans\s+un\s+nouvel\s+onglet$|^(.+?)\s+in\s+un(?:a\s+nuova\s+scheda|\s+nuovo\s+tab)$"#
            + #"|^(.+?)\s+in\s+een\s+nieuw\s+tabblad$|^(.+?)\s+(?:em\s+uma|numa)\s+nova\s+(?:aba|guia)$"#,
        #"^(?:नए\s+टैब\s+में\s+|新しいタブで\s*|새\s*탭(?:에서|에|으로)\s*|在?新标签页(?:中|里)?\s*)(.+)$"#,
    ].map { try! NSRegularExpression(pattern: $0) }
    /// "youtube in a new tab" is youtube, with a tab of its own: the name without those words. Nil if they aren't there, and for a new
    /// window, which takes more than opening an address.
    static func asksAnew(_ spoken: String) -> String? {
        let s = spoken.trimmingCharacters(in: .whitespaces)
        for r in anew {
            guard let m = r.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { continue }
            for i in 1..<m.numberOfRanges { if let g = Range(m.range(at: i), in: s) { return s[g].trimmingCharacters(in: .whitespaces) } }
        }
        return nil
    }
    /// Whether a request that opens `what` asks for a tab of its own. "Switch to Gmail in another tab" means the one that is there.
    static func wantsNew(_ request: String, _ what: String) -> Bool {
        asksAnew(what) != nil && request.range(of: #"(?i)\b(?:switch|go)\s+(?:back\s+)?to\b.*\sanother\s+(?:browser\s+)?tab\b"#, options: .regularExpression) == nil
    }
}
