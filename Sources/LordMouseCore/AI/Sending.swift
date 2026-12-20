import Foundation

/// One request to an AI over the internet: how long to wait when it asks for that, and what an answer cost that nobody waited for.
extension Cloud {
    /// The longest wait before it is asked again.
    static let longestWait: Double = 25

    /// How long the service asked to wait: in the header for that, or in words: "Please try again in 10.16s", "in 1m26.4s", "in 350ms".
    static func asksToWait(_ header: String?, _ said: String) -> Double? {
        if let s = header.flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }), s >= 0 { return s }
        guard let r = said.range(of: #"(?i)try again in ((?:\d+(?:\.\d+)?\s?(?:ms|h|m|s)(?![a-z]))+)"#, options: .regularExpression) else { return nil }
        let units = try! NSRegularExpression(pattern: #"(?i)(\d+(?:\.\d+)?)\s?(ms|h|m|s)"#), t = String(said[r])
        return units.matches(in: t, range: NSRange(t.startIndex..., in: t)).reduce(0.0) { sum, m in
            guard let n = Range(m.range(at: 1), in: t).flatMap({ Double(t[$0]) }), let u = Range(m.range(at: 2), in: t) else { return sum }
            return sum + n * (["ms": 0.001, "s": 1, "m": 60, "h": 3600][t[u].lowercased()] ?? 1)
        }
    }
    /// How long to wait before asking again. Nil when it asked for so much that waiting here makes no sense.
    static func wait(_ asked: Double?, attempt: Int) -> Double? {
        guard let asked else { return 1.5 * Double(attempt + 1) }
        return asked > 120 ? nil : min(asked, longestWait) + 0.5
    }

    /// The tokens an answer took, in the words of either kind of service.
    static func used(_ json: [String: Any]) -> Tokens {
        let u = json["usage"] as? [String: Any] ?? [:]
        func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
        if u["prompt_tokens"] == nil { return .init(input: n("input_tokens"), output: n("output_tokens"), cacheRead: n("cache_read_input_tokens"), cacheWrite: n("cache_creation_input_tokens")) }
        let cached = ((u["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? NSNumber)?.intValue ?? 0
        return .init(input: n("prompt_tokens") - cached, output: n("completion_tokens"), cacheRead: cached)
    }

    /// Sends one request beside the task, so that the person can stop the task while the AI is still thinking: it stops waiting at once.
    /// What the AI does with it is paid for all the same, so it is still counted when it comes.
    func fetch(_ r: URLRequest) async throws -> (Data, URLResponse) {
        // One on this Mac costs nothing, and going on for nobody would only keep the Mac busy: it stops with the task.
        guard config.isRemote else { return try await online(r) }
        let hand = Handover(), online = online, count = count, config = config
        Task.detached {
            let got: Swift.Result<(Data, URLResponse), any Error>
            do { got = .success(try await online(r)) } catch { got = .failure(error) }
            guard !hand.give(got), r.httpBody != nil, case .success(let (d, response)) = got, (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0) else { return }
            let t = Self.used((try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:])
            if t != Tokens() { count(config, t) }
        }
        return try await withTaskCancellationHandler { try await withCheckedThrowingContinuation { hand.wait($0) } } onCancel: { hand.leave() }
    }

    /// Between a request and whoever waits for it, who may leave.
    private final class Handover: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: CheckedContinuation<(Data, URLResponse), any Error>?, got: Swift.Result<(Data, URLResponse), any Error>?, left = false
        func wait(_ c: CheckedContinuation<(Data, URLResponse), any Error>) {
            lock.lock()
            if left { lock.unlock(); return c.resume(throwing: CancellationError()) }
            if let got { lock.unlock(); return c.resume(with: got) }
            waiting = c; lock.unlock()
        }
        func leave() {
            lock.lock(); let c = waiting; waiting = nil
            // An answer that is here already is somebody's: they count it.
            if got == nil { left = true }
            lock.unlock()
            c?.resume(throwing: CancellationError())
        }
        /// False when nobody waits for it any more.
        func give(_ r: Swift.Result<(Data, URLResponse), any Error>) -> Bool {
            lock.lock()
            if left { lock.unlock(); return false }
            got = r
            let c = waiting; waiting = nil; lock.unlock()
            c?.resume(with: r)
            return true
        }
    }
}
