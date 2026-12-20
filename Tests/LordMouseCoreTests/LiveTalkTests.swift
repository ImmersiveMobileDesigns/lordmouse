import Foundation
import Network
import Testing
@testable import LordMouseCore

/// Live voice the whole way through, against a pretend voice AI on this Mac: a real connection, made-up sound in place of
/// a microphone, memory in place of the speakers. Nothing here reaches the internet, listens or makes a sound.
@Suite struct LiveTalk {
    /// What a conversation did, for a test to wait on.
    final class Seen: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Live.News] = [], from = 0
        var books: [Live.Spent] = [], left: Double?, locked = false
        func add(_ n: Live.News) { lock.lock(); all.append(n); lock.unlock() }
        func with<T>(_ f: (Seen) -> T) -> T { lock.lock(); defer { lock.unlock() }; return f(self) }
        var news: [Live.News] { lock.lock(); defer { lock.unlock() }; return all }
        /// Waits for news like this, after what was waited for before.
        func until<T>(_ seconds: Double = 15, _ f: (Live.News) -> T?) async throws -> T {
            let end = Date() + seconds
            while Date() < end {
                let now = news
                while from < now.count { from += 1; if let t = f(now[from - 1]) { return t } }
                try await Task.sleep(for: .milliseconds(10))
            }
            throw Never_(news: news)
        }
        struct Never_: Error { let news: [Live.News] }
        func mood(_ m: Live.Mood) async throws { _ = try await until { if case .mood(m) = $0 { return true }; return nil } }
        func step() async throws -> Cloud.Call { try await until { if case .step(let c, _) = $0 { return c }; return nil } }
        func ended(_ seconds: Double = 25) async throws -> Live.Why { try await until(seconds) { if case .ended(let w) = $0 { return w }; return nil } }
    }

    static func plan(_ port: UInt16, _ room: Live.PretendRoom, _ seen: Seen) -> Live.Plan {
        var p = Live.Plan(setup: .init(model: Live.models[0].id, voice: "marin", rules: "rules", tools: [Cloud.Tool("look", "Look.")]), key: "test-key-1234")
        p.limits = { var l = Live.Limits(); l.quiet = 30; l.total = 60; l.steps = 5; l.minute = (0.01, 0.024); return l }()
        p.pretend(port, { room })
        p.book = { s in seen.with { $0.books.append(s) } }
        p.left = { seen.with { $0.left } }
        p.locked = { seen.with { $0.locked } }
        return p
    }
    struct Set_ { let server: Live.PretendServer, room = Live.PretendRoom(), seen = Seen(), talk: Live.Conversation
        init(_ turns: [(String, Live.PretendAnswer)] = [], more: [Live.PretendAnswer] = [], ready: Bool = true, change: (inout Live.Plan) -> Void = { _ in }) throws {
            server = try Live.PretendServer(turns, more: more, ready: ready)
            var p = LiveTalk.plan(server.port, room, seen)
            change(&p)
            talk = Live.Conversation(p) { [seen] in seen.add($0) }
        }
        /// Waits until the server got a message like this.
        func got(_ f: ([String: Any]) -> Bool) async throws -> [String: Any] {
            for _ in 0..<1000 { if let v = server.sent.first(where: f) { return v }; try await Task.sleep(for: .milliseconds(10)) }
            Issue.record("the server never got it: \(server.sent)"); throw CancellationError()
        }
        func result(_ call: String) async throws -> String { (try await got { ($0["item"] as? [String: Any])?["call_id"] as? String == call }["item"] as? [String: Any])?["output"] as? String ?? "" }
    }
    static func did(_ text: String) -> Live.Stepped { .init(text: text, screen: "<screen>five</screen>") }

    @Test func aTalkWithAStepInIt() async throws {
        let t = try Set_([("press five", .does("c1", "press", ["id": 1]))], more: [.says("Done.", ms: 600)])
        try await t.seen.mood(.listening)
        t.room.speak()
        let step = try await t.seen.step()
        #expect(step.name == "press" && step.int("id") == 1)
        t.talk.stepped(Self.did("Pressed Five"))
        try await t.seen.mood(.talking)
        try await t.seen.mood(.listening)
        #expect(try await t.result("c1") == "Pressed Five")
        _ = try await t.got { (($0["item"] as? [String: Any])?["id"] as? String) == "look_1" }
        #expect(t.room.heard.count == Live.rate * 6 / 10, "the whole answer was heard")
        t.talk.end(.asked)
        #expect(try await t.seen.ended() == .asked)
        // Two answers and a second of writing down, by the price list.
        let want = 2 * (900 * 0.6 + 100 * 20) / 1e6 + 0.0045 / 60, cost = t.seen.books.map(\.dollars).reduce(0, +)
        #expect(abs(cost - want) < 1e-6, "\(cost) \(want)")
        // The key is on the request that opens the line, and in no message. The rules and tools come before any sound.
        #expect(t.server.header("Authorization") == "Bearer test-key-1234")
        let all = t.server.everything
        #expect(!"\(all)".contains("test-key") && all.first?["type"] as? String == "session.update")
        t.server.stop()
    }

    @Test func afterItEndsTheMicrophoneIsSilent() async throws {
        let t = try Set_([("bye", .does("e", "end_conversation"))])
        try await t.seen.mood(.listening)
        try await Task.sleep(for: .milliseconds(300))
        #expect(t.server.sounds() > 3 && t.room.isListening, "sound goes out while it is on")
        t.talk.endNow(.asked)
        #expect(t.room.isClosed && !t.room.isListening, "it is off when the app closes, not a moment later")
        _ = try await t.got { $0["type"] as? String == "hung up" }
        let over = Date()
        t.room.speak()
        try await Task.sleep(for: .milliseconds(300))
        #expect(t.server.sounds(since: over) == 0)
        #expect(try await t.seen.ended() == .asked)
        // Nothing more can come of it.
        t.talk.stepped(Self.did("late")); t.talk.hold(); t.talk.end(.quiet)
        try await Task.sleep(for: .milliseconds(100))
        #expect(t.seen.news.count { if case .ended = $0 { return true }; return false } == 1)
        t.server.stop()
    }

    @Test func aRiskyStepWaitsForTheScreenWhateverIsSaid() async throws {
        // It doesn't say "yes" itself: on a busy Mac the person's yes can fall on its last words, and is then taken for its echo.
        let t = try Set_([("send it", .does("c1", "press")), ("yes", .does("c2", "press")), ("open the report", .does("c3", "open"))], more: [.says("Please press a button on the screen.", ms: 200)])
        try await t.seen.mood(.listening)
        t.room.speak()
        #expect(try await t.seen.step().id == "c1")
        t.talk.asks()
        _ = try await t.got { "\($0)".contains("on the screen. A spoken yes") && ($0["item"] as? [String: Any])?["role"] as? String == "system" }
        _ = try await t.got { ($0["response"] as? [String: Any])?["tool_choice"] as? String == "none" }
        try await t.seen.mood(.talking)
        try await t.seen.mood(.listening)
        // "Yes", out loud: from the person, a video, anybody. The step still waits, and another one is refused.
        t.room.speak()
        let second = try await t.result("c2"); #expect(second.hasPrefix("Not done: LordMouse is asking the user"), "\(second)")
        // No, on the screen. Nothing more is done until the person asks for something else.
        t.talk.stepped(.init(text: "The user said no.", halted: true))
        #expect(try await t.result("c1") == "The user said no.")
        try await Task.sleep(for: .milliseconds(400))
        #expect(t.server.sent.count { $0["type"] as? String == "response.create" } == 1, "the AI isn't asked to go on after a no")
        t.room.speak()
        #expect(try await t.seen.step().id == "c3")
        t.talk.endNow(.asked); t.server.stop()
    }

    @Test func stopSilencesItAndSaysHowMuchWasHeard() async throws {
        let t = try Set_([("read this to me", .says("It says a lot of things", ms: 5000))])
        try await t.seen.mood(.listening)
        t.room.speak()
        try await t.seen.mood(.talking)
        try await Task.sleep(for: .milliseconds(500))
        t.talk.hold()
        let v = try await t.got { $0["type"] as? String == "conversation.item.truncate" }, ms = v["audio_end_ms"] as? Int ?? 0
        #expect((350..<2500).contains(ms) && v["item_id"] as? String == "out1", "\(v)")
        try await t.seen.mood(.listening)
        t.talk.endNow(.asked); t.server.stop()
    }

    @Test func itDoesNotHearItselfButHearsThePerson() async throws {
        let t = try Set_([("tell me", .says("Once there was a mouse", ms: 6000)), ("shorter please", .says("All right."))])
        // The speakers are near the microphone: a third of what is played comes back.
        t.room.echo = 0.33
        try await t.seen.mood(.listening)
        t.room.speak()
        try await t.seen.mood(.talking)
        let began = Date()
        // Two seconds of it, by what the speakers have played: a Mac that is busy takes longer.
        let end = Date() + 20
        while t.room.played < Live.rate * 2, Date() < end { try await Task.sleep(for: .milliseconds(20)) }
        #expect(t.room.played >= Live.rate * 2, "it was cut short")
        #expect(t.server.sounds(since: began + 0.1) == 0, "its own voice went out")
        // The person talks over it.
        t.room.speak(ms: 600, level: 0.4)
        let v = try await t.got { $0["type"] as? String == "conversation.item.truncate" }, ms = v["audio_end_ms"] as? Int ?? 0
        #expect((1900..<4500).contains(ms), "\(ms)")
        // This answer was whole already, so there was nothing to call off. And what they said got there.
        #expect(!t.server.sent.contains { $0["type"] as? String == "response.cancel" })
        try await t.seen.mood(.talking)
        t.talk.endNow(.asked); t.server.stop()
    }

    @Test func itEndsAfterAQuietSpellAndWhenTheMacIsLocked() async throws {
        var t = try Set_ { $0.limits.quiet = 1 }
        try await t.seen.mood(.listening)
        #expect(try await t.seen.ended() == .quiet)
        _ = try await t.got { $0["type"] as? String == "hung up" }
        #expect(t.room.isClosed)
        t.server.stop()
        t = try Set_()
        try await t.seen.mood(.listening)
        t.seen.with { $0.locked = true }
        #expect(try await t.seen.ended() == .locked)
        t.server.stop()
    }

    @Test func theMonthlyLimitEndsItPolitely() async throws {
        let t = try Set_([("tell me", .says("Here it is.", ms: 700))], more: [.says("More.", ms: 700)])
        try await t.seen.mood(.listening)
        t.seen.with { $0.left = 0.002 }
        try await Task.sleep(for: .milliseconds(1200))
        t.room.speak()
        try await t.seen.mood(.talking)
        #expect(try await t.seen.ended() == .cap)
        #expect(t.room.heard.count == Live.rate * 7 / 10, "it finished its sentence")
        #expect(t.room.isDeaf, "the microphone was off before that")
        #expect(!t.server.sent.contains { $0["type"] as? String == "response.create" })
        t.server.stop()
    }

    @Test func aBrokenMicrophoneSaysSo() async throws {
        let room = Live.PretendRoom(); room.broken = .microphone
        let server = try Live.PretendServer(), seen = Seen()
        _ = Live.Conversation(Self.plan(server.port, room, seen)) { seen.add($0) }
        #expect(try await seen.ended() == .microphone)
        server.stop()
    }

    static func why(_ port: UInt16) async throws -> Live.Why {
        let seen = Seen()
        _ = Live.Conversation(plan(port, .init(), seen)) { seen.add($0) }
        return try await seen.ended()
    }

    @Test(arguments: [("401 Unauthorized", Live.Why.key), ("403 Forbidden", .barred), ("429 Too Many Requests", .turnedAway), ("404 Not Found", .model), ("500 Oops", .company)])
    func aRefusalSaysWhy(_ status: String, _ want: Live.Why) async throws {
        let (stop, port) = try Live.pretendAnswer("HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        #expect(try await Self.why(port) == want)
        stop()
    }

    @Test func theKeyIsNeverSentOnToAnotherAddress() async throws {
        final class Count: @unchecked Sendable { var n = 0 }
        let count = Count(), (stopOther, there) = try Live.pretendAnswer("HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n") { count.n += 1 }
        let (stop, port) = try Live.pretendAnswer("HTTP/1.1 302 Found\r\nLocation: http://127.0.0.1:\(there)/\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
        let why = try await Self.why(port)
        #expect([.company, .offline].contains(why) && count.n == 0, "\(why)")
        stop(); stopOther()
    }

    @Test func aDeadLineSaysSo() async throws {
        // Nobody there at all.
        let (stop, port) = try Live.pretendAnswer("")
        stop()
        try await Task.sleep(for: .milliseconds(200))
        #expect(try await Self.why(port) == .offline)
        // The line goes dead in the middle.
        let t = try Set_()
        try await t.seen.mood(.listening)
        t.server.hangUp()
        #expect(try await t.seen.ended() == .lost)
        #expect(t.room.isClosed)
        t.server.stop()
    }

    @Test func aServerThatNeverGetsReadyIsGivenUpOn() async throws {
        let t = try Set_(ready: false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!t.room.isListening, "the microphone stays off until the other side is ready")
        t.talk.end(.asked)
        #expect(try await t.seen.ended() == .asked)
        #expect(t.server.sounds() == 0)
        t.server.stop()
    }
}
