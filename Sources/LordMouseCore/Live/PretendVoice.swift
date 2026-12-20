#if DEBUG
import Foundation
import Network

// For tests: a voice AI and a chat AI that are only small servers on this Mac, and a room without a microphone or speakers. Nothing here
// reaches the internet, listens or makes a sound. Release builds don't have it.

extension Live {
    /// What the pretend AI does each time it answers.
    public struct PretendAnswer: @unchecked Sendable {
        var ms: Int, words: String, calls: [Cloud.Call]
        public static func says(_ words: String, ms: Int = 300) -> Self { .init(ms: ms, words: words, calls: []) }
        public static func does(_ id: String, _ name: String, _ input: [String: Any] = [:]) -> Self { .init(ms: 0, words: "", calls: [.init(id: id, name: name, input: input)]) }
    }

    /// A step an AI asks for, given to a `Seat` without a voice AI, and what the AI is told then.
    public static func pretendCall(_ name: String, _ input: [String: Any] = [:]) -> Cloud.Call { .init(id: "pretend", name: name, input: input) }
    public static func told(_ s: Stepped) -> (text: String, screen: String) { (s.text, s.screen ?? "") }

    /// A server that is no voice AI: it answers every caller with these words and hangs up.
    public static func pretendAnswer(_ answer: String, slow: Double = 0, _ called: @escaping @Sendable () -> Void = {}) throws -> (stop: () -> Void, port: UInt16) {
        let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let l = try NWListener(using: p), up = DispatchSemaphore(value: 0), q = DispatchQueue(label: "pretend answer")
        l.stateUpdateHandler = { if case .ready = $0 { up.signal() } }
        l.newConnectionHandler = { c in
            called()
            c.start(queue: q)
            c.receive(minimumIncompleteLength: 1, maximumLength: 9999) { _, _, _, _ in q.asyncAfter(deadline: .now() + slow) { c.send(content: Data(answer.utf8), isComplete: true, completion: .contentProcessed { _ in }) } }
        }
        l.start(queue: q)
        _ = up.wait(timeout: .now() + 5)
        return ({ l.cancel() }, l.port?.rawValue ?? 0)
    }

    /// A chat AI for a whole task, in the way of OpenAI's: `script` gets how often it was asked before and what it was just told, and says the one step it takes.
    public final class PretendChat: @unchecked Sendable {
        public typealias Step = (name: String, input: [String: Any])
        private let lock = NSLock(), queue = DispatchQueue(label: "pretend chat"), script: @Sendable (Int, String) -> Step
        private var listener: NWListener!, all: [String] = [], seen = 0
        public private(set) var port: UInt16 = 0
        /// What it was told each time, and how many pictures came with it.
        public var told: [String] { lock.withLock { all } }
        public var pictures: Int { lock.withLock { seen } }

