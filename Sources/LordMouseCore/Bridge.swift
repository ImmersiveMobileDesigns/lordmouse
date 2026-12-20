import Foundation

/// The private line between LordMouse and its helper for Claude Code (lordmouse-mcp).
/// A Unix socket in the person's own Library folder, readable only by them. Nothing listens on the network.
/// One JSON object per line each way.
public final class Bridge: @unchecked Sendable {
    public static var path: String {
        if let d = TestData.folder { return d.path + "/agents.sock" }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse/agents.sock").path
    }

    /// Answers one request. `client` is the same for every request on one connection.
    public var handle: @Sendable (_ request: [String: Any], _ client: Int) async -> [String: Any] = { _, _ in ["ok": false, "text": "Not ready."] }
    public var onClose: @Sendable (_ client: Int) -> Void = { _ in }
    /// The other side hung up while its request was still under way. `onClose` comes after that has ended.
    public var onGone: @Sendable (_ client: Int) -> Void = { _ in }
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var next = 0

    /// `path`: tests put the socket elsewhere.
    public init(at path: String = Bridge.path) { place = path }
    private let place: String
    public var running: Bool { fd >= 0 }

    public func start() throws {
        guard fd < 0 else { return }
        let path = place
        try FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var addr = Self.address(path)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard ok == 0, chmod(path, 0o600) == 0, listen(s, 4) == 0 else { let e = errno; close(s); throw POSIXError(.init(rawValue: e) ?? .EIO) }
        fd = s
        Thread.detachNewThread { [weak self] in self?.accepting(s) }
    }

    public func stop() {
        guard fd >= 0 else { return }
        let s = fd; fd = -1
        shutdown(s, SHUT_RDWR); close(s); unlink(place)
    }

    private func accepting(_ s: Int32) {
        while true {
            let c = accept(s, nil, nil)
            if c < 0 { if errno == EINTR { continue }; return }
            // Only processes of the same person on this Mac.
            var uid: uid_t = 0, gid: gid_t = 0
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { close(c); continue }
            var one: Int32 = 1
            setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            lock.lock(); next += 1; let id = next; lock.unlock()
            Thread.detachNewThread { [weak self] in self?.serving(c, id) }
        }
    }

    /// The longest message LordMouse takes, in bytes. A request is a few sentences; without a limit any program could fill the memory
    /// before the person is even asked about it. The answers have none, because pictures go that way.
    static let longest = 1 << 20
    /// More than this at once is no agent that waits for its answers.
    static let most = 50
    /// One connection: what is under way on it, and one writer at a time.
    private final class Line: @unchecked Sendable {
        let fd: Int32
        private let lock = NSLock(), writing = NSLock()
        /// Requests without an answer, and answers that aren't out yet.
        private var working: [(place: Int, n: Int?)] = [], open = 0, count = 0, over = false, cancelled: Set<Int> = []
        init(_ fd: Int32) { self.fd = fd }
        /// Its place in the line, and nil for one too many.
        func begins(_ req: [String: Any]) -> Int? { lock.withLock { count += 1; open += 1; working.append((count, req["n"] as? Int)); return open <= Bridge.most ? count : nil } }
        /// The answer is known. From here on nobody has to be told that the other side is gone.
        func answered(_ place: Int) { lock.withLock { working.removeAll { $0.place == place } } }
        func ends() { lock.withLock { open -= 1 } }
        /// Nothing more comes. Whether something was still under way.
        func hangsUp() -> Bool { lock.withLock { over = true; return !working.isEmpty } }
        /// The request with this number isn't wanted any more, also when it isn't here yet. Whether it is under way.
        func cancel(_ n: Int) -> Bool { lock.withLock { cancelled.insert(n); return working.contains { $0.n == n } } }
        func isWanted(_ req: [String: Any]) -> Bool { lock.withLock { !over && !((req["n"] as? Int).map(cancelled.contains) ?? false) } }
        func write(_ reply: [String: Any], to req: [String: Any]) {
            var reply = reply; reply["n"] = req["n"]
            if !writing.withLock({ Bridge.write(fd, reply) }) { shutdown(fd, SHUT_RDWR) }      // the reading ends with that
        }
    }
    private func serving(_ c: Int32, _ id: Int) {
        let reader = LineReader(c, limit: Self.longest), line = Line(c), handle = handle
        // Requests take turns. A numbered stop or status doesn't wait for the one under way: that is what it is about.
        // Answers are written away from Swift's own few threads: somebody who doesn't read would hold one for good.
        let turns = DispatchQueue(label: "app.lordmouse.agent"), quick = DispatchQueue(label: "app.lordmouse.agent.now"), all = DispatchGroup()
        while let text = reader.next() {
            guard let req = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { continue }
            guard let place = line.begins(req) else { break }
            all.enter()
            if req["n"] != nil, ["stop", "status"].contains(req["tool"] as? String) {
                // A cancel for one that is over must not end the one after it.
                let late = (req["of"] as? Int).map { !line.cancel($0) } ?? false
                Task.detached { let reply = late ? ["ok": false, "text": "That request isn't running."] : await handle(req, id); line.answered(place); quick.async { line.write(reply, to: req); line.ends(); all.leave() } }
            } else {
                turns.async {
                    defer { line.ends(); all.leave() }
                    guard line.isWanted(req) else { line.answered(place); line.write(["ok": false, "text": "Stopped before it began. Nothing was done."], to: req); return }
                    let done = DispatchSemaphore(value: 0)
                    nonisolated(unsafe) var reply: [String: Any] = [:]
                    Task.detached { reply = await handle(req, id); done.signal() }
                    done.wait()
                    line.answered(place); line.write(reply, to: req)
                }
            }
        }
        if line.hangsUp() { onGone(id) }
        all.wait()
        close(c)
        onClose(id)
    }

