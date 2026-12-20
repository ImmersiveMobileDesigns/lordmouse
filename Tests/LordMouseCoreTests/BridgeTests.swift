import Foundation
import Testing
@testable import LordMouseCore

/// Lines as they come from an AI agent, through a pipe.
struct BridgeTests {
    private func read(_ parts: [Data], limit: Int = .max) -> [String?] {
        let p = Pipe()
        Thread.detachNewThread { for d in parts { try? p.fileHandleForWriting.write(contentsOf: d) }; try? p.fileHandleForWriting.close() }
        let r = LineReader(p.fileHandleForReading.fileDescriptor, limit: limit)
        var out: [String?] = []
        repeat { out.append(r.next()) } while out.last! != nil
        // What was left in the pipe is taken out, so that the writing thread ends.
        _ = try? p.fileHandleForReading.readToEnd()
        return out
    }

    @Test func linesComeWhole() {
        #expect(read([Data("one\ntw".utf8), Data("o\n\nthr\u{e9}e\nrest".utf8)]) == ["one", "two", "", "thr\u{e9}e", nil])
        // A picture on its way back is far longer than one read.
        let long = String(repeating: "abc", count: 700_000)
        #expect(read([Data((long + "\nnext\n").utf8)]) == [long, "next", nil])
    }

    @Test func aLineWithoutAnEndIsNotReadForever() {
        let limit = 200_000, fits = String(repeating: "a", count: limit)
        #expect(read([Data((fits + "\nok\n").utf8)], limit: limit) == [fits, "ok", nil])
        #expect(read([Data(("ok\n" + fits + "a\nmore\n").utf8)], limit: limit) == ["ok", nil], "one too many")
        // It stops soon after the limit, however much there is.
        let p = Pipe(), r = LineReader(p.fileHandleForReading.fileDescriptor, limit: limit)
        Thread.detachNewThread { try? p.fileHandleForWriting.write(contentsOf: Data(repeating: 97, count: 3_000_000)); try? p.fileHandleForWriting.close() }
        #expect(r.next() == nil && r.buffer.count <= limit + 65536)
        _ = try? p.fileHandleForReading.readToEnd()
        // The longest thing an agent asks for is a request in words.
        #expect(Bridge.longest >= 1_000_000)
    }
}

