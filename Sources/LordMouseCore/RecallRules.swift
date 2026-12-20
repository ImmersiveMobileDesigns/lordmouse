import AppKit

/// Which windows screen memory may keep. Where that can't be told, nothing is kept.
struct RecallRules {
    /// macOS protects what is typed, or there is a password field in the window.
    var password = false
    var id = "", app = "", title = ""
    /// The person blocked this app or site.
    var blocked = false
    var isBlocked: (String) -> Bool = { Policy.blockedSite($0) != nil }
    /// The app keeps its window out of screenshots.
    var shielded = false
    var browser = false
    /// Its window can be told from a private one, and isn't one.
    var open = true
    /// The site, as the window or the address bar gives it.
    var site: String?
    /// The addresses of the pages in it, the outer one first. "" for one that doesn't say.
    var places: [String] = []

    /// Why it isn't kept, or nil if it may be. The words are only for the tests.
    var why: String? {
        if Self.keepsPasswords(id, app) { return "password app" }
        if blocked { return "blocked" }
        if password { return "password field" }
        if shielded { return "shielded" }
        if !open { return "private window" }
        return page
    }

    private var page: String? {
        var known = !browser || places.allSatisfy(Self.isFurniture) && site != nil
        for (i, p) in places.filter({ !Self.isFurniture($0) }).enumerated() {
            let u = URL(string: p), scheme = u?.scheme?.lowercased() ?? ""
            if ["http", "https"].contains(scheme) {
                guard let host = u?.host(), !host.isEmpty else { return "unknown site" }
                if isBlocked(host) { return "blocked" }
                known = true
            } else if browser, !["", "about", "data", "blob", "file"].contains(scheme) {
                return "browser's own page"      // its saved passwords, its history, what a password manager shows in it
            } else if browser, i == 0, scheme.isEmpty, site != nil { known = true }
        }
        return known ? nil : "unknown site"
    }

    /// Parts of Chrome's own window that are always there beside the page: the list under the address bar, the tab search.
    static func isFurniture(_ place: String) -> Bool {
        place.hasPrefix("chrome://omnibox") || (place.hasPrefix("chrome://") && URL(string: place)?.host()?.hasSuffix(".top-chrome") == true)
    }

    /// Password managers and sign-in prompts, whatever the person did to the list in Settings.
    static func keepsPasswords(_ id: String, _ app: String) -> Bool {
        if Policy.passwordApps.contains(id) || id == "com.apple.SecurityAgent" { return true }
        let id = id.lowercased(), app = app.lowercased()
        return ["1password", "bitwarden", "keepass", "lastpass", "dashlane", "enpass", "nordpass", "roboform", "protonpass", "proton pass", "password", "keeweb", "pwsafe", "buttercup",
                "safeincloud", "msecure", "passwarden", "strongbox", "authenticator", "keychain"].contains { id.contains($0) || app.contains($0) }
    }

    /// What can be told before anything in the window is read.
    init(_ pid: pid_t, _ a: NSRunningApplication) {
        id = a.bundleIdentifier ?? ""; app = a.localizedName ?? ""
        password = Policy.secureInput; blocked = Policy.refusal(pid) != nil; shielded = Screen.isShielded(pid)
        title = Screen.windowTitle(pid); browser = PrivateWindows.opensWebsites(a) || PrivateWindows.isKnown(id); site = Screen.site(pid)
        open = PrivateWindows.maySave(title, app: a)
    }
    init() {}
}

extension Screen {
    /// The app asks macOS to leave its front window out of screenshots.
    static func isShielded(_ pid: pid_t) -> Bool {
        let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        let front = all.first { $0[kCGWindowOwnerPID as String] as? pid_t == pid && $0[kCGWindowLayer as String] as? Int == 0 }
        return (front?[kCGWindowSharingState as String] as? Int) == 0
    }

    /// The words in the front window, the addresses of the pages in it, and whether it has a password field: all from one look.
    static func seen(_ pid: pid_t, limit: Int, nodeLimit: Int = 4000, seconds: Double = 4) -> (text: String, places: [String], password: Bool) {
        guard let win = window(pid) else { return ("", [], false) }
        let r = Reader(win, seconds: seconds)
        var out: [String] = [], known = Set<String>(), total = 0, stack = [win], visited = 0, places: [String] = []
        while r.goesOn(visited, nodeLimit, waiting: !stack.isEmpty), let e = stack.popLast() {
            visited += 1
            let n = r.node(e)
            if n.subrole == "AXSecureTextField" { return ("", places, true) }
            var t = ""
            switch n.role {
            case "AXWebArea": places.append((attribute(e, "AXURL") as? NSURL)?.absoluteString ?? "")
            case "AXStaticText": t = n.value.isEmpty ? n.string(2) : n.value
            case "AXHeading": t = n.string(2)
            case "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField": t = n.value
            default: break
            }
            t = t.trimmingCharacters(in: .whitespacesAndNewlines)
            if !t.isEmpty, total < limit, known.insert(t).inserted { let piece = String(t.prefix(limit - total)); out.append(piece); total += piece.count + 1 }
            stack.append(contentsOf: r.inside(e, n).reversed())
        }
        return (out.joined(separator: "\n"), places, false)
    }
}
