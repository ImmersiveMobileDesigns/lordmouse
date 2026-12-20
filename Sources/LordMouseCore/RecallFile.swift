import Foundation
import SQLite3

/// A small SQLite file. Whoever has it makes sure that only one thread at a time uses it.
final class RecallFile {
    private var db: OpaquePointer?

    /// Nil when it isn't there or can't be read. `create`: makes one that only this person can open.
    init?(_ url: URL, create: Bool = false, setup: String = "") {
        guard create || FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | (create ? SQLITE_OPEN_CREATE : 0) | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { close(); return nil }
        chmod(url.path, 0o600)
        sqlite3_busy_timeout(db, 5000)
        guard run(setup) else { close(); return nil }
    }
    deinit { close() }
    func close() { sqlite3_close_v2(db); db = nil }

    /// Several statements, without values.
    @discardableResult func run(_ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }
    /// One statement. `each` gets every row, and says whether to go on.
    @discardableResult func run(_ sql: String, _ values: [Any?], each: (Row) -> Bool = { _ in true }) -> Bool {
        var st: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &st, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(st) }
        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, v) in values.enumerated() {
            let n = Int32(i + 1)
            switch v {
            case let s as String: sqlite3_bind_text(st, n, s, -1, copy)
            case let d as Double: sqlite3_bind_double(st, n, d)
            case let k as Int64: sqlite3_bind_int64(st, n, k)
            case let k as Int: sqlite3_bind_int64(st, n, Int64(k))
            case let b as Data: _ = b.withUnsafeBytes { sqlite3_bind_blob(st, n, $0.baseAddress, Int32(b.count), copy) }
            default: sqlite3_bind_null(st, n)
            }
        }
        while true {
            switch sqlite3_step(st) {
            case SQLITE_ROW: if !each(Row(st: st)) { return true }
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }
    /// The first number of an answer, or nil if there is none.
    func number(_ sql: String, _ values: [Any?] = []) -> Int? { var n: Int?; return run(sql, values) { n = Int($0.int(0)); return false } ? n : nil }

    struct Row {
        fileprivate let st: OpaquePointer?
        func int(_ i: Int32) -> Int64 { sqlite3_column_int64(st, i) }
        func double(_ i: Int32) -> Double { sqlite3_column_double(st, i) }
        func text(_ i: Int32) -> String? { sqlite3_column_text(st, i).map { String(cString: $0) } }
        func data(_ i: Int32) -> Data { sqlite3_column_blob(st, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(st, i))) } ?? Data() }
    }

    /// The file and the two that SQLite keeps beside it.
    static func all(_ url: URL) -> [String] { [url.path, url.path + "-wal", url.path + "-shm"] }
    static func remove(_ url: URL) -> Bool {
        for f in all(url) { try? FileManager.default.removeItem(atPath: f) }
        return !all(url).contains(where: FileManager.default.fileExists)
    }
}
