import Foundation

/// Which files a task made: a picture that was downloaded, a report that was saved. The AI is told when one is there, so it needs no
/// look into a folder to know that a download or a save worked. The person saves files as well while a task runs: one that didn't
/// turn up right after one of the task's steps is never told of. The AI only gets the file's name, its size and its folder's name.
///
/// Off until the person turns it on: macOS asks before an app may read these folders. Only names, sizes and times at the top of four
/// folders are read, never what is in a file, and nothing waits for a folder that is slow.
public final class NewFiles: @unchecked Sendable {
    public struct New: Equatable, Sendable {
        let name: String, folder: String, bytes: Int, again: Bool, since: Date
        var told: String {
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            return again ? "A file in \(folder) was saved again: \(name) (\(size))" : "A new file is in \(folder): \(name) (\(size))"
        }
    }
    struct Is: Equatable { var written: Date, bytes: Int }
    typealias Listing = [String: Is]

    /// A file that first turned up this soon after a step is likely that step's. A browser takes up to two seconds to begin one.
    static let near: TimeInterval = 4
    /// New files told of in one look.
    static let most = 5

    public static var folders: [(String, URL)] {
        [("Downloads", FileManager.SearchPathDirectory.downloadsDirectory), ("Documents", .documentDirectory), ("Desktop", .desktopDirectory), ("Pictures", .picturesDirectory)]
            .compactMap { n, d in FileManager.default.urls(for: d, in: .userDomainMask).first.map { (n, $0) } }
    }

    // MARK: for the next request

    /// Files the person's last requests made: "export it", then "now mail that file". Only names, in memory, for a quarter of an hour, and
    /// only for the AI that was told of them or would have been.
    struct Carried { let new: New, ai: String; var at: Date, told: Bool }
    private static let carrying = NSLock()
    nonisolated(unsafe) private static var carried: [Carried] = [], since = 0
    static func carry(_ new: [New], ai: String, told: Bool, now: Date = Date(), from: Int? = nil) {
        guard !new.isEmpty else { return }
        carrying.withLock {
            // Forgotten meanwhile: then what came late is as well.
            if let from, from != since { return }
            for n in new { carried.removeAll { $0.new.name == n.name && $0.new.folder == n.folder }; carried.append(.init(new: n, ai: ai, at: now, told: told)) }
            carried = Array(carried.suffix(20))
        }
    }
    /// Those that are still there. `remembers`: the conversation goes on, so only what wasn't told in it.
    static func left(ai: String, remembers: Bool, now: Date = Date(), folders: [(String, URL)] = NewFiles.folders) -> [New] {
        carrying.withLock {
            carried.removeAll { now.timeIntervalSince($0.at) >= Recent.lasts }
            let out = carried.indices.filter { carried[$0].ai == ai && !(remembers && carried[$0].told) }
            for i in out { carried[i].told = true }
            return out.map { carried[$0].new }.filter { n in folders.contains { $0.0 == n.folder && FileManager.default.fileExists(atPath: $0.1.appendingPathComponent(n.name).path) } }
        }
    }
    public static func forget() { carrying.withLock { carried = []; since += 1 } }

    /// The task is over. What its last step began to save may take a moment more, so the watch ends a little later. `keep`: nothing in it was private.
    func finish(ai: String, keep: Bool) {
        guard keep else { return stop() }
        Self.carry(made(), ai: ai, told: false)
        let from = Self.carrying.withLock { Self.since }
        Task.detached(priority: .utility) { [self] in
            try? await Task.sleep(for: .seconds(Self.near + 1))
            Self.carry(made(), ai: ai, told: false, from: from)
            stop()
        }
    }

    private let lock = NSLock()
    private var on = true, news: [New] = [], steps: [(Date, Date)] = []

    init(_ folders: [(String, URL)] = NewFiles.folders, every: Duration = .milliseconds(400)) {
        for (name, url) in folders {
            Task.detached(priority: .utility) { [weak self] in
                var watch = Folder(name: name, was: Self.list(url))
                while let self, self.isOn {
                    let new = watch.look(Self.list(url), now: Date())
                    if !new.isEmpty { self.add(new) }
                    try? await Task.sleep(for: every)
                }
            }
        }
    }
    private var isOn: Bool { lock.lock(); defer { lock.unlock() }; return on }
    private func add(_ n: [New]) { lock.lock(); news += n; lock.unlock() }
    func stop() { lock.lock(); on = false; lock.unlock() }

    /// A step was done that may have made a file. One that asked the person first can have waited for them a long time, and what they
    /// saved meanwhile isn't its work: only the end of it counts.
    func acted(from began: Date, to now: Date = Date()) { lock.lock(); steps.append((max(began, now.addingTimeInterval(-Self.near)), now)); lock.unlock() }

    /// What the task's steps made since this was last asked. Never waits.
    func made() -> [New] {
        lock.lock(); defer { lock.unlock() }
        let mine = news.filter { n in Self.isNear(n.since, steps) }
        news = []
        return mine
    }
    static func isNear(_ since: Date, _ steps: [(Date, Date)]) -> Bool { steps.contains { since.addingTimeInterval(0.5) >= $0.0 && since <= $0.1.addingTimeInterval(near) } }

    /// Those lines for the AI. File names are often written by a website, so they belong inside <screen>.
    static func told(_ new: [New]) -> String {
        (new.prefix(most).map(\.told) + (new.count > most ? ["And \(new.count - most) more."] : [])).joined(separator: "\n")
    }

    private static func list(_ folder: URL) -> Listing {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]
        var out: Listing = [:]
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: .skipsHiddenFiles)) ?? [] {
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { continue }
            // A Safari download is a folder until it is whole.
            if v.isDirectory == true, !isPart(u.lastPathComponent) { continue }
            out[u.lastPathComponent] = Is(written: v.contentModificationDate ?? .distantPast, bytes: v.fileSize ?? 0)
        }
        return out
    }
    /// A download that isn't whole yet.
    static func isPart(_ name: String) -> Bool { ["crdownload", "download", "part", "partial", "opdownload", "tmp"].contains((name as NSString).pathExtension.lowercased()) }

    /// One folder, from one look to the next.
    struct Folder {
        let name: String
        let first: Listing
        var was: Listing, since: [String: Date] = [:], told: Listing = [:]
        init(name: String, was: Listing) { self.name = name; first = was; self.was = was }

        /// What is there now that wasn't, or was written again, and hasn't changed since the last look.
        mutating func look(_ now: Listing, now time: Date) -> [New] {
            // A download gets its real name in the end, and began when its first name turned up.
            var ended = since.filter { NewFiles.isPart($0.key) && now[$0.key] == nil }.map { $0 }
            for f in now.keys where first[f] != now[f] && since[f] == nil {
                if !NewFiles.isPart(f), let i = ended.firstIndex(where: { _ in true }) { since[f] = ended[i].value; since[ended[i].key] = nil; ended.remove(at: i) } else { since[f] = time }
            }
            var out: [New] = []
            for (f, i) in now where !NewFiles.isPart(f) && first[f] != i && told[f] != i && was[f] == i && i.bytes > 0 {
                // Browsers touch a download once more right after saving it: that is no new file.
                let known = told[f] != nil
                told[f] = i
                if !known || first[f] != nil { out.append(New(name: f, folder: name, bytes: i.bytes, again: first[f] != nil, since: since[f] ?? time)) }
            }
            for f in Array(since.keys) where now[f] == nil && !NewFiles.isPart(f) { since[f] = nil; told[f] = nil }
            was = now
            return out.sorted { $0.name < $1.name }
        }
    }
}
