import Foundation

extension Live {
    /// Why the connection failed: what the server answered instead, or nothing at all.
    enum Trouble: Equatable, Sendable { case status(Int), offline }

    /// What the AI is told at the start.
    struct Setup: @unchecked Sendable { var model: String, voice: String, language = "", rules: String, tools: [Cloud.Tool] = [] }

    /// What a company's messages come down to. Another company is another file like this one.
    protocol Company: Sendable {
        func address(_ model: String) -> URL
        /// The header that carries the key.
        func header(_ key: String) -> (name: String, value: String)
        /// Why it didn't let LordMouse in.
        func refused(_ t: Trouble) -> Why
        /// Dollars for a minute of the person's voice, and of the AI's.
        func minute(_ model: String) -> (person: Double, ai: Double)
        /// Dollars for having an answer begun, before a word of it is said.
        func answer(_ model: String) -> Double
        func write(_ ask: Ask, _ s: Setup) -> String
        func read(_ text: String, _ s: Setup) -> [Event]
    }

    /// OpenAI's Realtime API: its address, its messages and its prices, as they were on 24 December 2026
    /// (developers.openai.com/api/docs/guides/realtime). Nothing outside this file knows them.
    struct OpenAIVoice: Company {
        /// Dollars for a million tokens.
        private struct Price { var textIn, textKept, textOut, soundIn, soundKept, soundOut, pictureIn, pictureKept: Double }
        private static let full = Price(textIn: 4, textKept: 0.4, textOut: 24, soundIn: 32, soundKept: 0.4, soundOut: 64, pictureIn: 5, pictureKept: 0.5)
        private static let mini = Price(textIn: 0.6, textKept: 0.06, textOut: 2.4, soundIn: 10, soundKept: 0.3, soundOut: 20, pictureIn: 0.8, pictureKept: 0.08)
        private static func price(_ model: String) -> Price { model.contains("mini") ? mini : full }

        /// Writes down what the person says, so "stop" is understood on this Mac as well. Dollars a minute.
        private static let writer = (model: "gpt-transcribe", minute: 0.0045)

        func address(_ model: String) -> URL {
            var c = URLComponents(); c.scheme = "wss"; c.host = "api.openai.com"; c.path = "/v1/realtime"
            c.queryItems = [URLQueryItem(name: "model", value: model)]
            return c.url!
        }
        func header(_ key: String) -> (name: String, value: String) { ("Authorization", "Bearer " + key) }
        func refused(_ t: Trouble) -> Why {
            switch t {
            case .status(401): .key
            case .status(403): .barred
            case .status(402): .credit
            case .status(400), .status(404): .model
            // The reason is in the answer's text, which macOS doesn't hand over for a conversation that never opened.
            case .status(429): .turnedAway
            case .status: .company
            case .offline: .offline
            }
        }
        /// Ten tokens are a second of the person's voice, and twenty a second of the AI's.
        func minute(_ model: String) -> (person: Double, ai: Double) {
            let p = Self.price(model)
            return (600 * p.soundIn / 1e6 + Self.writer.minute, 1200 * p.soundOut / 1e6)
        }
        /// The rules and the tools are about 5,000 tokens.
        func answer(_ model: String) -> Double { 5_000 * Self.price(model).textIn / 1e6 }

