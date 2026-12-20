import Foundation
import Testing
@testable import LordMouseCore

/// None of these uses the network: what sends a request is a stand-in.
struct SendingTests {
    /// Everything a stand-in was asked, and what was counted.
    final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var _asked: [URLRequest] = [], _counted: [Cloud.Tokens] = [], _waits: [String] = []
        var asked: [URLRequest] { lock.withLock { _asked } }
        var counted: [Cloud.Tokens] { lock.withLock { _counted } }
        var waits: [String] { lock.withLock { _waits } }
        func ask(_ r: URLRequest) -> Int { lock.withLock { _asked.append(r); return _asked.count } }
        func count(_ t: Cloud.Tokens) { lock.withLock { _counted.append(t) } }
        func wait(_ s: Said) { lock.withLock { _waits.append(s.english) } }
    }
    static func answer(_ r: URLRequest, _ status: Int, _ json: [String: Any], _ header: [String: String] = [:]) -> (Data, URLResponse) {
        (try! JSONSerialization.data(withJSONObject: json), HTTPURLResponse(url: r.url!, statusCode: status, httpVersion: nil, headerFields: header)!)
    }
    static let ok: [String: Any] = ["choices": [["message": ["content": "Hi"], "finish_reason": "stop"]], "usage": ["prompt_tokens": 100, "completion_tokens": 7, "prompt_tokens_details": ["cached_tokens": 40]]]
    func cloud(_ p: Cloud.Provider, _ log: Log, _ online: @escaping @Sendable (URLRequest, Int) async throws -> (Data, URLResponse)) -> Cloud {
        let c = Cloud(.init(provider: p, model: "m", key: "k"))
        c.online = { r in try await online(r, log.ask(r)) }
        c.count = { _, t in log.count(t) }
        c.onWait = { log.wait($0) }
        return c
    }

    @Test func readsHowLongToWait() {
        func s(_ said: String, _ header: String? = nil) -> Double? { Cloud.asksToWait(header, said).map { ($0 * 1000).rounded() / 1000 } }
        #expect(s("Rate limit reached for model. Please try again in 10.16s. Visit …") == 10.16)
        #expect(s("Please try again in 350ms.") == 0.35 && s("Please try again in 1m26.4s.") == 86.4 && s("Try again in 2m") == 120 && s("try again in 3h2m1s") == 10921)
        #expect(s("Please try again in 10.16s.", "4") == 4, "the header says it best")
        #expect(s("Please try again in a minute.") == nil && s("Try again in 5 minutes") == nil && s("") == nil)
        // At most 25 seconds, and nothing for what would take all day.
        #expect(Cloud.wait(10, attempt: 0) == 10.5 && Cloud.wait(86, attempt: 0) == 25.5 && Cloud.wait(3600, attempt: 0) == nil && Cloud.wait(nil, attempt: 1) == 3)
    }

    @Test func aWaitThatWasAskedForIsWaitedOutAndSaid() async throws {
        let log = Log(), c = cloud(.groq, log) { r, n in
            n == 1 ? Self.answer(r, 429, ["error": ["message": "Rate limit reached. Please try again in 1.6s."]]) : Self.answer(r, 200, Self.ok)
        }
        var talk = c.conversation(system: "s", tools: [])
        c.ask(&talk, "Hello")
        let began = Date(), r = try await c.send(&talk)
        #expect(r.text == "Hi" && r.tokens == .init(input: 60, output: 7, cacheRead: 40))
        #expect(log.asked.count == 2 && log.waits == ["Groq asked to wait 2 seconds…"] && Date().timeIntervalSince(began) > 1.9)
        #expect(log.counted.isEmpty, "whoever got it counts it")
    }
    @Test func aLongerWaitThanAnybodyHasIsSaidAtOnce() async {
        let log = Log(), c = cloud(.groq, log) { r, _ in Self.answer(r, 429, ["error": ["message": "Limit per day reached. Please try again in 7h12m."]]) }
        var talk = c.conversation(system: "s", tools: [])
        c.ask(&talk, "Hello")
        await #expect { _ = try await c.send(&talk) } throws: { $0.localizedDescription.contains("7h12m") }
        #expect(log.asked.count == 1 && log.waits.isEmpty)
    }
    @Test func stopEndsAWaitAtOnce() async {
        let log = Log(), c = cloud(.groq, log) { r, _ in Self.answer(r, 429, [:], ["retry-after": "20"]) }
        let began = Date(), t = Task { var talk = c.conversation(system: "s", tools: []); c.ask(&talk, "Hello"); _ = try await c.send(&talk) }
        while log.waits.isEmpty, Date().timeIntervalSince(began) < 5 { try? await Task.sleep(for: .milliseconds(10)) }
        t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(Date().timeIntervalSince(began) < 6 && log.asked.count == 1)
    }

    /// The service finishes an answer the person stopped, and it is paid for.
    @Test func aStoppedAnswerStillCounts() async {
        // It answers only once the person has been let go.
        nonisolated(unsafe) var goes = false, late = false
        let log = Log(), c = cloud(.openAI, log) { r, _ in
            let end = Date() + 20
            while !goes, Date() < end { try? await Task.sleep(for: .milliseconds(5)) }
            if !goes { late = true }
            #expect(!Task.isCancelled, "it isn't stopped with the task")
            return Self.answer(r, 200, Self.ok)
        }
        let t = Task { var talk = c.conversation(system: "s", tools: []); c.ask(&talk, "Hello"); _ = try await c.send(&talk) }
        while log.asked.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        t.cancel()
        await #expect(throws: CancellationError.self) { try await t.value }
        #expect(!late && log.counted.isEmpty, "nobody waits for it")
        goes = true
        for _ in 0..<200 where log.counted.isEmpty { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(log.counted == [.init(input: 60, output: 7, cacheRead: 40)])
    }

    @Test func anAIOnThisMacStopsWithTheTask() async {
        let log = Log(), c = cloud(.ollama, log) { r, _ in try await Task.sleep(for: .seconds(20)); return Self.answer(r, 200, Self.ok) }
        let t = Task { var talk = c.conversation(system: "s", tools: []); c.ask(&talk, "Hello"); _ = try await c.send(&talk) }
        while log.asked.isEmpty { try? await Task.sleep(for: .milliseconds(5)) }
        let stopped = Date()
        t.cancel()
        _ = await t.result
        #expect(Date().timeIntervalSince(stopped) < 5 && log.asked.count == 1 && log.counted.isEmpty)
    }

    @Test func checkingAnOpenRouterKeyReallyProvesIt() async throws {
        let models: [String: Any] = ["data": [["id": "b/two"], ["id": "a/one"]]]
        let wrong = Log(), no = cloud(.openRouter, wrong) { r, _ in r.url!.path.hasSuffix("/key") ? Self.answer(r, 401, ["error": ["message": "No auth"]]) : Self.answer(r, 200, models) }
        await #expect { _ = try await no.models() } throws: { $0.localizedDescription.contains("didn't accept the key") }
        let right = Log(), yes = cloud(.openRouter, right) { r, _ in Self.answer(r, 200, models) }
        #expect(try await yes.models() == ["a/one", "b/two"])
        #expect(right.asked.map { $0.url!.path } == ["/api/v1/key", "/api/v1/models"] && right.asked.allSatisfy { $0.value(forHTTPHeaderField: "Authorization") == "Bearer k" })
        let other = Log()
        _ = try await cloud(.groq, other) { r, _ in Self.answer(r, 200, models) }.models()
        #expect(other.asked.map { $0.url!.path } == ["/openai/v1/models"])
    }
}