    // MARK: the helper's side

    /// Connects to LordMouse, or returns nil if it isn't running with Claude Code turned on.
    public static func connect() -> Int32? { connect(to: path) }
    static func connect(to path: String) -> Int32? {
        let s = socket(AF_UNIX, SOCK_STREAM, 0)
        guard s >= 0 else { return nil }
        var one: Int32 = 1
        setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var addr = address(path)
        let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        if ok != 0 { close(s); return nil }
        return s
    }

    @discardableResult public static func write(_ c: Int32, _ obj: [String: Any]) -> Bool {
        guard var d = try? JSONSerialization.data(withJSONObject: obj) else { return false }
        d.append(0x0A)
        return d.withUnsafeBytes { buf in
            var sent = 0
            while sent < buf.count {
                let n = Darwin.write(c, buf.baseAddress! + sent, buf.count - sent)
                if n <= 0 { if errno == EINTR { continue }; return false }
                sent += n
            }
            return true
        }
    }

    static func address(_ path: String) -> sockaddr_un {
        var a = sockaddr_un()
        a.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8.prefix(103))
        withUnsafeMutableBytes(of: &a.sun_path) { p in for (i, b) in bytes.enumerated() { p[i] = b }; p[bytes.count] = 0 }
        return a
    }
}

/// The helper's end of the line. Several requests can be under way at once, each with its number, so a stop gets through while another
/// one waits for its answer.
public final class BridgeLine: @unchecked Sendable {
    private final class Waiting: @unchecked Sendable {
        let line: Int32, done = DispatchSemaphore(value: 0)
        var reply: [String: Any]?
        init(_ line: Int32) { self.line = line }
    }
    private let connect: @Sendable () -> Int32?
    private let lock = NSLock(), writing = NSLock()
    private var line: Int32?, number = 0, waiting: [Int: Waiting] = [:]

    public init(connect: @escaping @Sendable () -> Int32? = { Bridge.connect() }) { self.connect = connect }

    /// Waits for the answer. Nil when LordMouse isn't there, or quits meanwhile.
    /// `sends` is told the number it goes by, just before it goes. False: it isn't wanted any more, and doesn't.
    public func ask(_ req: [String: Any], sends: (Int) -> Bool = { _ in true }) -> [String: Any]? {
        // Twice, because LordMouse may have been opened anew since the last one. Never once it has the request: that would do it again.
        for _ in 0..<2 {
            lock.lock()
            if line == nil, let c = connect() { line = c; Thread.detachNewThread { [self] in reading(c) } }
            guard let c = line else { lock.unlock(); return nil }
            number += 1
            let n = number, w = Waiting(c)
            waiting[n] = w
            lock.unlock()
            guard sends(n) else { lock.withLock { waiting[n] = nil }; return nil }
            var numbered = req; numbered["n"] = n
            // Whoever reads closes the line, and not while somebody writes.
            let sent = writing.withLock { lock.withLock { line == c } && Bridge.write(c, numbered) }
            if sent { w.done.wait(); return w.reply }
            lock.withLock { waiting[n] = nil; if line == c { line = nil } }
            shutdown(c, SHUT_RDWR)
        }
        return nil
    }
    private func reading(_ c: Int32) {
        let reader = LineReader(c)
        while let text = reader.next() {
            guard let reply = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any], let n = reply["n"] as? Int else { continue }
            let w = lock.withLock { waiting.removeValue(forKey: n) }
            w?.reply = reply; w?.done.signal()
        }
        let left = lock.withLock { () -> [Waiting] in
            if line == c { line = nil }
            let mine = waiting.filter { $0.value.line == c }
            for n in mine.keys { waiting[n] = nil }
            return Array(mine.values)
        }
        writing.withLock { _ = close(c) }
        for w in left { w.done.signal() }
    }
}

/// Reads newline-ended lines from a file descriptor.
public final class LineReader {
    let fd: Int32, limit: Int
    var buffer = Data()
    /// `limit`: a line longer than this ends it, as if the other side had hung up.
    public init(_ fd: Int32, limit: Int = .max) { self.fd = fd; self.limit = limit }
    public func next() -> String? {
        var looked = 0          // what is known to hold no end of a line, so a long one isn't searched again and again
        while true {
            if let i = buffer.dropFirst(looked).firstIndex(of: 0x0A) {
                if i - buffer.startIndex > limit { return nil }
                let line = String(decoding: buffer[..<i], as: UTF8.self)
                buffer = Data(buffer[(i + 1)...])
                return line
            }
            looked = buffer.count
            if looked > limit { return nil }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            if n <= 0 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }
}
