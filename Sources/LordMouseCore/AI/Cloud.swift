import Foundation

/// The only code in LordMouse that uses the network.
/// It runs only after the person picks a cloud AI in Settings, and only while they are asking for something.
/// It sends the request, the names and text in the app in front, and a picture of its window if they allowed that.
public final class Cloud: @unchecked Sendable {
    public enum Provider: String, CaseIterable, Sendable {
        case onDevice, claude, openAI, gemini, xAI, mistral, deepSeek, groq, openRouter, vercel, ollama, lmStudio, custom

        public var title: String {
            switch self {
            case .onDevice: "On this Mac (Apple Intelligence)"
            case .claude: "Claude (Anthropic)"
            case .openAI: "OpenAI"
            case .gemini: "Gemini (Google)"
            case .xAI: "Grok (xAI)"
            case .mistral: "Mistral"
            case .deepSeek: "DeepSeek"
            case .groq: "Groq"
            case .openRouter: "OpenRouter"
            case .vercel: "Vercel AI Gateway"
            case .ollama: "Ollama on this Mac"
            case .lmStudio: "LM Studio on this Mac"
            case .custom: "Another server (OpenAI-compatible)"
            }
        }
        public var short: String {
            switch self {
            case .onDevice: "Apple Intelligence"
            case .claude: "Claude"
            case .openAI: "OpenAI"
            case .gemini: "Gemini"
            case .xAI: "Grok"
            case .mistral: "Mistral"
            case .deepSeek: "DeepSeek"
            case .groq: "Groq"
            case .openRouter: "OpenRouter"
            case .vercel: "Vercel AI Gateway"
            case .ollama: "Ollama"
            case .lmStudio: "LM Studio"
            case .custom: "your server"
            }
        }
        public var defaultURL: String {
            switch self {
            case .onDevice, .custom: ""
            case .claude: "https://api.anthropic.com/v1"
            case .openAI: "https://api.openai.com/v1"
            case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
            case .xAI: "https://api.x.ai/v1"
            case .mistral: "https://api.mistral.ai/v1"
            case .deepSeek: "https://api.deepseek.com/v1"
            case .groq: "https://api.groq.com/openai/v1"
            case .openRouter: "https://openrouter.ai/api/v1"
            case .vercel: "https://ai-gateway.vercel.sh/v1"
            case .ollama: "http://127.0.0.1:11434/v1"
            case .lmStudio: "http://127.0.0.1:1234/v1"
            }
        }
        /// Empty means "pick one after checking the key", because the list changes often.
        public var defaultModel: String { self == .claude ? "claude-opus-5-5" : "" }
        public var needsKey: Bool { ![.onDevice, .ollama, .lmStudio, .custom].contains(self) }
        /// Leaves this Mac. Ollama, LM Studio and Apple Intelligence don't.
        public var isRemote: Bool { ![.onDevice, .ollama, .lmStudio].contains(self) }
        /// Who gets the data, for the menu bar: "Anthropic", "your server".
        public var company: String {
            switch self {
            case .claude: "Anthropic"
            case .gemini: "Google"
            case .xAI: "xAI"
            case .vercel: "Vercel"
            default: short
            }
        }
        public var keyPage: URL? {
            switch self {
            case .claude: URL(string: "https://platform.claude.com")
            case .openAI: URL(string: "https://platform.openai.com/api-keys")
            case .gemini: URL(string: "https://aistudio.google.com/apikey")
            case .xAI: URL(string: "https://console.x.ai")
            case .mistral: URL(string: "https://console.mistral.ai/api-keys")
            case .deepSeek: URL(string: "https://platform.deepseek.com/api_keys")
            case .groq: URL(string: "https://console.groq.com/keys")
            case .openRouter: URL(string: "https://openrouter.ai/settings/keys")
            case .vercel: URL(string: "https://vercel.com/docs/ai-gateway")
            case .ollama: URL(string: "https://ollama.com")
            case .lmStudio: URL(string: "https://lmstudio.ai")
            default: nil
            }
        }
    }

    /// How hard the AI thinks before each step. Quick keeps a waiting person waiting least.
    public enum Effort: String, CaseIterable, Sendable {
        case low, medium, high
        public var title: String { switch self { case .low: "Quick"; case .medium: "Balanced"; case .high: "Thorough" } }
    }

