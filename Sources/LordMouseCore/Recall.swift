import AppKit
import CryptoKit

/// Screen memory: the words in the window you're using, saved every few seconds so you can find them again.
/// Off unless the person turns it on. Words only, never pictures. Kept only on this Mac, for as many days as they chose, in a folder only
/// they can open and that Spotlight and Time Machine leave out. Every look at a window is locked with a key from the Keychain, so the
/// file shows no words, only when something was saved. Nothing from password apps, windows with a password field, private browser
/// windows, blocked apps or sites, or while macOS is protecting what's typed: see `RecallRules`.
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
        set { UserDefaults.standard.set(newValue, forKey: "recall.on"); shared.changed() }
    }
    public static var keepDays: Int {
        get { UserDefaults.standard.object(forKey: "recall.days") as? Int ?? 7 }
        set { UserDefaults.standard.set(newValue, forKey: "recall.days"); Task.detached(priority: .utility) { shared.prune() } }
    }
    public static var pausedUntil: Date? {
        get { UserDefaults.standard.object(forKey: "recall.paused") as? Date }
        set { UserDefaults.standard.set(newValue, forKey: "recall.paused"); shared.changed() }
    }
    /// Turned on, and not paused. Then the person sees a sign of it, before anything is saved.
    public static var saves: Bool { on && (pausedUntil ?? .distantPast) < Date() }

    /// It never fills the disk: past this many bytes the oldest go first.
    static let room = 1 << 30

    let folder: URL, old: URL
    private var url: URL { folder.appendingPathComponent("recall.sqlite") }
    private let keys: RecallKeys
    /// One for the file and what is known of it, one around the Keychain, which may ask the person and take as long as they do.
    private let lock = NSLock(), keyLock = NSLock()
    private var file: RecallFile?, held: SymmetricKey?
    /// These two are asked for on the main thread, which mustn't wait for a file. Their lock is never kept.
    private let quick = NSLock()
    private var _problem: RecallTrouble?, _epoch = 0
    private var problem: RecallTrouble? { get { quick.lock(); defer { quick.unlock() }; return _problem } set { quick.lock(); _problem = newValue; quick.unlock() } }
    /// Goes up with everything that ends or erases: what was being read or moved before then isn't saved after it.
    private var epoch: Int { quick.lock(); defer { quick.unlock() }; return _epoch }
    private func raise() { quick.lock(); _epoch += 1; quick.unlock() }
    private var last: [String: (hash: Int, at: Date)] = [:]       // window → what was saved last

    /// `home`: another folder than the person's, for tests.
    init(home: URL? = nil, keys: RecallKeys = .standard) {
        let home = home ?? Self.home
        // The ending keeps Spotlight out.
        folder = home.appendingPathComponent("screen-memory.noindex"); old = home.appendingPathComponent("recall.sqlite"); self.keys = keys
    }
    private static var home: URL {
        if let d = TestData.folder { return d }
        #if DEBUG      // its key is only pretended, so it stays away from the person's own
        return FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-debug-\(getpid())")
        #else
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse")
        #endif
    }

    private func locked<T>(_ f: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return f() }
    private func changed() { raise(); Self.tell() }
    private static func tell() { DispatchQueue.main.async { NotificationCenter.default.post(name: .recallChanged, object: nil) } }

    // MARK: the file and its key

    /// With the lock held.
    private func open(create: Bool = false) -> RecallFile? {
        if let file { return file }
        guard problem != .broken, create || FileManager.default.fileExists(atPath: url.path) else { return nil }
        if create {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            var f = folder, v = URLResourceValues(); v.isExcludedFromBackup = true
            try? f.setResourceValues(v)
        }
        file = RecallFile(url, create: create, setup: """
            PRAGMA auto_vacuum=INCREMENTAL; PRAGMA journal_mode=WAL; PRAGMA secure_delete=ON;
            CREATE TABLE IF NOT EXISTS sealed(id INTEGER PRIMARY KEY AUTOINCREMENT, at REAL NOT NULL, box BLOB NOT NULL);
            CREATE INDEX IF NOT EXISTS sealed_at ON sealed(at);
            CREATE TABLE IF NOT EXISTS lock(name TEXT NOT NULL, proof BLOB NOT NULL);
            CREATE TABLE IF NOT EXISTS moved(mark TEXT NOT NULL);
            """)
        if file == nil { problem = .broken; Self.tell() }
        return file
    }

    /// Why nothing can be read or saved now, if so.
    public var trouble: RecallTrouble? { problem }
    /// The person wants it tried again. Not on the main thread, like a search.
    public func tryAgain() { problem = nil; _ = key(make: false); Self.tell() }

    private static let proof = Data("screen memory".utf8)

    /// The key, asked for once. `make`: a new one, when there is nothing yet that another one locks. Not on the main thread: macOS may ask the person.
    private func key(make: Bool) -> SymmetricKey? {
        keyLock.lock(); defer { keyLock.unlock() }
        let (known, stuck, name, proof, empty, began) = locked { () -> (SymmetricKey?, Bool, String?, Data, Bool, Int) in
            if held != nil || problem != nil { return (held, problem != nil, nil, Data(), false, epoch) }
            guard let f = open() else { return (nil, false, nil, Data(), true, epoch) }
            var name: String?, proof = Data()
            f.run("SELECT name, proof FROM lock LIMIT 1", []) { name = $0.text(0); proof = $0.data(1); return false }
            return (nil, false, name, proof, f.number("SELECT id FROM sealed LIMIT 1") == nil, epoch)
        }
        if known != nil || stuck { return known }
        func hold(_ k: SymmetricKey) -> SymmetricKey? { locked { guard file != nil, epoch == began || name != nil else { return nil }; held = k; return k } }
        if let name {
            switch keys.read(name) {
            case .refused: return fail(.refused)
            case .key(let d):
                let k = SymmetricKey(data: d)
                if let b = try? AES.GCM.SealedBox(combined: proof), (try? AES.GCM.open(b, using: k)) == Self.proof { return hold(k) }
            case .none: break
            }
        }
        // The key is gone, or never was. Rows it locked stay as they are, and no other key is mixed in with them.
        guard empty else { return fail(.lost) }
        guard make else { return nil }
        let fresh = SymmetricKey(size: .bits256), new = UUID().uuidString, raw = fresh.withUnsafeBytes { Data($0) }
        guard keys.make(new, raw), case .key(let back) = keys.read(new) else { return fail(.refused) }
        let k = SymmetricKey(data: back)
        guard let shown = try? AES.GCM.seal(Self.proof, using: k).combined else { return nil }
        let kept = locked { () -> Bool in
            guard let f = open(create: true) else { return false }
            return f.run("BEGIN IMMEDIATE") && f.run("DELETE FROM lock", []) && f.run("INSERT INTO lock(name, proof) VALUES (?, ?)", [new, shown]) && f.run("COMMIT")
        }
        if !kept { keys.drop(new); locked { _ = file?.run("ROLLBACK") }; return nil }
        if let name { keys.drop(name) }
        return locked { guard file != nil else { return nil }; held = k; return k }
    }
    private func fail(_ why: RecallTrouble) -> SymmetricKey? { problem = why; Self.tell(); return nil }

    // MARK: saving

    /// Saves what's in the window now, unless it's the same as last time or it's off limits.
    @discardableResult public func capture(_ pid: pid_t) -> Bool {
        guard Self.saves, trouble == nil, let app = NSRunningApplication(processIdentifier: pid) else { return false }
        let began = epoch
        // Asked before the words are read and again after: the person may move to a private window or a blocked site in between.
        let before = RecallRules(pid, app)
        guard before.why == nil || before.why == "unknown site" else { return false }
        let look = Screen.seen(pid, limit: 20_000)
        var now = RecallRules(pid, app)
        now.places = look.places; now.password = now.password || look.password
        guard now.why == nil, now.title == before.title, now.site == before.site, look.text.count > 20 else { return false }
        let window = "\(pid)|\(now.title)", hash = look.text.hashValue
        // What stays open for days is saved again before what was saved of it is deleted.
        if locked({ last[window].map { $0.hash == hash && Date().timeIntervalSince($0.at) < 12 * 3600 } ?? false }) { return false }
        guard save(Seen(at: Date(), app: now.app, title: now.title, site: now.site, text: look.text), began: began) else { return false }
        locked { if last.count > 500 { last = [:] }; last[window] = (hash, Date()) }
        return true
    }

    /// `began`: the epoch it was read in. Nothing is saved that the person has turned off, paused or erased since.
    @discardableResult func save(_ e: Seen, began: Int? = nil) -> Bool {
        guard let k = key(make: true), let box = e.sealed(k) else { return false }
        return locked {
            guard began == nil || began == epoch, held == k, let f = open() else { return false }
            return f.run("INSERT INTO sealed(at, box) VALUES (?, ?)", [e.at.timeIntervalSince1970, box])
        }
    }

    // MARK: finding

    /// Newest first. Words are matched in any order, from their beginning; "quotes" keep a phrase together. Without words, the latest.
    /// The same window within ten minutes counts once. `stop` ends it early. It can take a while: not on the main thread.
    public func search(_ query: String, limit: Int = 30, stop: () -> Bool = { false }) -> [Hit] {
        let terms = RecallFind.terms(query)
        if terms.isEmpty, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return [] }
        var hits: [Hit] = []
        func look(_ id: Int64, _ e: Seen) -> Bool {
            if RecallFind.has(e, terms), !hits.suffix(20).contains(where: { $0.app == e.app && $0.title == e.title && abs($0.date.timeIntervalSince(e.at)) < 600 }) {
                hits.append(Hit(id: id, date: e.at, app: e.app, title: e.title, site: e.site, snippet: RecallFind.excerpt(e.text, terms)))
            }
            return hits.count < limit && !stop()
        }
        if let k = key(make: false) {
            each(stop) { id, at, box in Seen(box, at: at, key: k).map { look(id, $0) } ?? true }
        }
        // What an earlier version saved and couldn't be moved yet.
        let new = hits; hits = []
        eachOld { id, e in look(-id, e) }
        return Array((new + hits).sorted { $0.date > $1.date }.prefix(limit))
    }
    public func latest(limit: Int = 30) -> [Hit] { search("", limit: limit) }

    /// Rows in small parts, so that what is being saved doesn't wait for a long search.
    private func each(_ stop: () -> Bool, _ f: (Int64, Date, Data) -> Bool) {
        var at = Double.greatestFiniteMagnitude, id = Int64.max
        while !stop() {
            var part: [(Int64, Double, Data)] = []
            locked { _ = open()?.run("SELECT id, at, box FROM sealed WHERE at < ?1 OR (at = ?1 AND id < ?2) ORDER BY at DESC, id DESC LIMIT 100", [at, id]) { part.append(($0.int(0), $0.double(1), $0.data(2))); return true } }
            for p in part where !f(p.0, Date(timeIntervalSince1970: p.1), p.2) { return }
            guard let l = part.last else { return }
            (id, at) = (l.0, l.1)
        }
    }

    /// Everything that window said.
    public func full(_ id: Int64) -> String? {
        if id < 0 { var t: String?; RecallFile(old)?.run("SELECT text FROM seen WHERE rowid = ?", [-id]) { t = $0.text(0); return false }; return t }
        guard let k = key(make: false) else { return nil }
        var row: (Double, Data)?
        locked { _ = open()?.run("SELECT at, box FROM sealed WHERE id = ?", [id]) { row = ($0.double(0), $0.data(1)); return false } }
        return row.flatMap { Seen($0.1, at: Date(timeIntervalSince1970: $0.0), key: k) }?.text
    }
    /// Where the words of a search are in a text, to mark them.
    public static func found(_ query: String, in text: String) -> [NSRange] { RecallFind.ranges(RecallFind.terms(query), in: text).map { NSRange($0, in: text) } }

    /// When the oldest thing in it was on screen.
    public var oldest: Date? {
        var first: [Double] = []
        locked { _ = open()?.run("SELECT min(at) FROM sealed", []) { first.append($0.double(0)); return false } }
        RecallFile(old)?.run("SELECT min(at) FROM seen", []) { first.append($0.double(0)); return false }
        return first.filter { $0 > 0 }.min().map { Date(timeIntervalSince1970: $0) }        // nothing in it reads as 0
    }
    public var count: Int { locked { open()?.number("SELECT count(*) FROM sealed") ?? 0 } + (RecallFile(old)?.number("SELECT count(*) FROM seen") ?? 0) }
    public var isEmpty: Bool {
        // A file that can't be read isn't empty: the person must be able to delete it.
        func here(_ path: String) -> Bool { FileManager.default.fileExists(atPath: path) }
        return locked { !here(url.path) || open()?.number("SELECT count(*) FROM (SELECT id FROM sealed LIMIT 1)") == 0 }
            && (!here(old.path) || RecallFile(old)?.number("SELECT count(*) FROM (SELECT rowid FROM seen LIMIT 1)") == 0)
    }

    // MARK: deleting

    /// Once an hour, on or off: what an earlier version left in the open is locked up, and what is past its days goes.
    public func tidy() { moveOld(); prune() }

    /// Deletes what is past its days, and the oldest when it all takes too much room. Needs no key.
    public func prune() { prune(room: Self.room) }
    func prune(room: Int, now: Date = Date()) {
        let cutoff = now.addingTimeInterval(-Double(max(Self.keepDays, 0)) * 86400).timeIntervalSince1970
        locked {
            guard let f = open() else { return }
            f.run("DELETE FROM sealed WHERE at < ?", [cutoff])
            if (f.number("SELECT total(length(box)) FROM sealed") ?? 0) > room {
                f.run("DELETE FROM sealed WHERE id IN (SELECT id FROM (SELECT id, sum(length(box)) OVER (ORDER BY at DESC, id DESC) AS size FROM sealed) WHERE size > ?)", [room / 10 * 9])
            }
            f.run("PRAGMA incremental_vacuum"); f.run("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        if let o = RecallFile(old) { o.run("PRAGMA secure_delete=ON"); o.run("DELETE FROM seen WHERE at < \(cutoff)") }
    }
    /// Forgets everything saved since `date`. False if some of it is still there.
    @discardableResult public func forget(since date: Date) -> Bool {
        let t = date.timeIntervalSince1970
        let gone = locked { () -> Bool in
            raise(); last = [:]
            guard FileManager.default.fileExists(atPath: url.path) else { return true }
            guard let f = open(), f.run("DELETE FROM sealed WHERE at >= ?", [t]) else { return false }
            f.run("PRAGMA incremental_vacuum"); f.run("PRAGMA wal_checkpoint(TRUNCATE)")
            return true
        }
        defer { Self.tell() }
        guard FileManager.default.fileExists(atPath: old.path) else { return gone }
        guard let o = RecallFile(old), o.run("PRAGMA secure_delete=ON"), o.run("DELETE FROM seen WHERE at >= \(t)") else { return false }
        o.run("PRAGMA wal_checkpoint(TRUNCATE)")
        return gone
    }
    /// Deletes all of it, also what can't be read any more, and its key. The next look begins anew. False if something is still there.
    @discardableResult public func clear() -> Bool {
        var name: String?
        let gone = locked { () -> Bool in
            raise(); last = [:]
            open()?.run("SELECT name FROM lock LIMIT 1", []) { name = $0.text(0); return false }
            file?.close(); file = nil; held = nil
            let gone = RecallFile.remove(url)
            try? FileManager.default.removeItem(at: folder)
            problem = gone ? nil : problem
            return RecallFile.remove(old) && gone
        }
        if let name, gone { let keys = keys; Task.detached { keys.drop(name) } }
        Self.tell()
        return gone
    }

    // MARK: what an earlier version saved in the open

    private func eachOld(_ f: (Int64, Seen) -> Bool) {
        RecallFile(old)?.run("SELECT rowid, at, app, title, site, text FROM seen ORDER BY at DESC", []) { f($0.int(0), Self.oldRow($0)) }
    }
    private static func oldRow(_ r: RecallFile.Row) -> Seen { Seen(at: Date(timeIntervalSince1970: r.double(1)), app: r.text(2) ?? "", title: r.text(3) ?? "", site: r.text(4), text: r.text(5) ?? "") }

    /// Locks up the old rows, all or none, and only then deletes the old file. When something is in the way it stays, still found by a search, and is tried again.
    /// False if it is still there.
    @discardableResult func moveOld() -> Bool {
        guard FileManager.default.fileExists(atPath: old.path) else { return true }
        let began = epoch
        guard let o = RecallFile(old), let n = o.number("SELECT count(*) FROM seen") else { return false }
        if n == 0 { return RecallFile.remove(old) }
        // Known by this, should the old file outlast its move: then its rows are here already.
        var mark = ""
        o.run("SELECT count(*), min(at), max(at), max(rowid) FROM seen", []) { mark = "\($0.int(0)) \($0.double(1)) \($0.double(2)) \($0.int(3))"; return false }
        guard let k = key(make: true), let f = RecallFile(url) else { return false }      // a file handle of its own: the main one stays free to read
        defer { f.close() }
        if f.number("SELECT count(*) FROM moved WHERE mark = ?", [mark]) == 1 { o.close(); return RecallFile.remove(old) }
        guard f.run("BEGIN IMMEDIATE") else { return false }
        var done = 0, whole = true
        let read = o.run("SELECT rowid, at, app, title, site, text FROM seen ORDER BY rowid", []) { r in
            let e = Self.oldRow(r)
            // What locks can be unlocked, or the old row stays.
            whole = e.sealed(k).map { Seen($0, at: e.at, key: k) != nil && f.run("INSERT INTO sealed(at, box) VALUES (?, ?)", [e.at.timeIntervalSince1970, $0]) } ?? false
            done += 1
            return whole && epoch == began
        }
        // Forgotten or deleted meanwhile: what was read before that isn't brought back. Whoever forgets something waits for this to end, and then looks in here too.
        guard read, whole, done == n, epoch == began, f.run("INSERT INTO moved(mark) VALUES (?)", [mark]), f.run("COMMIT") else { f.run("ROLLBACK"); return false }
        o.close()
        return RecallFile.remove(old)
    }

    // Test seam: save text as if it had been on screen.
    func add(_ text: String, title: String, app: String, site: String? = nil, at: Date = Date()) { save(Seen(at: at, app: app, title: title, site: site, text: text)) }
}

extension Notification.Name {
    /// Screen memory was turned on, off or paused, something was deleted from it, or it can't be read.
    public static let recallChanged = Notification.Name("LordMouse.recallChanged")
}
