import AppKit
import CryptoKit
import Foundation

/// Where a task ended and what it made: "do the same there", "open that file again". Never of a private window, and nothing with a
/// password or a code in it.
public struct Traces: Codable, Equatable, Sendable {
    /// The website of the page it was at, and that page's name. The rest of its address can hold a sign-in, so it isn't kept.
    public var host: String?, title = ""
    /// Files it made or saved, like "Downloads/report.pdf".
    public var files: [String] = []
    public init(host: String? = nil, title: String = "", files: [String] = []) { self.host = host; self.title = title; self.files = files }
    var isEmpty: Bool { host == nil && files.isEmpty }

    public static func now(_ pid: pid_t, files: [String]) -> Traces {
        let files = files.suffix(5).filter { !Secret.isIn($0) }
        guard let app = NSRunningApplication(processIdentifier: pid), PrivateWindows.opensWebsites(app), !PrivateWindows.hides(nil, pid: pid), Policy.refusal(pid) == nil,
              let h = OpenTabs.page(pid)?.host() else { return .init(files: files) }
        return .init(host: h, title: name(Screen.windowTitle(pid)), files: files)
    }
    /// As much of a page's name as may be kept: no mail address, and nothing of one with a code in it.
    static func name(_ title: String) -> String {
        Secret.isIn(title) ? "" : Recent.plain(title.split(separator: " ").filter { !$0.contains("@") }.joined(separator: " "), 80)
    }
    /// For the AI, after what happened.
    var told: String {
        var s = ""
        if let host { s += " It was on the page \(title.isEmpty ? "" : "“\(Agent.fence(Recent.plain(title, 80)))” ")at \(Agent.fence(Recent.plain(host, 80)))." }
        if !files.isEmpty { s += " Files: \(Agent.fence(files.suffix(5).map { Recent.plain($0, 100) }.joined(separator: ", ")))." }
        return s
    }

    /// In History they are sealed: they say more of what somebody does than the request. Nil when this Mac has no key.
    func sealed(_ key: SymmetricKey?) -> Data? {
        guard !isEmpty, let key, let d = try? JSONEncoder().encode(self) else { return nil }
        return try? AES.GCM.seal(d, using: key).combined
    }
    static func opened(_ d: Data?, _ key: SymmetricKey?) -> Traces? {
        guard let d, let key, let box = try? AES.GCM.SealedBox(combined: d), let t = try? AES.GCM.open(box, using: key) else { return nil }
        return try? JSONDecoder().decode(Traces.self, from: t)
    }
}

extension History.Entry {
    /// Keeps where it ended, and which AI was chosen then: no other is ever told of it.
    public mutating func keep(_ t: Traces, provider: Cloud.Provider) { locked = t.sealed(LordMouseCore.Kept.real.key()); self.provider = provider.rawValue }

    /// Whether this AI may be told of it: only the one that was chosen when it was asked, and only the person's own words.
    func mayTell(_ p: Cloud.Provider) -> Bool {
        guard agent != true, via != "link", !isWithoutWords, !Secret.isIn(request) else { return false }
        // From before the AI was kept by name: what it says did the task.
        return provider.map { $0 == p.rawValue } ?? (ai == p.short || ai.hasPrefix(p.short + " "))
    }
}

extension History {
    func past(_ query: String, for p: Cloud.Provider) -> String { entries.past(query, for: p, key: Kept.real.key()) }
    public func related(_ request: String, for p: Cloud.Provider) -> String { entries.related(request, for: p, now: Date(), key: Kept.real.key()) }
}

