import AppKit

/// Which windows screen memory may keep. Private windows are never saved, and a browser whose private windows can't be told from
/// the others isn't saved at all.
public enum PrivateWindows {
    /// What this window shows isn't written down anywhere: it's private, or a browser's that can't be told from a private one.
    /// `e`: something in the window. Without it, or if it doesn't say, the window in use counts.
    public static func hides(_ e: AXUIElement?, pid: pid_t) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let title = e.flatMap { Screen.element($0, "AXWindow") }.flatMap { Screen.attribute($0, "AXTitle") as? String } ?? Screen.windowTitle(pid)
        return !maySave(title, app: app)
    }

    /// The window in use says it is private. A browser that can't be told apart doesn't count here: its requests stay in History like any other.
    public static func surely(_ pid: pid_t) -> Bool {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return false }
        return surely(Screen.windowTitle(pid), app: id)
    }
    static func surely(_ title: String, app: String) -> Bool {
        let t = plain(title)
        if isPrivate(t) || ["org.torproject.torbrowser", "net.mullvad.mullvadbrowser"].contains(app) { return true }
        // Its name with something else than a dash after it is another kind of window. Without its name nothing says what kind it is.
        return named[app].map { t.contains($0) && !maySave(title, app: app, browser: true) } ?? false
    }

    static func maySave(_ title: String, app: NSRunningApplication) -> Bool {
        maySave(title, app: app.bundleIdentifier ?? "", browser: opensWebsites(app))
    }

    static func maySave(_ title: String, app: String, browser: Bool) -> Bool {
        let t = plain(title)
        if isPrivate(t) { return false }
        // Chrome and the browsers made from it put their own name last. After it comes nothing or a dash and the profile's name.
        // For a private or guest window it's a word in brackets, whatever the language.
        if let name = named[app] {
            guard let r = t.range(of: name, options: .backwards) else { return false }
            let after = t[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " “”„\"«»"))
            return after.isEmpty || "-–—:".contains(after.first!)
        }
        if worded.contains(app) { return !t.isEmpty }
        return !browser
    }

    /// The window says it's private, in any language Safari or Firefox has. Asked of every app: one that isn't known to be a browser may still say so.
    static func isPrivate(_ title: String) -> Bool { let t = plain(title); return words.contains { t.contains($0) } }

    /// A browser whose windows say what kind they are.
    static func isKnown(_ app: String) -> Bool { named[app] != nil || worded.contains(app) }

    /// An app that says it can open websites is a browser, or as good as one.
    static func opensWebsites(_ app: NSRunningApplication) -> Bool {
        let types = app.bundleURL.flatMap { Bundle(url: $0) }?.object(forInfoDictionaryKey: "CFBundleURLTypes") as? [[String: Any]] ?? []
        return types.contains { ($0["CFBundleURLSchemes"] as? [String] ?? []).contains { $0.lowercased() == "https" } }
    }

    /// Lower case, ordinary spaces, and without characters that can't be seen: Edge has one inside its own name, and right-to-left titles start with one.
    private static func plain(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.filter { $0.properties.generalCategory != .format }.map { $0.properties.isWhitespace ? " " : $0 }))
            .lowercased().trimmingCharacters(in: .whitespaces)
    }

    private static let named: [String: String] = {
        var n: [String: String] = [:]
        for s in ["", ".beta", ".dev", ".canary"] { n["com.google.Chrome" + s] = "google chrome" }
        for s in ["", ".beta", ".nightly"] { n["com.brave.Browser" + s] = "brave" }
        for s in ["", ".Beta", ".Dev", ".Canary"] { n["com.microsoft.edgemac" + s] = "microsoft edge" }
        n["org.chromium.Chromium"] = "chromium"
        return n
    }()
    /// These say it in words, after the page's own title.
    private static let worded: Set = ["com.apple.Safari", "com.apple.SafariTechnologyPreview", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"]

    /// What Safari 27.3 and Firefox call it in the title, in every language they have, from Safari's own files and Mozilla's published translations.
    /// Then what Chrome and Edge call it in English.
    private static let words = [
        "anonymné prezeranie", "anonymní procházení", "anonymní prohlížení", "brabhsadh prìobhaideach", "duyệt riêng tư", "duyệt web riêng tư",
        "gizli gezinti", "huliðsvafur", "ichinan okem pa k'amaya'l", "kundaha ñemi", "merdeiñ prevez", "modus privat", "məxfi səyahət", "nabigatze pribatua",
        "navegació privada", "navegación privada", "navegaçion privâ", "navegação privada", "navegação privativa", "navigare privată", "navigation private",
        "navigation privée", "navigatzione privada", "navigazion privade", "navigazione anonima", "navigazione privata", "pelayaran peribadi",
        "penelusuran pribadi", "penjelajahan pribadi", "pori preifat", "privat browser", "privat browsing", "privat nettlesing", "privat surfning",
        "privata retumo", "private browsing", "privater modus", "privates surfen", "privatno pregledavanje", "privatno pretraživanje", "priveenavigaasje",
        "privát böngészés", "privémodus", "privénavigatie", "privātā pārlūkošana", "priwatny modus", "przeglądanie prywatne", "shfletim privat",
        "súkromné prehliadanie", "tryb prywatny", "tunigin tusligt", "yksityinen selaus", "zasebno brskanje", "özel dolaşma", "ιδιωτική περιήγηση",
        "жекелік шолу", "поверително сърфиране", "приватний перегляд", "приватно прегледање", "приватный просмотр", "прыватнае агляданне",
        "тамошобинии махфӣ", "частный доступ", "գաղտնի դիտարկում", "גלישה פרטית", "التصفح الخاص", "تصفح خاص", "مرور ناشناس", "نجی براؤزنگ", "گشتن سیخومی",
        "गोपनीय ब्राउज़िंग", "ব্যক্তিগত ব্রাউজিং", "ਪ੍ਰਾਈਵੇਟ ਬਰਾਊਜ਼ਿੰਗ", "అంతరంగిక విహరణ", "സ്വകാര്യ തിരച്ചിൽ", "පෞද්ගලික පිරික්සුම", "ท่องเว็บแบบส่วนตัว",
        "ການທ່ອງເວັບແບບສ່ວນຕົວ", "პირადი თვალიერება", "プライベートブラウジング", "プライベートブラウズ", "无痕浏览", "私密瀏覽", "隐私浏览", "隱私瀏覽模式", "개인정보 보호 브라우징", "사생활 보호 모드",
        "incognito", "inprivate", "private window", "— private", "- private",
    ]
}