    /// Tokens one reply used, for the cost report and the monthly limit.
    public struct Tokens: Sendable, Equatable {
        public var input = 0, output = 0, cacheRead = 0, cacheWrite = 0
        public init(input: Int = 0, output: Int = 0, cacheRead: Int = 0, cacheWrite: Int = 0) { self.input = input; self.output = output; self.cacheRead = cacheRead; self.cacheWrite = cacheWrite }
        static func + (a: Tokens, b: Tokens) -> Tokens { .init(input: a.input + b.input, output: a.output + b.output, cacheRead: a.cacheRead + b.cacheRead, cacheWrite: a.cacheWrite + b.cacheWrite) }
    }

    /// Told when a request starts (with who it goes to) and ends (nil), so the menu bar can show it.
    nonisolated(unsafe) public static var activity: (@Sendable (Provider?) -> Void)?

    public struct Config: Sendable {
        public var provider: Provider, model: String, baseURL: String, key: String, effort: Effort
        public init(provider: Provider, model: String, baseURL: String = "", key: String = "", effort: Effort = .low) {
            self.provider = provider; self.model = model; self.key = key; self.effort = effort
            self.baseURL = baseURL.isEmpty ? provider.defaultURL : baseURL
        }
    }

    /// A tool the AI may call, described once for every provider.
    public struct Tool: @unchecked Sendable {
        public let name: String, description: String, properties: [String: Any], required: [String]
        public init(_ name: String, _ description: String, _ properties: [String: Any] = [:], required: [String] = []) {
            self.name = name; self.description = description; self.properties = properties; self.required = required
        }
        var schema: [String: Any] { ["type": "object", "properties": properties, "required": required] }
    }
    public struct Call: @unchecked Sendable {
        public let id: String, name: String, input: [String: Any]
        public func string(_ k: String) -> String? { input[k] as? String }
        public func int(_ k: String) -> Int? { (input[k] as? NSNumber)?.intValue ?? (input[k] as? String).flatMap { Int($0) } }
        public func bool(_ k: String) -> Bool { (input[k] as? NSNumber)?.boolValue ?? ((input[k] as? String) == "true") }
    }
    public struct Reply: Sendable { public var text = "", calls: [Call] = [], refused = false, cutOff = false, tokens = Tokens() }
    public struct Result: Sendable {
        public let id: String, text: String, error: Bool
        public init(id: String, text: String, error: Bool = false) { self.id = id; self.text = text; self.error = error }
    }

    /// One conversation, kept exactly as sent and received: some models check that earlier turns are unchanged.
    public struct Conversation: @unchecked Sendable {
        let system: String, tools: [Tool]
        var messages: [[String: Any]] = []
        public var turns: Int { messages.count }
    }

    public enum Problem: LocalizedError {
        case http(String), offline(String), garbled(String)
        public var errorDescription: String? { switch self { case .http(let s), .offline(let s), .garbled(let s): s } }
    }

    public let config: Config
    private let session: URLSession

    public init(_ config: Config) {
        self.config = config
        let c = URLSessionConfiguration.ephemeral          // no cookies, no cache on disk
        c.timeoutIntervalForRequest = 90
        session = URLSession(configuration: c)
    }

    var anthropic: Bool { config.provider == .claude }

    public func conversation(system: String, tools: [Tool]) -> Conversation { Conversation(system: system, tools: tools) }

    /// Adds what the person asked, with what is on screen.
    public func ask(_ c: inout Conversation, _ text: String, jpeg: Data? = nil) {
        c.messages.append(["role": "user", "content": userContent(text, jpeg)])
    }

    /// Answers every tool call of the last turn, then adds a fresh look at the screen.
    public func answer(_ c: inout Conversation, _ results: [Result], then text: String, jpeg: Data? = nil) {
        if anthropic {
            var blocks: [[String: Any]] = results.map { ["type": "tool_result", "tool_use_id": $0.id, "content": $0.text, "is_error": $0.error] }
            blocks += userContent(text, jpeg)
            c.messages.append(["role": "user", "content": blocks])
        } else {
            for r in results { c.messages.append(["role": "tool", "tool_call_id": r.id, "content": r.error ? "Error: " + r.text : r.text]) }
            c.messages.append(["role": "user", "content": userContent(text, jpeg)])
        }
    }