        /// What an answer cost. The tokens it had read before are counted among those it read, at a lower price.
        private static func cost(_ usage: [String: Any], _ p: Price) -> Spent {
            func n(_ d: [String: Any]?, _ k: String) -> Double { (d?[k] as? NSNumber)?.doubleValue ?? 0 }
            let details = usage["input_token_details"] as? [String: Any], kept = details?["cached_tokens_details"] as? [String: Any], out = usage["output_token_details"] as? [String: Any]
            func of(_ kind: String, _ new: Double, _ old: Double) -> Double {
                let all = n(details, kind + "_tokens"), had = min(n(kept, kind + "_tokens"), all)
                return (all - had) * new + had * old
            }
            // Without the details, everything counts as the dearest kind.
            let read = details == nil ? n(usage, "input_tokens") * p.soundIn : of("text", p.textIn, p.textKept) + of("audio", p.soundIn, p.soundKept) + of("image", p.pictureIn, p.pictureKept)
            let wrote = out == nil ? n(usage, "output_tokens") * p.soundOut : n(out, "text_tokens") * p.textOut + n(out, "audio_tokens") * p.soundOut
            return Spent(tokens: Int(n(usage, "total_tokens")) > 0 ? Int(n(usage, "total_tokens")) : Int(n(usage, "input_tokens") + n(usage, "output_tokens")), dollars: (read + wrote) / 1e6)
        }

        /// What an error means for the conversation, by its code. Nil: it can go on. The words of the error itself are
        /// never shown or kept: they can hold a part of the key.
        private static func fatal(_ code: String) -> Why? {
            switch code {
            case "invalid_api_key", "invalid_authentication", "account_deactivated": .key
            case "insufficient_quota", "credit_balance_exhausted", "billing_not_active": .credit
            case "organization_spend_limit_exceeded", "project_spend_limit_exceeded", "api_key_spend_limit_exceeded", "organization_usage_limit_exceeded", "billing_hard_limit_reached": .limit
            case "unsupported_country_region_territory": .country
            case "rate_limit_exceeded": .busy
            case "model_not_found": .model
            case "session_expired": .long
            default: nil
            }
        }
        /// The code says it exactly. Without one LordMouse knows, the kind of error may.
        private static func fatal(_ error: [String: Any]?) -> Why? { fatal(error?["code"] as? String ?? "") ?? fatal(error?["type"] as? String ?? "") }

