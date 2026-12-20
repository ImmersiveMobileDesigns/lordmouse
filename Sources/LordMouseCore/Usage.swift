import Foundation

/// Anonymous usage counts, only if the person agreed. Once a day LordMouse sends how many requests
/// there were and how they went, with the app and macOS versions and which kind of AI is chosen.
/// Never what was said, typed or seen, never which apps were used, never the AI key or model.
/// The numbers are public at https://lordmouse.com/stats and the server's code is in stats/.
public enum Usage {
    public static var endpoint: URL {
        if let s = ProcessInfo.processInfo.environment["LORDMOUSE_STATS_URL"], let u = URL(string: s) { return u }   // tests
        return URL(string: "https://lordmouse.com/api/ping")!
    }
    static var d: UserDefaults { .standard }

    public enum Event: String, CaseIterable, Sendable {
        case request        // something was asked: typed, spoken, or by Claude Code
        case spoken         // ...by voice
        case claudeCode     // ...by Claude Code or another MCP app
        case cloud          // it went to the cloud AI the person chose
        case guide          // in Guide Mode
        case worked, unsure, failed, answered   // how each step went
        case asked, declined                    // LordMouse asked first, and the person said no
        case conversation   // a hands-free conversation started
        case phone          // a request came from the person's phone
    }

    /// nil until the person has been asked. Turning it off forgets the install ID and the counts.
    public static var sharing: Bool? {
        get { d.object(forKey: "usage.share") as? Bool }
        set {
            if let newValue { d.set(newValue, forKey: "usage.share") } else { d.removeObject(forKey: "usage.share") }
            if newValue != true { for k in ["usage.id", "usage.counts", "usage.sent", "usage.since"] { d.removeObject(forKey: k) } }
        }
    }

    #if DEBUG
    /// Tests hear what would be counted here, so they need not turn sharing on.
    nonisolated(unsafe) public static var heard: ((Event) -> Void)?
    #endif

    public static func count(_ e: Event, by n: Int = 1) {
        #if DEBUG
        heard?(e)
        #endif
        guard sharing == true, n > 0 else { return }
        var c = counts; c[e.rawValue, default: 0] += n
        d.set(c, forKey: "usage.counts")
    }
    static var counts: [String: Int] { d.dictionary(forKey: "usage.counts") as? [String: Int] ?? [:] }

    /// A random ID made on this Mac, so the same Mac isn't counted twice in a day. It isn't tied to
    /// anything else, and a new one is made if sharing is turned off and on again.
    static var installID: String {
        if let id = d.string(forKey: "usage.id") { return id }
        let id = UUID().uuidString.lowercased()
        d.set(id, forKey: "usage.id"); d.set(Date(), forKey: "usage.since")
        return id
    }

    /// Exactly what would be sent now. Settings shows this, so people can check it.
    public static func report(version: String, os: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) -> [String: Any] {
        let since = d.object(forKey: "usage.since") as? Date ?? Date()
        return [
            "id": installID,
            "v": version,
            "os": "\(os.majorVersion).\(os.minorVersion)",
            "ai": Preferences.provider.rawValue,
            "lang": String((Locale.preferredLanguages.first ?? "en").prefix(2)).lowercased(),
            "age": max(0, Int(Date().timeIntervalSince(since) / 86_400)),
            "sees": Preferences.sees, "speaks": Preferences.speaks, "mcp": Preferences.agents, "guide": d.bool(forKey: "practice"),
            "counts": counts,
        ]
    }

    /// Readable version of `report` for Settings.
    public static func preview(version: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: report(version: version), options: [.prettyPrinted, .sortedKeys]) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Sends at most once every 20 hours, and only if the person agreed. Counts are cleared only
    /// after the server took them, so nothing is lost when the Mac is offline.
    public static func sendIfDue(version: String, now: Date = Date()) async {
        if TestData.isCopy { return }
        guard sharing == true else { return }
        if let last = d.object(forKey: "usage.sent") as? Date, now.timeIntervalSince(last) < 20 * 3600 { return }
        let body = report(version: version)
        guard let data = try? JSONSerialization.data(withJSONObject: body, options: [.sortedKeys]) else { return }
        var r = URLRequest(url: endpoint, timeoutInterval: 15)
        r.httpMethod = "POST"; r.httpBody = data
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("LordMouse/\(version)", forHTTPHeaderField: "User-Agent")
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, resp) = try? await session.data(for: r), let h = resp as? HTTPURLResponse, (200..<300).contains(h.statusCode) else { return }
        // Subtract what was sent: anything counted while sending stays for next time.
        let sent = body["counts"] as? [String: Int] ?? [:]
        var left = counts
        for (k, n) in sent { left[k] = max(0, (left[k] ?? 0) - n); if left[k] == 0 { left[k] = nil } }
        guard sharing == true else { return }
        d.set(left, forKey: "usage.counts"); d.set(now, forKey: "usage.sent")
    }
}