    private func userContent(_ text: String, _ jpeg: Data?) -> [[String: Any]] {
        var out: [[String: Any]] = [["type": "text", "text": text]]
        if let jpeg {
            let b64 = jpeg.base64EncodedString()
            out.append(anthropic ? ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]]
                                 : ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + b64]])
        }
        return out
    }

    /// Sends the conversation and adds the AI's reply to it.
    public func send(_ c: inout Conversation) async throws -> Reply {
        anthropic ? try await sendAnthropic(&c) : try await sendOpenAI(&c)
    }

    // MARK: Claude (Messages API)

    /// Models that take `effort`, and those that can hand a declined request to another model.
    static func takesEffort(_ m: String) -> Bool { m.range(of: #"^claude-(opus|sonnet|haiku|fable|mythos)-5"#, options: .regularExpression) != nil }
    static func hasFallbacks(_ m: String) -> Bool { m.range(of: #"^claude-(opus-5|sonnet-5-5|fable-5)"#, options: .regularExpression) != nil }

    func anthropicBody(_ c: Conversation) -> [String: Any] {
        var b: [String: Any] = [
            "model": config.model,
            "max_tokens": 16000,
            "system": [["type": "text", "text": c.system]],
            "messages": c.messages,
            "cache_control": ["type": "ephemeral"],          // the rules, tools and earlier turns repeat every step
        ]
        if !c.tools.isEmpty { b["tools"] = c.tools.map { ["name": $0.name, "description": $0.description, "input_schema": $0.schema] } }
        if Self.takesEffort(config.model) { b["output_config"] = ["effort": config.effort.rawValue] }
        if Self.hasFallbacks(config.model) { b["fallbacks"] = "default" }
        return b
    }

    private func sendAnthropic(_ c: inout Conversation) async throws -> Reply {
        let json = try await post("messages", anthropicBody(c), beta: Self.hasFallbacks(config.model) ? "server-side-fallback-2026-07-01" : nil)
        guard let content = json["content"] as? [[String: Any]] else { throw Problem.garbled("\(config.provider.short) sent an answer LordMouse couldn't read.") }
        c.messages.append(["role": "assistant", "content": content])
        var r = Reply()
        for b in content {
            switch b["type"] as? String {
            case "text": r.text += (r.text.isEmpty ? "" : "\n") + ((b["text"] as? String) ?? "")
            case "tool_use": r.calls.append(Call(id: (b["id"] as? String) ?? UUID().uuidString, name: (b["name"] as? String) ?? "", input: (b["input"] as? [String: Any]) ?? [:]))
            default: break                                      // thinking and fallback blocks stay in the conversation as they are
            }
        }
        if let u = json["usage"] as? [String: Any] {
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            r.tokens = .init(input: n("input_tokens"), output: n("output_tokens"), cacheRead: n("cache_read_input_tokens"), cacheWrite: n("cache_creation_input_tokens"))
        }
        let stop = json["stop_reason"] as? String
        r.refused = stop == "refusal"
        r.cutOff = stop == "max_tokens"
        return r
    }

    // MARK: OpenAI-compatible (OpenAI, Gemini, OpenRouter, Ollama, others)

    func openAIBody(_ c: Conversation) -> [String: Any] {
        var b: [String: Any] = [
            "model": config.model,
            "messages": [["role": "system", "content": c.system]] + c.messages,
        ]
        if !c.tools.isEmpty {
            b["tools"] = c.tools.map { ["type": "function", "function": ["name": $0.name, "description": $0.description, "parameters": $0.schema]] }
            b["tool_choice"] = "auto"
        }
        if config.provider == .openAI, Self.reasons(config.model) { b["reasoning_effort"] = config.effort.rawValue }
        return b
    }

    /// OpenAI models that take reasoning_effort.
    static func reasons(_ m: String) -> Bool { m.range(of: #"^(o[1-9]|gpt-5)"#, options: .regularExpression) != nil }

    private func sendOpenAI(_ c: inout Conversation) async throws -> Reply {
        let json = try await post("chat/completions", openAIBody(c))
        guard let choice = (json["choices"] as? [[String: Any]])?.first, let m = choice["message"] as? [String: Any] else {
            throw Problem.garbled("\(config.provider.short) sent an answer LordMouse couldn't read.")
        }
        let calls = (m["tool_calls"] as? [[String: Any]]) ?? []
        var keep: [String: Any] = ["role": "assistant", "content": (m["content"] as? String) ?? NSNull()]
        if !calls.isEmpty { keep["tool_calls"] = calls }
        c.messages.append(keep)
        var r = Reply(text: (m["content"] as? String) ?? "")
        for t in calls {
            let f = (t["function"] as? [String: Any]) ?? [:]
            var input: [String: Any] = [:]
            if let s = f["arguments"] as? String, let d = s.data(using: .utf8) { input = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any]) ?? [:] }
            else if let d = f["arguments"] as? [String: Any] { input = d }
            r.calls.append(Call(id: (t["id"] as? String) ?? UUID().uuidString, name: (f["name"] as? String) ?? "", input: input))
        }
        if let u = json["usage"] as? [String: Any] {
            func n(_ k: String) -> Int { (u[k] as? NSNumber)?.intValue ?? 0 }
            let cached = ((u["prompt_tokens_details"] as? [String: Any])?["cached_tokens"] as? NSNumber)?.intValue ?? 0
            r.tokens = .init(input: n("prompt_tokens") - cached, output: n("completion_tokens"), cacheRead: cached)
        }
        let stop = choice["finish_reason"] as? String
        r.refused = stop == "content_filter" || (m["refusal"] as? String).map { !$0.isEmpty } == true
        r.cutOff = stop == "length"
        return r
    }

    // MARK: Checking a key

    /// The models this key can use. Also proves the key and address work.
    public func models() async throws -> [String] {
        let json = try await request("models", body: nil)
        let ids = ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        return ids.sorted()
    }

    // MARK: HTTP

    private func post(_ path: String, _ body: [String: Any], beta: String? = nil) async throws -> [String: Any] {
        try await request(path, body: body, beta: beta)
    }

    private func request(_ path: String, body: [String: Any]?, beta: String? = nil) async throws -> [String: Any] {
        let name = config.provider.short
        guard let base = URL(string: config.baseURL.trimmingCharacters(in: .whitespaces)), base.scheme != nil else { throw Problem.http("The address for \(name) isn't valid. Check it in Settings.") }
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = body == nil ? "GET" : "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if anthropic {
            r.setValue(config.key, forHTTPHeaderField: "x-api-key")
            r.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version")
            if let beta { r.setValue(beta, forHTTPHeaderField: "anthropic-beta") }
        } else if !config.key.isEmpty {
            r.setValue("Bearer " + config.key, forHTTPHeaderField: "Authorization")
        }
        if config.provider == .openRouter { r.setValue("LordMouse", forHTTPHeaderField: "X-Title") }
        if let body { r.httpBody = try JSONSerialization.data(withJSONObject: body) }
        Self.activity?(config.provider)
        defer { Self.activity?(nil) }

        for attempt in 0..<3 {
            let data: Data, response: URLResponse
            do { (data, response) = try await session.data(for: r) }
            catch is CancellationError { throw CancellationError() }
            catch let e as URLError where e.code == .cancelled { throw CancellationError() }
            catch {
                if attempt < 2 { try await Task.sleep(for: .seconds(1)); continue }
                throw Problem.offline(config.provider == .ollama ? "Ollama isn't running. Open Ollama, then try again."
                                      : config.provider == .lmStudio ? "LM Studio's server isn't running. Start it in LM Studio's Developer tab, then try again."
                                      : "Couldn't reach \(name). Check the internet connection.")
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(status) { return json }
            let said = Self.message(json) ?? String(data: data.prefix(300), encoding: .utf8) ?? ""
            if [429, 500, 502, 503, 504, 529].contains(status), attempt < 2 {
                let wait = ((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after")).flatMap(Double.init) ?? (1.5 * Double(attempt + 1))
                try await Task.sleep(for: .seconds(min(wait, 8)))
                continue
            }
            throw Problem.http(Self.explain(status, said, name: name, model: config.model))
        }
        throw Problem.offline("Couldn't reach \(name).")
    }

    static func message(_ json: [String: Any]) -> String? {
        if let e = json["error"] as? [String: Any] { return e["message"] as? String }
        return json["error"] as? String ?? json["message"] as? String
    }

    static func explain(_ status: Int, _ said: String, name: String, model: String) -> String {
        switch status {
        case 401: "\(name) didn't accept the key. Check it in LordMouse Settings."
        case 403: "\(name) says this key can't do that: \(said)"
        case 404: "\(name) doesn't know the model “\(model)”. Pick another one in Settings."
        case 413: "That was too much for \(name) to read at once. Try with a smaller window."
        case 429: "\(name) says you've hit a limit or run out of credit: \(said)"
        case 500...599: "\(name) is having trouble right now. Try again in a minute."
        default: "\(name) turned the request down (\(status)): \(said)"
        }
    }
}