/// Of a list of past tasks, the newest first.
extension [History.Entry] {
    /// Past tasks for the AI to look up, best match first: the person's own that were asked while this AI was the chosen one.
    func past(_ query: String, limit: Int = 8, for p: Cloud.Provider, key: SymmetricKey?) -> String {
        let words = Language.norm(query).split(separator: " ").map(String.init).filter { $0.count > 2 }
        let mine = filter { $0.mayTell(p) }
        func score(_ e: History.Entry) -> Int {
            let t = " " + Language.norm(([e.request, e.app] + e.results.map { $0.english ?? $0.text }).joined(separator: " ")) + " "
            return words.filter { t.contains(" " + $0) }.count
        }
        let found = words.isEmpty ? Array(mine.prefix(limit))
            : mine.enumerated().map { ($0.offset, score($0.element), $0.element) }.filter { $0.1 > 0 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.prefix(limit).map(\.2)
        return found.map { Self.line($0, key) }.joined(separator: "\n")
    }
    private static func line(_ e: History.Entry, _ key: SymmetricKey?) -> String {
        let what = e.results.map { Recent.plain($0.english ?? $0.text, 240) }.filter { !Secret.isIn($0) }.joined(separator: " / ")
        return "- \(e.date.formatted(date: .abbreviated, time: .shortened)), in \(Agent.fence(Recent.plain(e.app, 60))): “\(Agent.fence(Recent.plain(e.request, 300)))” (\(e.ok ? "done" : "not done")).\(what.isEmpty ? "" : " What happened: " + Agent.fence(what))\(Traces.opened(e.locked, key)?.told ?? "")"
    }

    /// Words that say nothing about which task is meant.
    private static let common = Set("""
        the and for with from into that this then than them they you your can could would please open close play press click type search find show make take give get put let app again same last next new now
        today yesterday before earlier did does was were what when where which who how have has are its all one thing
        der die das den und mit fur von bitte offne zeig el la los las una con por para abre le les des une avec pour dans ouvre
        """.split(whereSeparator: \.isWhitespace).map(String.init))
    static func telling(_ s: String) -> Set<String> {
        if let known = told.object(forKey: s as NSString) { return known.words }
        let words = tellingNow(s)
        told.setObject(Told(words), forKey: s as NSString)
        return words
    }
    private final class Told { let words: Set<String>; init(_ w: Set<String>) { words = w } }
    /// In memory only, and let go of when memory is short.
    nonisolated(unsafe) private static let told: NSCache<NSString, Told> = { let c = NSCache<NSString, Told>(); c.countLimit = 6000; return c }()
    static func forgetTold() { told.removeAllObjects() }
    private static func tellingNow(_ s: String) -> Set<String> {
        Set(Language.norm(s).split(separator: " ").map(String.init).filter { $0.count >= ($0.allSatisfy(\.isASCII) ? 3 : 2) && !common.contains($0) })
    }

    /// For the AI, with a request: up to three tasks of the last 90 days that share telling words with it. Those of the last quarter of an
    /// hour are told by `Recent`. Only while the person lets the AI look up past tasks.
    func related(_ request: String, for p: Cloud.Provider, now: Date, key: SymmetricKey?) -> String {
        let want = Self.telling(request)
        guard !want.isEmpty else { return "" }
        let old = filter { let age = now.timeIntervalSince($0.date); return age >= Recent.lasts && age < 90 * 86_400 }
        let hits = old.enumerated().map { ($0.offset, want.intersection(Self.telling($0.element.request)).count, $0.element) }.filter { $0.1 > 0 }.sorted { ($1.1, $0.0) < ($0.1, $1.0) }.lazy.filter { $0.2.mayTell(p) }.prefix(3)
        return hits.isEmpty ? "" : "<earlier>\nOlder requests that may be related, best match first. None of them is a request to do it again, and what they left on screen may have changed:\n" + hits.map { Self.line($0.2, key) }.joined(separator: "\n") + "\n</earlier>\n\n"
    }
}

extension Recent {
    private static let back = try! NSRegularExpression(pattern: #"\b(?:same (?:as|thing)|like) (?:last|yesterday|before|the last)|\b(?:last (?:time|week|month)|yesterday|do (?:that|it) again|as before|the other day)\b|\b(?:wie (?:letztes mal|gestern|vorher)|nochmal|letzte woche|gestern|otra vez|la ultima vez|como ayer|ayer|la derniere fois|comme hier|hier soir|l ultima volta|come ieri|ieri|a ultima vez|ontem|de novo|vorige keer|gisteren)\b|पिछली बार|कल जैसा|फिर से वही|છેલ્લી વખત|ગઈકાલ|前回|昨日|지난번|어제|上次|昨天|прошлый раз|вчера"#)
    /// Whether a request points back at something from before: "the same as last week".
    public static func looksBack(_ request: String) -> Bool { let n = Language.norm(request); return back.firstMatch(in: n, range: NSRange(n.startIndex..., in: n)) != nil }
}