        private static func json(_ o: [String: Any]) -> String { (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}" }
        private static func message(_ role: String, _ parts: [[String: Any]], id: String? = nil) -> String {
            var item: [String: Any] = ["type": "message", "role": role, "content": parts]
            if let id { item["id"] = id }
            return json(["type": "conversation.item.create", "item": item])
        }
        private static func words(_ text: String) -> [String: Any] { ["type": "input_text", "text": text] }

        func write(_ ask: Ask, _ s: Setup) -> String {
            let format: [String: Any] = ["type": "audio/pcm", "rate": Live.rate]
            switch ask {
            case .setup:
                var writer: [String: Any] = ["model": Self.writer.model]
                if !s.language.isEmpty { writer["languages"] = [s.language] }
                return Self.json(["type": "session.update", "session": [
                    "type": "realtime", "output_modalities": ["audio"], "instructions": s.rules, "max_output_tokens": 2000,
                    "reasoning": ["effort": "low"], "parallel_tool_calls": false, "tool_choice": "auto",
                    "tools": s.tools.map { ["type": "function", "name": $0.name, "description": $0.description, "parameters": $0.schema] as [String: Any] },
                    // Long talks forget their beginning, so the price of an answer doesn't climb without end.
                    "truncation": ["type": "retention_ratio", "retention_ratio": 0.7, "token_limits": ["post_instructions": 24_000]] as [String: Any],
                    "audio": [
                        "input": ["format": format, "noise_reduction": ["type": "far_field"], "transcription": writer,
                                  "turn_detection": ["type": "server_vad", "threshold": 0.5, "prefix_padding_ms": 300, "silence_duration_ms": 600, "create_response": true, "interrupt_response": true] as [String: Any]] as [String: Any],
                        "output": ["format": format, "voice": s.voice] as [String: Any]]] as [String: Any]])
            case .sound(let pcm): return Self.json(["type": "input_audio_buffer.append", "audio": Live.bytes(pcm).base64EncodedString()])
            case .reply(talk: false): return Self.json(["type": "response.create"])
            case .reply(talk: true): return Self.json(["type": "response.create", "response": ["tool_choice": "none"]])
            case .result(let call, let text): return Self.json(["type": "conversation.item.create", "item": ["type": "function_call_output", "call_id": call, "output": text]])
            case .screen(let item, let text, let pictures):
                return Self.message("user", [Self.words(text)] + pictures.map { ["type": "input_image", "image_url": "data:image/jpeg;base64," + $0.base64EncodedString()] }, id: item)
            case .tell(let text): return Self.message("system", [Self.words(text)])
            case .forget(let item): return Self.json(["type": "conversation.item.delete", "item_id": item])
            case .cancel: return Self.json(["type": "response.cancel"])
            case .heard(let item, let ms): return Self.json(["type": "conversation.item.truncate", "item_id": item, "content_index": 0, "audio_end_ms": ms])
            }
        }

        private static func call(_ v: [String: Any]) -> Cloud.Call? {
            guard v["type"] as? String == "function_call", let id = v["call_id"] as? String, let name = v["name"] as? String else { return nil }
            let input = (v["arguments"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
            return Cloud.Call(id: id, name: name, input: input ?? [:])
        }

        func read(_ text: String, _ s: Setup) -> [Event] {
            guard let v = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any] else { return [] }
            func str(_ k: String) -> String { v[k] as? String ?? "" }
            let item = str("item_id")
            switch str("type") {
            case "session.updated": return [.ready]
            case "response.created": return [.began((v["response"] as? [String: Any])?["id"] as? String ?? "")]
            case "response.output_audio.delta": return Data(base64Encoded: str("delta")).map { [.sound(reply: str("response_id"), item: item, pcm: Live.samples($0))] } ?? []
            case "response.output_audio_transcript.delta": return [.words(str("delta"))]
            case "input_audio_buffer.speech_started": return [.personStarts(item)]
            case "input_audio_buffer.speech_stopped": return [.personStops]
            case "conversation.item.input_audio_transcription.completed":
                let u = v["usage"] as? [String: Any] ?? [:], n = { (k: String) in (u[k] as? NSNumber)?.doubleValue ?? 0 }
                // By the second, or in tokens: ten of them are a second of sound.
                let seconds = u["type"] as? String == "duration" ? n("seconds") : n("input_tokens") / 10
                let heard = Event.heard(item: item, text: str("transcript"))
                return seconds > 0 ? [.spent(Spent(tokens: n("total_tokens") > 0 ? Int(n("total_tokens")) : Int(seconds * 10), dollars: seconds / 60 * Self.writer.minute)), heard] : [heard]
            // It couldn't be written down. What was said is unknown then, and lets nothing go ahead.
            case "conversation.item.input_audio_transcription.failed": return [.heard(item: item, text: "")]
            case "response.done":
                let r = v["response"] as? [String: Any] ?? [:]
                let error = (r["status_details"] as? [String: Any])?["error"] as? [String: Any]
                let how: How = switch r["status"] as? String { case "completed": .whole; case "cancelled": .cut; default: .failed(Self.fatal(error)) }
                return [.ended(reply: r["id"] as? String ?? "", calls: (r["output"] as? [[String: Any]] ?? []).compactMap(Self.call), how: how, spent: Self.cost(r["usage"] as? [String: Any] ?? [:], Self.price(s.model)))]
            case "error":
                let e = v["error"] as? [String: Any]
                if e?["code"] as? String == "conversation_already_has_active_response" { return [.alreadyAnswering] }
                return Self.fatal(e).map { [.over($0)] } ?? []
            default: return []
            }
        }
    }

    /// 16-bit samples as the bytes that travel, the small end first, and back.
    static func bytes(_ pcm: [Int16]) -> Data { pcm.map(\.littleEndian).withUnsafeBytes { Data($0) } }
    static func samples(_ d: Data) -> [Int16] { stride(from: 0, to: d.count - 1, by: 2).map { Int16(bitPattern: UInt16(d[d.startIndex + $0]) | UInt16(d[d.startIndex + $0 + 1]) << 8) } }
}
