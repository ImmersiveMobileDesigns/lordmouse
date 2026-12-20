import Foundation

/// The private line between LordMouse and its helper for Claude Code (lordmouse-mcp).
/// A Unix socket in the person's own Library folder, readable only by them. Nothing listens on the network.
/// One JSON object per line each way.
public final class Bridge: @unchecked Sendable {
    public static var path: String {
        #if DEBUG
        if let d = ProcessInfo.processInfo.environment["LORDMOUSE_TESTDATA"] { return d + "/agents.sock" }
        #endif
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse/agents.sock").path
    }

    /// Answers one request. `client` is the same for every request on one connection.
    public var handle: @Sendable (_ request: [String: Any], _ client: Int) async -> [String: Any] = { _, _ in ["ok": false, "text": "Not ready."] }
    public var onClose: @Sendable (_ client: Int) -> Void = { _ in }
    private var fd: Int32 = -1
    private let lock = NSLock()
    private var next = 0

    public init() {}
    public var running: Bool { fd >= 0 }

    public func start() throws {
        guard fd < 0 else { return }
        let path = Self.path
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
        shutdown(s, SHUT_RDWR); close(s); unlink(Self.path)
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

    private func serving(_ c: Int32, _ id: Int) {
        let reader = LineReader(c)
        while let line = reader.next() {
            guard let req = (try? JSONSerialization.jsonObject(with: Data(line.utf8))) as? [String: Any] else { continue }
            let done = DispatchSemaphore(value: 0)
            nonisolated(unsafe) var reply: [String: Any] = [:]
            let handle = handle
            Task.detached { reply = await handle(req, id); done.signal() }
            done.wait()
            if !Self.write(c, reply) { break }
        }
        close(c)
        onClose(id)
    }

    // MARK: the helper's side

    /// Connects to LordMouse, or returns nil if it isn't running with Claude Code turned on.
    public static func connect() -> Int32? {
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

/// Reads newline-ended lines from a file descriptor.
public final class LineReader {
    let fd: Int32
    var buffer = Data()
    public init(_ fd: Int32) { self.fd = fd }
    public func next() -> String? {
        while true {
            if let i = buffer.firstIndex(of: 0x0A) {
                let line = buffer[buffer.startIndex..<i]
                buffer.removeSubrange(buffer.startIndex...i)
                return String(decoding: line, as: UTF8.self)
            }
            var chunk = [UInt8](repeating: 0, count: 65536)
            let n = read(fd, &chunk, chunk.count)
            if n < 0, errno == EINTR { continue }
            if n <= 0 { return nil }
            buffer.append(contentsOf: chunk[0..<n])
        }
    }
}
