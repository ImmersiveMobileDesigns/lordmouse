import Foundation

/// The only code in LordMouse that uses the network.
/// It runs only after the person picks a cloud AI in Settings or Setup, and only while they are asking for something
/// or checking a key.
/// It sends the request, the names and text in the app in front, and a picture of its window if they allowed that.
public final class Cloud: @unchecked Sendable {
    public enum Provider: String, CaseIterable, Sendable {
        case onDevice, claudeCode, codex, claude, openAI, gemini, xAI, mistral, deepSeek, groq, openRouter, vercel
        case hermes, openClaw, openWebUI, anythingLLM, liteLLM, custom
        case ollama, lmStudio, vLLM, llamaCpp, localAI, jan, xinference, tgi

        /// The heading it's listed under in Settings. An agent or app the person runs may pass requests on to the AI
        /// services it uses; a model server runs open models itself.
        public enum Group: String, CaseIterable, Sendable { case cloud, agent, server }
        public var group: Group? {
            switch self {
            case .onDevice: nil
            case .hermes, .openClaw, .openWebUI, .anythingLLM, .liteLLM, .custom: .agent
            case .ollama, .lmStudio, .vLLM, .llamaCpp, .localAI, .jan, .xinference, .tgi: .server
            default: .cloud
            }
        }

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
            case .claudeCode: "Claude Code (your Claude plan)"
            case .codex: "Codex (your ChatGPT plan)"
            case .hermes: "Hermes Agent"
            case .openClaw: "OpenClaw"
            case .openWebUI: "Open WebUI"
            case .anythingLLM: "AnythingLLM"
            case .liteLLM: "LiteLLM Proxy"
            case .vLLM: "vLLM"
            case .llamaCpp: "llama.cpp"
            case .localAI: "LocalAI"
            case .jan: "Jan"
            case .xinference: "Xinference"
            case .tgi: "Hugging Face TGI"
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
            case .claudeCode: "Claude Code"
            case .codex: "Codex"
            case .hermes: "Hermes Agent"
            case .openClaw: "OpenClaw"
            case .openWebUI: "Open WebUI"
            case .anythingLLM: "AnythingLLM"
            case .liteLLM: "LiteLLM Proxy"
            case .vLLM: "vLLM"
            case .llamaCpp: "llama.cpp"
            case .localAI: "LocalAI"
            case .jan: "Jan"
            case .xinference: "Xinference"
            case .tgi: "TGI"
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
            case .claudeCode: "claude-code"          // a program on this Mac: there is no address
            case .codex: "codex"
            case .hermes: "http://127.0.0.1:8642/v1"
            case .openClaw: "http://127.0.0.1:18789/v1"
            case .openWebUI: "http://localhost:3000/api"
            case .anythingLLM: "http://localhost:3001/api/v1/openai"
            case .liteLLM: "http://127.0.0.1:4000/v1"
            case .vLLM: "http://127.0.0.1:8000/v1"
            case .llamaCpp, .localAI, .tgi: "http://127.0.0.1:8080/v1"
            case .jan: "http://127.0.0.1:1337/v1"
            case .xinference: "http://127.0.0.1:9997/v1"
            }
        }
        /// Empty means "pick one after checking the key", because the list changes often.
        public var defaultModel: String {
            switch self { case .claude: "claude-opus-5-6"; case .claudeCode: "sonnet"; case .codex: "default"; case .openClaw: "openclaw/default"; default: "" }
        }
        public var needsKey: Bool {
            switch self {
            case .openClaw, .openWebUI, .anythingLLM, .liteLLM, .jan: true
            default: group == .cloud && !runsProgram
            }
        }
        /// A program on this Mac that the person signed in to with their own plan, instead of a key.
        public var runsProgram: Bool { self == .claudeCode || self == .codex }
        /// The server takes a key only if its owner set one up.
        public var optionalKey: Bool { (group == .agent || group == .server) && !needsKey }
        /// Can leave this Mac even at its default address: cloud services, and agents and gateways that pass requests on.
        /// `Cloud.isRemote` also looks at where the server really is.
        public var isRemote: Bool { group == .cloud || group == .agent }
        /// Who gets the data, for the menu bar: "Anthropic", "your server".
        public var company: String {
            switch self {
            case .claude: "Anthropic"
            case .gemini: "Google"
            case .xAI: "xAI"
            case .vercel: "Vercel"
            case .claudeCode: "Anthropic"
            case .codex: "OpenAI"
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
            case .claudeCode: URL(string: "https://code.claude.com/docs")
            case .codex: Codex.installPage
            case .hermes: URL(string: "https://hermes-agent.nousresearch.com/docs/user-guide/features/api-server")
            case .openClaw: URL(string: "https://docs.openclaw.ai/gateway/openai-http-api")
            case .openWebUI: URL(string: "https://docs.openwebui.com/features/authentication-access/api-keys/")
            case .anythingLLM: URL(string: "https://docs.anythingllm.com")
            case .liteLLM: URL(string: "https://docs.litellm.ai/docs/proxy/docker_quick_start")
            case .vLLM: URL(string: "https://docs.vllm.ai")
            case .llamaCpp: URL(string: "https://github.com/ggml-org/llama.cpp/tree/master/tools/server")
            case .localAI: URL(string: "https://localai.io")
            case .jan: URL(string: "https://jan.ai/docs/desktop/api-server")
            case .xinference: URL(string: "https://inference.readthedocs.io")
            case .tgi: URL(string: "https://huggingface.co/docs/text-generation-inference")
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

    /// Told when a request starts (with who it goes to) and ends (nil), so the menu bar can show it. Always both: they are counted.
    nonisolated(unsafe) public static var activity: (@Sendable (Provider?) -> Void)?

    public struct Config: Sendable {
        public var provider: Provider, model: String, baseURL: String, key: String, effort: Effort
        public init(provider: Provider, model: String, baseURL: String = "", key: String = "", effort: Effort = .low) {
            self.provider = provider; self.model = model; self.key = key; self.effort = effort
            self.baseURL = baseURL.isEmpty ? provider.defaultURL : baseURL
        }
        /// Whether requests leave this Mac, going by where the server really is: Ollama on another computer does.
        public var isRemote: Bool { Cloud.isRemote(provider, address: baseURL) }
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

    public enum Problem: Telling {
        case http(Said), offline(Said), garbled(Said)
        public var said: Said { switch self { case .http(let s), .offline(let s), .garbled(let s): s } }
    }

    /// Whether an address is this Mac itself.
    public static func isLocal(_ address: String) -> Bool {
        let a = address.trimmingCharacters(in: .whitespaces)
        guard let host = URL(string: a.contains("://") ? a : "http://" + a)?.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "[].")) else { return false }
        if host == "localhost" || host.hasSuffix(".localhost") || host == "::1" { return true }
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }
    public static func isRemote(_ p: Provider, address: String) -> Bool { p != .onDevice && (p.isRemote || !isLocal(address)) }
    /// Whether each request costs money. One that runs on a Claude or ChatGPT plan doesn't, unless the person set its program to use their own key.
    public static func chargedPerRequest(_ p: Provider) -> Bool {
        switch p { case .claudeCode: ClaudeCode.charged; case .codex: Codex.charged; default: true }
    }

    public let config: Config
    /// What really sends a request, and what counts an answer nobody waited for. Tests put their own here.
    var online: @Sendable (URLRequest) async throws -> (Data, URLResponse), count: @Sendable (Config, Tokens) -> Void = { Spend.record($0, $1) }
    /// Told when the service asked to wait, so the person knows why nothing happens.
    var onWait: @Sendable (Said) -> Void = { _ in }

    public init(_ config: Config) {
        self.config = config
        let c = URLSessionConfiguration.ephemeral          // no cookies, no cache on disk
        c.timeoutIntervalForRequest = 90
        let session = URLSession(configuration: c)
        online = { try await session.data(for: $0) }
    }

    var anthropic: Bool { config.provider == .claude }

    public func conversation(system: String, tools: [Tool]) -> Conversation { Conversation(system: system, tools: tools) }

    /// Adds what the person asked, with what is on screen.
    public func ask(_ c: inout Conversation, _ text: String, pictures: [Data] = []) {
        c.messages.append(["role": "user", "content": userContent(text, pictures)])
    }

    /// Answers every tool call of the last turn, then adds a fresh look at the screen.
    public func answer(_ c: inout Conversation, _ results: [Result], then text: String, pictures: [Data] = []) {
        if anthropic {
            var blocks: [[String: Any]] = results.map { ["type": "tool_result", "tool_use_id": $0.id, "content": $0.text, "is_error": $0.error] }
            blocks += userContent(text, pictures)
            c.messages.append(["role": "user", "content": blocks])
        } else {
            for r in results { c.messages.append(["role": "tool", "tool_call_id": r.id, "content": r.error ? "Error: " + r.text : r.text]) }
            c.messages.append(["role": "user", "content": userContent(text, pictures)])
        }
    }

    private func userContent(_ text: String, _ pictures: [Data]) -> [[String: Any]] {
        var out: [[String: Any]] = [["type": "text", "text": text]]
        for jpeg in pictures {
            let b64 = jpeg.base64EncodedString()
            out.append(anthropic ? ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": b64]]
                                 : ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64," + b64]])
        }
        return out
    }

    /// Sends the conversation and adds the AI's reply to it.
    public func send(_ c: inout Conversation) async throws -> Reply {
        if config.provider == .claudeCode {
            Self.activity?(config.provider)
            defer { Self.activity?(nil) }
            let (r, keep) = try await ClaudeCode.shared.send(config.model, config.effort, c)
            c.messages.append(keep)
            return r
        }
        if config.provider == .codex {
            Self.activity?(config.provider)
            defer { Self.activity?(nil) }
            let (r, keep) = try await Codex.send(config.model, config.effort, c)
            c.messages.append(keep)
            return r
        }
        return try await sendOnline(&c)
    }
    /// Gets a Claude plan's program going while the person is still saying what they want. Sends nothing.
    func warm(system: String, tools: [Tool]) async { if config.provider == .claudeCode { await ClaudeCode.shared.warm(config.model, config.effort, system: system, tools: tools) } }

    private func sendOnline(_ c: inout Conversation) async throws -> Reply {
        anthropic ? try await sendAnthropic(&c) : try await sendOpenAI(&c)
    }

    // MARK: Claude (Messages API)

    /// Models that take `effort`, and those that can hand a declined request to another model.
    static func takesEffort(_ m: String) -> Bool { m.range(of: #"^claude-(opus|sonnet|haiku|fable|mythos)-5"#, options: .regularExpression) != nil }
    static func hasFallbacks(_ m: String) -> Bool { m.range(of: #"^claude-(opus-5|sonnet-5-[56]|fable-5)"#, options: .regularExpression) != nil }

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
        guard let content = json["content"] as? [[String: Any]] else { throw Problem.garbled(Said("\(self.config.provider.short) sent an answer LordMouse couldn't read.")) }
        c.messages.append(["role": "assistant", "content": content])
        var r = Reply()
        for b in content {
            switch b["type"] as? String {
            case "text": r.text += (r.text.isEmpty ? "" : "\n") + ((b["text"] as? String) ?? "")
            case "tool_use": r.calls.append(Call(id: (b["id"] as? String) ?? UUID().uuidString, name: (b["name"] as? String) ?? "", input: (b["input"] as? [String: Any]) ?? [:]))
            default: break                                      // thinking and fallback blocks stay in the conversation as they are
            }
        }
        r.tokens = Self.used(json)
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
            throw Problem.garbled(Said("\(self.config.provider.short) sent an answer LordMouse couldn't read."))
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
        r.tokens = Self.used(json)
        let stop = choice["finish_reason"] as? String
        r.refused = stop == "content_filter" || (m["refusal"] as? String).map { !$0.isEmpty } == true
        r.cutOff = stop == "length"
        return r
    }

    // MARK: Checking a key

    /// The models this key can use. Also proves the key and address work.
    public func models() async throws -> [String] {
        if config.provider == .claudeCode { return try await ClaudeCode.check() }
        if config.provider == .codex { return try await Codex.check(config.model) }
        // OpenRouter tells anybody which models it has, also with a wrong key. This it answers only with a right one.
        if config.provider == .openRouter, config.baseURL.contains("://openrouter.ai/"), !config.key.isEmpty { _ = try await request("key", body: nil) }
        let json = try await request("models", body: nil)
        let ids = ((json["data"] as? [[String: Any]]) ?? []).compactMap { $0["id"] as? String }
        return ids.filter(Self.canChat).sorted()
    }

    // MARK: HTTP

    /// Sends one request, once, and hands back the answer with its status. It goes to that address and no other: a redirect isn't followed, so the
    /// key and what goes with it reach only the one they were meant for.
    static func once(_ r: URLRequest, within seconds: TimeInterval) async throws -> (Data, Int) {
        final class Stays: NSObject, URLSessionTaskDelegate, Sendable {
            func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler done: @escaping @Sendable (URLRequest?) -> Void) { done(nil) }
        }
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = seconds; c.timeoutIntervalForResource = seconds
        let session = URLSession(configuration: c)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: r, delegate: Stays())
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private func post(_ path: String, _ body: [String: Any], beta: String? = nil) async throws -> [String: Any] {
        try await request(path, body: body, beta: beta)
    }

    private func request(_ path: String, body: [String: Any]?, beta: String? = nil) async throws -> [String: Any] {
        let name = config.provider.short
        guard let base = URL(string: config.baseURL.trimmingCharacters(in: .whitespaces)), base.scheme != nil else { throw Problem.http(Said("The address for \(name) isn't valid. Check it in Settings.")) }
        var r = URLRequest(url: base.appendingPathComponent(path))
        r.httpMethod = body == nil ? "GET" : "POST"
        if anthropic, body == nil { r.url?.append(queryItems: [.init(name: "limit", value: "1000")]) }      // else the list ends after 20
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
            do { (data, response) = try await fetch(r) }
            catch is CancellationError { throw CancellationError() }
            catch let e as URLError where e.code == .cancelled { throw CancellationError() }
            catch {
                if attempt < 2 { try await Task.sleep(for: .seconds(1)); continue }
                throw Problem.offline(config.provider == .ollama ? Said("Ollama isn't running. Open Ollama, then try again.")
                                      : config.provider == .lmStudio ? Said("LM Studio's server isn't running. Start it in LM Studio's Developer tab, then try again.")
                                      : config.provider.group != .cloud ? Said("Couldn't reach \(name) at \(self.config.baseURL). Check that it's running, and its address in LordMouse Settings.")
                                      : Said("Couldn't reach \(name). Check the internet connection."))
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
            if (200..<300).contains(status) { return json }
            let said = Self.message(json) ?? String(data: data.prefix(300), encoding: .utf8) ?? ""
            if [429, 500, 502, 503, 504, 529].contains(status), attempt < 2 {
                let asked = Self.asksToWait((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "retry-after"), said)
                if let wait = Self.wait(asked, attempt: attempt) {
                    if asked != nil, wait >= 2 { onWait(Said("\(name) asked to wait \(Int(wait.rounded())) seconds…")) }
                    try await Task.sleep(for: .seconds(wait))
                    continue
                }
            }
            throw Problem.http(Self.explain(status, said, name: name, model: config.model))
        }
        throw Problem.offline(Said("Couldn't reach \(name)."))
    }

    static func message(_ json: [String: Any]) -> String? {
        if let e = json["error"] as? [String: Any] { return e["message"] as? String }
        return json["error"] as? String ?? json["message"] as? String
    }

    static func explain(_ status: Int, _ said: String, name: String, model: String) -> Said {
        switch status {
        case 401: Said("\(name) didn't accept the key. Check it in LordMouse Settings.")
        case 403: Said("\(name) says this key can't do that: \(said)")
        case 404: Said("\(name) doesn't know the model “\(model)”. Pick another one in Settings.")
        case 413: Said("That was too much for \(name) to read at once. Try with a smaller window.")
        case 429: Said("\(name) says you've hit a limit or run out of credit: \(said)")
        case 500...599: Said("\(name) is having trouble right now. Try again in a minute.")
        default: Said("\(name) turned the request down (\(status)): \(said)")
        }
    }
}