        public init(_ script: @escaping @Sendable (Int, String) -> Step) throws {
            self.script = script
            let p = NWParameters.tcp; p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: p)
            let up = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { up.signal() } }
            listener.newConnectionHandler = { [weak self] c in guard let self else { c.cancel(); return }; c.start(queue: queue); read(c, Data()) }
            listener.start(queue: queue)
            _ = up.wait(timeout: .now() + 5)
            port = listener.port?.rawValue ?? 0
        }
        public func stop() { listener.cancel() }
        /// The number a thing has in the look it was given.
        public static func number(_ name: String, in look: String) -> Int? { look.firstMatch(of: try! Regex(#"\[(\d+)\] \w+ ""# + NSRegularExpression.escapedPattern(for: name) + "\"", as: (Substring, Substring).self)).flatMap { Int($0.1) } }

        /// A request with a screen in it comes in many pieces.
        private func read(_ c: NWConnection, _ so: Data) {
            c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] d, _, done, e in
                guard let self else { return }
                let all = so + (d ?? Data())
                if let end = all.range(of: Data("\r\n\r\n".utf8)) {
                    let head = String(decoding: all[..<end.lowerBound], as: UTF8.self).lowercased(), body = all[end.upperBound...]
                    let size = head.components(separatedBy: "\r\n").first { $0.hasPrefix("content-length:") }.flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
                    if body.count >= size { answer(c, head.hasPrefix("post /v1/chat/completions "), Data(body)); return }
                }
                if done || e != nil { c.cancel() } else { read(c, all) }
            }
        }
        private func answer(_ c: NWConnection, _ chat: Bool, _ body: Data) {
            let messages = ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any])?["messages"] as? [[String: Any]] ?? []
            var status = "404 Not Found", reply: [String: Any] = [:]
            if chat {
                // All that came since its own last words: what its step came to, and the new look.
                let new = messages.suffix(from: (messages.lastIndex { $0["role"] as? String == "assistant" } ?? -1) + 1).filter { $0["role"] as? String != "system" }, parts = new.flatMap { $0["content"] as? [[String: Any]] ?? [["text": $0["content"] ?? ""]] }
                let words = parts.compactMap { $0["text"] as? String }.joined(separator: "\n"), n = lock.withLock { all.append(words); seen += parts.count { $0["image_url"] != nil }; return all.count - 1 }
                let step = script(n, words), input = String(decoding: (try? JSONSerialization.data(withJSONObject: step.input)) ?? Data("{}".utf8), as: UTF8.self)
                status = "200 OK"
                reply = ["choices": [["finish_reason": "tool_calls", "message": ["role": "assistant", "content": "", "tool_calls": [["id": "call\(n)", "type": "function", "function": ["name": step.name, "arguments": input]]]] as [String: Any]] as [String: Any]],
                         "usage": ["prompt_tokens": 100, "completion_tokens": 10]]
            }
            let d = (try? JSONSerialization.data(withJSONObject: reply)) ?? Data()
            c.send(content: Data("HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(d.count)\r\nConnection: close\r\n\r\n".utf8) + d, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
        }
    }

    /// Hears like the real one: sound that rises is somebody speaking, and a pause ends it.
    public final class PretendServer: @unchecked Sendable {
        private let queue = DispatchQueue(label: "pretend voice server"), lock = NSLock()
        private var listener: NWListener!, line: NWConnection?
        private var turns: [(String, PretendAnswer)], more: [PretendAnswer]
        private var log: [(at: Date, message: [String: Any])] = [], heads: [(name: String, value: String)] = []
        private var speaking: String?, answer: PretendAnswer?, calm = 0, pieces = 0, answers = 0
        public private(set) var port: UInt16 = 0
        /// Says it is ready when it is told how to talk. A test can keep it quiet.
        private let ready: Bool

        /// `turns`: what each piece of speech is written down as, and the answer to it. `more`: the answers LordMouse asks for.
        public init(_ turns: [(String, PretendAnswer)] = [], more: [PretendAnswer] = [], ready: Bool = true) throws {
            self.turns = turns; self.more = more; self.ready = ready
            let ws = NWProtocolWebSocket.Options()
            ws.autoReplyPing = true
            ws.setClientRequestHandler(queue) { [weak self] _, h in
                if let self { lock.lock(); heads = h.map { ($0.name, $0.value) }; lock.unlock() }
                return .init(status: .accept, subprotocol: nil)
            }
            let p = NWParameters.tcp
            p.defaultProtocolStack.applicationProtocols.insert(ws, at: 0)
            p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: p)
            let up = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { s in if case .ready = s { up.signal() } }
            listener.newConnectionHandler = { [weak self] c in
                guard let self else { c.cancel(); return }
                line = c
                c.stateUpdateHandler = { [weak self] s in switch s { case .failed, .cancelled: self?.note(["type": "hung up"]); default: break } }
                c.start(queue: queue)
                read(c)
            }
            listener.start(queue: queue)
            _ = up.wait(timeout: .now() + 5)
            port = listener.port?.rawValue ?? 0
        }
        public func stop() { queue.async { [self] in line?.cancel(); listener.cancel() } }
        /// The line goes dead.
        public func hangUp() { queue.async { [self] in line?.forceCancel() } }
        /// The person says something else next.
        public func then(_ words: String, _ a: PretendAnswer) { queue.async { [self] in turns.append((words, a)) } }
        public func then(_ a: PretendAnswer) { queue.async { [self] in more.append(a) } }

        private func note(_ m: [String: Any]) { lock.lock(); log.append((Date(), m)); lock.unlock() }
        /// What it was sent, but for the sound and the setup.
        public var sent: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return log.map(\.message).filter { !["input_audio_buffer.append", "session.update"].contains($0["type"] as? String) } }
        public var everything: [[String: Any]] { lock.lock(); defer { lock.unlock() }; return log.map(\.message) }
        public func header(_ name: String) -> String? { lock.lock(); defer { lock.unlock() }; return heads.first { $0.name.lowercased() == name.lowercased() }?.value }
        /// How many pieces of sound came in after `from`.
        public func sounds(since from: Date = .distantPast) -> Int { lock.lock(); defer { lock.unlock() }; return log.count { $0.at > from && $0.message["type"] as? String == "input_audio_buffer.append" } }

        public func send(_ v: [String: Any]) {
            guard let line, let d = try? JSONSerialization.data(withJSONObject: v) else { return }
            line.send(content: d, contentContext: .init(identifier: "text", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)]), completion: .idempotent)
        }
        private func read(_ c: NWConnection) {
            c.receiveMessage { [weak self] d, _, _, e in
                guard let self else { return }
                if let d, let v = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] { note(v); got(v) }
                if e != nil || (d == nil) { note(["type": "hung up"]); c.cancel(); return }
                read(c)
            }
        }
        private func got(_ v: [String: Any]) {
            switch v["type"] as? String {
            case "session.update": if ready { send(["type": "session.updated"]) }
            case "response.create": if !more.isEmpty { give(more.removeFirst()) }
            case "input_audio_buffer.append":
                let pcm = Live.samples(Data(base64Encoded: v["audio"] as? String ?? "") ?? Data()), loud = Live.loud(pcm) > 0.02
                if loud, speaking == nil {
                    guard !turns.isEmpty else { return }
                    let t = turns.removeFirst()
                    pieces += 1; speaking = t.0; answer = t.1
                    send(["type": "input_audio_buffer.speech_started", "item_id": "in\(pieces)", "audio_start_ms": 0])
                }
                calm = loud ? 0 : calm + pcm.count
                if calm > Live.rate * 3 / 10, let words = speaking {
                    speaking = nil
                    send(["type": "input_audio_buffer.speech_stopped", "item_id": "in\(pieces)"])
                    send(["type": "conversation.item.input_audio_transcription.completed", "item_id": "in\(pieces)", "transcript": words, "usage": ["type": "duration", "seconds": 1] as [String: Any]])
                    if let a = answer { answer = nil; give(a) }
                }
            default: break
            }
        }
        private func give(_ a: PretendAnswer) {
            answers += 1
            let id = "r\(answers)"
            send(["type": "response.created", "response": ["id": id]])
            send(["type": "response.output_audio_transcript.delta", "response_id": id, "delta": a.words])
            let sound = Live.tone(ms: a.ms, level: 0.3)
            for at in stride(from: 0, to: sound.count, by: Live.rate / 5) {
                send(["type": "response.output_audio.delta", "response_id": id, "item_id": "out\(answers)", "content_index": 0, "delta": Live.bytes(Array(sound[at..<min(at + Live.rate / 5, sound.count)])).base64EncodedString()])
            }
            let calls: [[String: Any]] = a.calls.map { ["type": "function_call", "call_id": $0.id, "name": $0.name, "arguments": String(decoding: (try? JSONSerialization.data(withJSONObject: $0.input)) ?? Data("{}".utf8), as: UTF8.self)] }
            send(["type": "response.done", "response": ["id": id, "status": "completed", "output": calls,
                "usage": ["total_tokens": 1000, "input_tokens": 900, "output_tokens": 100, "input_token_details": ["text_tokens": 900], "output_token_details": ["audio_tokens": 100]] as [String: Any]] as [String: Any]])
        }
    }

    static func tone(ms: Int, level: Double) -> [Int16] { (0..<rate * ms / 1000).map { Int16(sin(Double($0) * 330 * 2 * .pi / Double(rate)) * level * 32767) } }

    /// A room where a test speaks and hears: what is put in is heard at the speed it was said, with silence around it, and
    /// what is played goes to memory at the speed of real speakers.
    public final class PretendRoom: Room, @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: [Int16] = [], opened: Double?, given = 0
        private var kept: [Int16] = [], start: Double?, length = 0
        private(set) var isDeaf = false, isClosed = false
        /// How much of what the speakers play comes back into the microphone, at the very moment it is played.
        public var echo = 0.0
        private var echoed = 0
        /// What goes wrong when it opens.
        var broken: Why?
        public init() {}

        /// The person speaks for a moment.
        public func speak(ms: Int = 500, level: Double = 0.2) { hear(Live.tone(ms: ms, level: level)) }
        func hear(_ pcm: [Int16]) { lock.lock(); waiting += pcm; lock.unlock() }
        /// Everything that was played.
        var heard: [Int16] { lock.lock(); defer { lock.unlock() }; return kept }
        /// Whether the microphone is on.
        public var isListening: Bool { lock.lock(); defer { lock.unlock() }; return opened != nil && !isDeaf && !isClosed }

        func open() throws(Why) { if let broken { throw broken }; lock.lock(); opened = Live.clock(); lock.unlock() }
        func take() -> [Int16] {
            lock.lock(); defer { lock.unlock() }
            guard let opened else { return [] }
            let due = Int((Live.clock() - opened) * Double(rate)) - given
            if due <= 0 { return [] }
            given += due
            let said = Array(waiting.prefix(due))
            waiting.removeFirst(said.count)
            var out = said + Array(repeating: 0, count: due - said.count)
            let now = so, first = kept.count - length, new = min(now - echoed, due)
            if echo > 0, new > 0 { for i in 0..<new { out[due - new + i] = Int16(clamping: Int(out[due - new + i]) + Int(Double(kept[first + now - new + i]) * echo)) } }
            echoed = now
            return out
        }
        func deaf() { lock.lock(); isDeaf = true; lock.unlock() }
        func play(_ pcm: [Int16]) {
            lock.lock(); defer { lock.unlock() }
            // After a gap it goes on from now.
            if so >= length { start = Live.clock() - Double(length) / Double(rate) }
            length += pcm.count; kept += pcm
        }
        private var so: Int { start.map { min(Int((Live.clock() - $0) * Double(rate)), length) } ?? 0 }
        var played: Int { lock.lock(); defer { lock.unlock() }; return so }
        func quiet() { lock.lock(); start = nil; length = 0; echoed = 0; lock.unlock() }
        func close() { lock.lock(); isClosed = true; lock.unlock() }
    }
}
#endif
