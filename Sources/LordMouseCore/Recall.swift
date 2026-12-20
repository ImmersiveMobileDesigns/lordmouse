import AppKit
import SQLite3

/// Screen memory: the words in the window you're using, saved every few seconds so you can find them again.
/// Off unless the person turns it on. Words only, never pictures. Kept only on this Mac, in a file only they can read,
/// for as many days as they chose. Nothing from password apps, private browser windows, blocked apps or sites,
/// or while macOS is protecting what's typed.
public final class Recall: @unchecked Sendable {
    public static let shared = Recall()

    public struct Hit: Identifiable, Sendable {
        public let id: Int64
        public let date: Date
        public let app: String
        public let title: String
        public let site: String?
        public let snippet: String
    }

    public static var on: Bool {
        get { UserDefaults.standard.bool(forKey: "recall.on") }
        set { UserDefaults.standard.set(newValue, forKey: "recall.on") }
    }
    public static var keepDays: Int {
        get { UserDefaults.standard.object(forKey: "recall.days") as? Int ?? 7 }
        set { UserDefaults.standard.set(newValue, forKey: "recall.days"); shared.prune() }
    }
    public static var pausedUntil: Date? {
        get { UserDefaults.standard.object(forKey: "recall.paused") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "recall.paused") }
    }

    private var db: OpaquePointer?
    private let lock = NSLock()
    private var last: [String: Int] = [:]       // window → hash of what was saved last

    static var file: URL {
        #if DEBUG
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] { return URL(fileURLWithPath: d).appendingPathComponent("recall.sqlite") }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse/recall.sqlite")
    }

    init(file: URL? = nil) { path = file }
    private let path: URL?

    private func open() -> OpaquePointer? {
        if let db { return db }
        let u = path ?? Self.file
        try? FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var d: OpaquePointer?
        guard sqlite3_open_v2(u.path, &d, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { return nil }
        chmod(u.path, 0o600)
        sqlite3_exec(d, """
            PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON;
            CREATE VIRTUAL TABLE IF NOT EXISTS seen USING fts5(text, title, app UNINDEXED, site UNINDEXED, at UNINDEXED, tokenize='unicode61 remove_diacritics 2');
            """, nil, nil, nil)
        db = d
        return d
    }

    /// Saves what's in the window now, unless it's the same as last time or it's off limits.
    @discardableResult public func capture(_ pid: pid_t) -> Bool {
        guard Self.on, (Self.pausedUntil ?? .distantPast) < Date() else { return false }
        guard let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName else { return false }
        if Policy.secureInput || Policy.refusal(pid) != nil { return false }
        if let id = app.bundleIdentifier, Policy.passwordApps.contains(id) { return false }
        let title = Screen.window(pid).flatMap { Screen.attribute($0, "AXTitle") as? String } ?? ""
        if Self.isPrivate(title) { return false }
        let site = Screen.site(pid)
        if let site, Policy.blockedSite(site) != nil { return false }
        let text = Screen.text(pid, limit: 20000)
        guard text.count > 20 else { return false }
        let key = "\(pid)|\(title)", hash = text.hashValue
        lock.lock(); defer { lock.unlock() }
        if last[key] == hash { return false }
        last[key] = hash
        guard let d = open() else { return false }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(d, "INSERT INTO seen(text, title, app, site, at) VALUES (?, ?, ?, ?, ?)", -1, &st, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(st) }
        bind(st, 1, text); bind(st, 2, title); bind(st, 3, name); bind(st, 4, site); sqlite3_bind_double(st, 5, Date().timeIntervalSince1970)
        return sqlite3_step(st) == SQLITE_DONE
    }

    /// Private and incognito windows are never saved.
    static func isPrivate(_ title: String) -> Bool {
        let t = title.lowercased()
        return ["private browsing", "incognito", "inprivate", "private window", "— private", "- private"].contains { t.contains($0) }
    }

    /// Newest first. Words are matched in any order; "quotes" keep a phrase together.
    public func search(_ query: String, limit: Int = 30) -> [Hit] {
        let q = Self.match(query)
        guard !q.isEmpty else { return [] }
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return [] }
        var st: OpaquePointer?
        let sql = "SELECT rowid, at, app, title, site, snippet(seen, 0, '«', '»', '…', 24) FROM seen WHERE seen MATCH ? ORDER BY at DESC LIMIT ?"
        guard sqlite3_prepare_v2(d, sql, -1, &st, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(st) }
        bind(st, 1, q); sqlite3_bind_int(st, 2, Int32(limit))
        var hits: [Hit] = []
        while sqlite3_step(st) == SQLITE_ROW {
            hits.append(Hit(id: sqlite3_column_int64(st, 0), date: Date(timeIntervalSince1970: sqlite3_column_double(st, 1)),
                            app: column(st, 2) ?? "", title: column(st, 3) ?? "", site: column(st, 4), snippet: column(st, 5) ?? ""))
        }
        return hits
    }

    /// The person's words as a safe FTS query: each word a prefix term, quoted phrases kept whole.
    static func match(_ query: String) -> String {
        var terms: [String] = []
        let parts = query.components(separatedBy: "\"")
        for (i, p) in parts.enumerated() {
            if i % 2 == 1 {
                let w = p.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
                if !w.isEmpty { terms.append("\"\(w)\"") }
            } else {
                for w in p.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) where w.count > 1 || w.first?.isNumber == true {
                    terms.append("\"\(w)\"*")
                }
            }
        }
        return terms.joined(separator: " ")
    }

    public func full(_ id: Int64) -> String? {
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return nil }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(d, "SELECT text FROM seen WHERE rowid = ?", -1, &st, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(st) }
        sqlite3_bind_int64(st, 1, id)
        return sqlite3_step(st) == SQLITE_ROW ? column(st, 0) : nil
    }

    public func prune() {
        let days = Self.keepDays
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return }
        let cutoff = Date().addingTimeInterval(-Double(max(days, 0)) * 86400).timeIntervalSince1970
        sqlite3_exec(d, "DELETE FROM seen WHERE at < \(cutoff)", nil, nil, nil)
    }
    /// Forgets everything saved since `date`.
    public func forget(since date: Date) {
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return }
        sqlite3_exec(d, "DELETE FROM seen WHERE at >= \(date.timeIntervalSince1970)", nil, nil, nil)
        last = [:]
    }
    public func clear() {
        lock.lock(); defer { lock.unlock() }
        if let db { sqlite3_close(db) }
        db = nil; last = [:]
        let u = path ?? Self.file
        for f in [u.path, u.path + "-wal", u.path + "-shm"] { try? FileManager.default.removeItem(atPath: f) }
    }
    public var count: Int {
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return 0 }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(d, "SELECT count(*) FROM seen", -1, &st, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(st) }
        return sqlite3_step(st) == SQLITE_ROW ? Int(sqlite3_column_int64(st, 0)) : 0
    }

    // Test seam: save text as if it had been on screen.
    func add(_ text: String, title: String, app: String, site: String? = nil, at: Date = Date()) {
        lock.lock(); defer { lock.unlock() }
        guard let d = open() else { return }
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(d, "INSERT INTO seen(text, title, app, site, at) VALUES (?, ?, ?, ?, ?)", -1, &st, nil) == SQLITE_OK else { return }
        defer { sqlite3_finalize(st) }
        bind(st, 1, text); bind(st, 2, title); bind(st, 3, app); bind(st, 4, site); sqlite3_bind_double(st, 5, at.timeIntervalSince1970)
        sqlite3_step(st)
    }

    private func bind(_ st: OpaquePointer?, _ i: Int32, _ s: String?) {
        if let s { sqlite3_bind_text(st, i, s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) } else { sqlite3_bind_null(st, i) }
    }
    private func column(_ st: OpaquePointer?, _ i: Int32) -> String? {
        sqlite3_column_text(st, i).map { String(cString: $0) }
    }
}