/// The line between LordMouse and its helper, with a pretend LordMouse at one end.
struct LineTests {
    /// What the pretend LordMouse was asked, and the request that waits until it is let go.
    private final class Pretend: @unchecked Sendable {
        private let lock = NSLock()
        private var seen: [String] = [], left: [String] = [], open = false
        func note(_ s: String) { lock.withLock { seen.append(s) } }
        func leave(_ s: String) { lock.withLock { left.append(s) } }
        func letGo() { lock.withLock { open = true } }
        var asked: [String] { lock.withLock { seen } }
        var events: [String] { lock.withLock { left } }
        var isOpen: Bool { lock.withLock { open } }
    }
    private func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<500 { if done() { return true }; try? await Task.sleep(for: .milliseconds(20)) }; return done() }
    private func start(_ p: Pretend) throws -> (Bridge, String) {
        let path = "/tmp/lm-\(UUID().uuidString.prefix(8)).sock", b = Bridge(at: path)
        b.handle = { req, client in
            let tool = req["tool"] as? String ?? "", what = req["request"] as? String ?? tool
            p.note(what)
            if tool == "stop" { p.letGo() }
            if what == "slow" { while !p.isOpen { try? await Task.sleep(for: .milliseconds(10)) } }
            return ["ok": true, "text": what]
        }
        b.onGone = { _ in p.leave("gone"); p.letGo() }
        b.onClose = { _ in p.leave("closed") }
        try b.start()
        return (b, path)
    }
    private func ask(_ l: BridgeLine, _ req: [String: String]) -> Task<String?, Never> {
        Task { await withCheckedContinuation { c in Thread.detachNewThread { c.resume(returning: l.ask(req)?["text"] as? String) } } }
    }

    @Test func aStopGetsThroughWhileARequestRuns() async throws {
        let p = Pretend(), (b, path) = try start(p); defer { b.stop() }
        let line = BridgeLine { Bridge.connect(to: path) }
        let slow = ask(line, ["tool": "do", "request": "slow"]); #expect(await soon { p.asked == ["slow"] })
        let next = ask(line, ["tool": "do", "request": "next"]); try await Task.sleep(for: .milliseconds(100))
        #expect(await ask(line, ["tool": "status"]).value == "status")
        #expect(p.asked == ["slow", "status"], "the next request waits for its turn")
        #expect(await ask(line, ["tool": "stop"]).value == "stop")
        #expect(await slow.value == "slow"); #expect(await next.value == "next")
        #expect(p.asked == ["slow", "status", "stop", "next"] && p.events.isEmpty)
    }

    @Test func hangingUpIsNoticedWhileARequestRuns() async throws {
        let p = Pretend(), (b, path) = try start(p); defer { b.stop() }
        let c = try #require(Bridge.connect(to: path))
        Bridge.write(c, ["tool": "do", "request": "slow", "n": 1]); Bridge.write(c, ["tool": "do", "request": "never", "n": 2])
        #expect(await soon { p.asked == ["slow"] }); #expect(p.events.isEmpty)
        close(c)
        #expect(await soon { p.events == ["gone", "closed"] }, "\(p.events)")
        #expect(p.asked == ["slow"], "what waited for its turn isn't begun")
        // With nothing under way it only closes.
        let d = try #require(Bridge.connect(to: path)); Bridge.write(d, ["tool": "look", "n": 1]); _ = LineReader(d).next()
        close(d)
        #expect(await soon { p.events == ["gone", "closed", "closed"] }, "\(p.events)")
    }

    @Test func aCancelledRequestThatHasNotBegunNeverDoes() async throws {
        let p = Pretend(), (b, path) = try start(p); defer { b.stop() }
        let c = try #require(Bridge.connect(to: path)), reader = LineReader(c)
        // The cancel may even get there first. It names the request it is for.
        for r in [["tool": "stop", "n": 1, "of": 3], ["tool": "do", "request": "two", "n": 2], ["tool": "do", "request": "three", "n": 3], ["tool": "do", "request": "four", "n": 4]] as [[String: Any]] { Bridge.write(c, r) }
        var said: [Int: String] = [:]
        for _ in 0..<4 { let text = reader.next() ?? "", r = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any]; said[r?["n"] as? Int ?? 0] = r?["text"] as? String }
        #expect(said[2] == "two" && said[4] == "four" && said[3]?.hasPrefix("Stopped before") == true, "\(said)")
        #expect(!p.asked.contains("three"))
        // One that comes too late is for nobody: the request that runs by now goes on.
        Bridge.write(c, ["tool": "do", "request": "slow", "n": 5]); #expect(await soon { p.asked.last == "slow" })
        Bridge.write(c, ["tool": "stop", "n": 6, "of": 4])
        let late = (try? JSONSerialization.jsonObject(with: Data((reader.next() ?? "").utf8))) as? [String: Any]
        #expect(late?["n"] as? Int == 6 && late?["ok"] as? Bool == false && !p.isOpen && !p.asked.contains("stop")); close(c)
        // One that is taken back before it is sent isn't.
        let line = BridgeLine { Bridge.connect(to: path) }
        #expect(line.ask(["tool": "do", "request": "never"], sends: { _ in false }) == nil)
        #expect(await ask(line, ["tool": "do", "request": "five"]).value == "five"); #expect(!p.asked.contains("never"))
    }

    @Test func somebodyWhoReadsNothingHoldsUpNobodyElse() async throws {
        let p = Pretend(), (b, path) = try start(p); defer { b.stop() }
        b.handle = { req, _ in ["ok": true, "text": String(repeating: "x", count: req["tool"] as? String == "look" ? 2_000_000 : 1)] }
        let silent = (0..<ProcessInfo.processInfo.activeProcessorCount + 4).compactMap { _ in Bridge.connect(to: path) }
        for c in silent { Bridge.write(c, ["tool": "look", "n": 1]); Bridge.write(c, ["tool": "status", "n": 2]) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await ask(BridgeLine { Bridge.connect(to: path) }, ["tool": "status"]).value == "x")
        for c in silent { close(c) }
    }

    @Test func aRequestIsNeverSentTwice() async throws {
        // LordMouse was opened anew between two requests: the second still gets there, once.
        let p = Pretend(), (b, path) = try start(p)
        nonisolated(unsafe) var lines: [Int32] = []
        let line = BridgeLine { let c = Bridge.connect(to: path); if let c { lines.append(c) }; return c }
        #expect(await ask(line, ["tool": "do", "request": "one"]).value == "one")
        shutdown(lines[0], SHUT_RDWR)
        #expect(await ask(line, ["tool": "do", "request": "two"]).value == "two")
        #expect(p.asked == ["one", "two"])
        // It goes away in the middle of one: no answer, and not a second time.
        let slow = ask(line, ["tool": "do", "request": "slow"]); #expect(await soon { p.asked.last == "slow" })
        shutdown(lines.last!, SHUT_RDWR)
        #expect(await slow.value == nil); #expect(p.asked == ["one", "two", "slow"])
        b.stop()
        #expect(await ask(BridgeLine { Bridge.connect(to: path) }, ["tool": "status"]).value == nil, "nobody there")
    }
}
