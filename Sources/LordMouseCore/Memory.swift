import AppKit

/// What LordMouse keeps on this Mac between requests: the person's own instructions,
/// things they asked it to remember, past requests, and what the cloud AI cost.
/// None of it leaves the Mac except the instructions and notes, which go with requests to the AI they chose.

// MARK: memory

public enum Memory {
    public struct Note: Codable, Identifiable, Equatable, Sendable {
        public var id = UUID()
        public var text: String
        /// The app it's about, by bundle ID, or nil for everywhere.
        public var app: String?
        public var appName: String?
        public var date = Date()
    }

    static var d: UserDefaults { .standard }

    /// Standing instructions, like "I write in British English" or "My team is called Design".
    public static var instructions: String {
        get { d.string(forKey: "memory.instructions") ?? "" }
        set { d.set(newValue, forKey: "memory.instructions") }
    }
    public static var notes: [Note] {
        get { (d.data(forKey: "memory.notes")).flatMap { try? JSONDecoder().decode([Note].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "memory.notes") }
    }

    @discardableResult
    public static func remember(_ text: String, in pid: pid_t? = nil) -> UUID {
        let app = pid.flatMap { NSRunningApplication(processIdentifier: $0) }, note = Note(text: text, app: app?.bundleIdentifier, appName: app?.localizedName)
        notes.append(note)
        return note.id
    }
    /// The same for a request, which can be taken back.
    static func keep(_ text: String, in pid: pid_t? = nil) {
        let id = remember(text, in: pid)
        Journal.note(Said("Remembered: \(text)")) { let there = notes.contains { $0.id == id }; forget(id); return there }
    }
    /// Whether this is remembered already, whatever its capitals and punctuation.
    public static func has(_ text: String) -> Bool { let t = Language.norm(text); return notes.contains { Language.norm($0.text) == t } }
    /// What the person asked to be remembered for one app only.
    static func notes(for pid: pid_t) -> [String] {
        guard let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier else { return [] }
        return notes.filter { $0.app == id }.map(\.text)
    }
    public static func forget(_ id: UUID) { notes.removeAll { $0.id == id } }
    public static func reset() { notes = []; instructions = "" }

    /// For the AI's instructions: what the person told LordMouse to keep in mind, in this app and everywhere.
    public static func prompt(for pid: pid_t) -> String {
        let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
        let here = notes.filter { $0.app == nil || $0.app == id }
        let ins = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ins.isEmpty || !here.isEmpty else { return "" }
        var s = "\n\nFrom the user, for every request (their own words; follow them unless the goal says otherwise):"
        if !ins.isEmpty { s += "\n" + String(ins.prefix(2000)) }
        for n in here.suffix(40) { s += "\n- " + (n.appName.map { "In \($0): " } ?? "") + n.text }
        return s
    }
}

// MARK: history

/// Past requests, on this Mac only, so people can find, repeat and report them.
public final class History: @unchecked Sendable {
    public struct Entry: Codable, Identifiable, Sendable {
        public var id = UUID()
        public var date = Date()
        public var app: String
        public var request: String
        public var via: String          // "typed", "spoken", "Claude Code"
        /// True when an AI agent asked, whatever it calls itself. Nil for everybody else, and in entries from before this was kept.
        public var agent: Bool?
        /// Which agent, as LordMouse knows it: `Visitor.id`. Nil in entries from before this was kept.
        public var agentID: String?
        public var ai: String           // "Claude claude-opus-5-6" or "This Mac"
        public var results: [Result]
        public var steps: [String]
        public var tokens: Int?
        public var dollars: Double?
        /// Set when some of its words weren't written down: a `Kept`. Nil in entries from before this was kept.
        public var kept: String?
        /// The AI chosen when it was asked, as its raw name: no other is told of it. Nil in entries from before this was kept.
        public var provider: String?
        /// Where it ended and the files it made, sealed: `Traces`.
        var locked: Data?
        public var ok: Bool { results.allSatisfy { $0.kind == "worked" || $0.kind == "answer" } }

        public struct Result: Codable, Sendable {
            public var kind: String; public var text: String
            /// The same in English, for AI agents, when the person's language is another one.
            public var english: String?
            init(_ kind: String, _ s: Said) { self.kind = kind; text = s.text; english = s.english == s.text ? nil : s.english }
        }

        public init(app: String, request: String, via: String, agentID: String? = nil, ai: String, outcomes: [Outcome], steps: [String], tokens: Int? = nil, dollars: Double? = nil) {
            self.agentID = agentID; agent = agentID == nil ? nil : true
            self.app = app; self.request = request; self.via = via; self.ai = ai; self.steps = steps; self.tokens = tokens; self.dollars = dollars
            results = outcomes.map { o in
                switch o {
                case .worked(let s): Result("worked", s)
                case .nothingChanged(let s): Result("unsure", s)
                case .failed(let s): Result("failed", s)
                case .answer(let s): Result("answer", s)
                }
            }
        }

        /// Plain text for a bug report or a note. Says nothing that isn't on this screen.
        public func report(version: String) -> String {
            var s = "LordMouse \(version) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
            s += "When: \(date.formatted(date: .abbreviated, time: .standard))\nApp: \(app)\nAI: \(ai)\nAsked (\(via)): \(request)\n"
            if !steps.isEmpty { s += "Steps:\n" + steps.map { "  • " + $0 }.joined(separator: "\n") + "\n" }
            s += "Result:\n" + results.map { "  [\($0.kind)] \($0.text)" }.joined(separator: "\n")
            if let tokens { s += "\nTokens: \(tokens)" }
            if let dollars { s += String(format: " (about $%.4f)", dollars) }
            return s
        }
    }

    public static let shared = History()
    private let lock = NSLock()
    private var cache: [Entry]?, cleared = 0
    private let at: URL?
    /// `file`: another one than the person's, for tests.
    init(file: URL? = nil) { at = file }
    private var url: URL { at ?? Self.file }
    /// How often it was cleared. A request that began before that isn't written down after it.
    public var timesCleared: Int { lock.lock(); defer { lock.unlock() }; return cleared }

    static var file: URL {
        if let d = TestData.folder { return d.appendingPathComponent("history.json") }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LordMouse/history.json")
    }
    /// How many days to keep. 0 keeps nothing.
    public static var keepDays: Int {
        get { UserDefaults.standard.object(forKey: "history.days") as? Int ?? 30 }
        set { UserDefaults.standard.set(newValue, forKey: "history.days"); shared.prune() }
    }

    public var entries: [Entry] {
        lock.lock(); defer { lock.unlock() }
        if cache == nil { cache = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Entry].self, from: $0) } ?? [] }
        return cache ?? []
    }

    public func add(_ e: Entry) {
        guard Self.keepDays > 0 else { return }
        var all = entries
        all.insert(e.fitToKeep(), at: 0)
        save(all)
        prune()
    }
    public func delete(_ id: UUID) { save(entries.filter { $0.id != id }) }
    public func clear() { lock.lock(); cleared += 1; lock.unlock(); save([]); [Entry].forgetTold() }
    public func prune() {
        let days = Self.keepDays
        if days <= 0 { if !entries.isEmpty { clear() }; return }
        let cut = Date().addingTimeInterval(-Double(days) * 86400)
        let kept = entries.filter { $0.date >= cut }.prefix(5000)
        if kept.count != entries.count { save(Array(kept)) }
    }
    public func search(_ q: String) -> [Entry] {
        let words = q.lowercased().split(separator: " ").map(String.init)
        guard !words.isEmpty else { return entries }
        return entries.filter { e in
            let hay = ([e.request, e.app, e.ai] + e.results.map(\.text) + e.steps).joined(separator: " ").lowercased()
            return words.allSatisfy(hay.contains)
        }
    }

    private func save(_ all: [Entry]) {
        lock.lock(); cache = all; lock.unlock()
        let file = url, dir = file.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        if let d = try? JSONEncoder().encode(all) {
            try? d.write(to: file, options: .atomic)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: .historyChanged, object: self) }
    }
}

// MARK: spending

/// What the cloud AI has cost this month, worked out from the tokens each reply reports.
public enum Spend {
    /// Dollars per million tokens: input, output, cache read. Cache writes cost 1.25 × input.
    /// Anthropic's list prices; other providers change too often to list, so people can enter theirs.
    static let known: [(String, Double, Double, Double)] = [
        ("claude-fable-5-2", 8, 40, 0.20), ("claude-mythos-5-2", 8, 40, 0.20),
        ("claude-fable-5-1", 10, 50, 0.25), ("claude-mythos-5-1", 10, 50, 0.25), ("claude-fable-5", 10, 50, 1.0),
        ("claude-opus-5-6", 4, 20, 0.20), ("claude-opus-5-5", 4, 20, 0.20), ("claude-opus-5", 5, 25, 0.50), ("claude-opus-4-8", 5, 25, 0.50),
        ("claude-opus-4-7", 5, 25, 0.50), ("claude-opus-4-6", 5, 25, 0.50),
        ("claude-sonnet-5-6", 2, 10, 0.10), ("claude-sonnet-5-5", 2, 10, 0.10), ("claude-sonnet-5", 2, 10, 0.20), ("claude-sonnet-4-6", 3, 15, 0.30),
        ("claude-haiku-5-5", 0.10, 0.50, 0.01), ("claude-haiku-4-5", 1, 5, 0.10),
    ]
    /// Models that cost more for a long prompt: over how many tokens, then the same three prices, for the whole request.
    static let long: [String: (over: Int, Double, Double, Double)] = ["claude-haiku-5-5": (100_000, 0.50, 2.50, 0.05)]

    public struct Price: Codable, Equatable, Sendable { public var input: Double, output: Double, cacheRead: Double
        public init(input: Double, output: Double, cacheRead: Double? = nil) { self.input = input; self.output = output; self.cacheRead = cacheRead ?? input / 10 } }

    /// The price of a model, from the list or what the person entered. Nil if unknown.
    /// `prompt`: how many tokens the request sent, those read from and written to the cache included.
    public static func price(_ provider: Cloud.Provider, _ model: String, prompt: Int = 0, charged: Bool? = nil) -> Price? {
        let charged = charged ?? Cloud.chargedPerRequest(provider)
        if provider.runsProgram ? !charged : !Preferences.isRemote(provider) { return Price(input: 0, output: 0, cacheRead: 0) }      // part of a Claude or ChatGPT plan, or runs on this Mac: nothing to pay per request
        if let p = custom[provider.rawValue + "/" + model] { return p }
        var m = model.lowercased().replacingOccurrences(of: "anthropic/", with: "")
        if provider == .claudeCode, ClaudeCode.aliases.contains(m) { m = ClaudeCode.known.first { $0.contains(m) } ?? m }      // "opus" is the newest one
        if provider == .claude || provider == .claudeCode || provider == .openRouter || provider == .vercel,
           let k = known.filter({ m.hasPrefix($0.0) }).max(by: { $0.0.count < $1.0.count }) {
            if let l = long[k.0], prompt > l.over { return Price(input: l.1, output: l.2, cacheRead: l.3) }
            return Price(input: k.1, output: k.2, cacheRead: k.3)
        }
        return nil
    }
    public static var custom: [String: Price] {
        get { (UserDefaults.standard.data(forKey: "spend.prices")).flatMap { try? JSONDecoder().decode([String: Price].self, from: $0) } ?? [:] }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "spend.prices") }
    }
    public static func setPrice(_ p: Price?, _ provider: Cloud.Provider, _ model: String) { var c = custom; c[provider.rawValue + "/" + model] = p; custom = c }

    public static func dollars(_ t: Cloud.Tokens, _ p: Price) -> Double {
        (Double(t.input) * p.input + Double(t.cacheWrite) * p.input * 1.25 + Double(t.cacheRead) * p.cacheRead + Double(t.output) * p.output) / 1_000_000
    }

    struct Month: Codable { var input = 0, output = 0, cacheRead = 0, cacheWrite = 0, dollars = 0.0, unpriced = 0 }
    static func key(_ d: Date = Date()) -> String { "spend." + d.formatted(.iso8601.year().month()) }
    static func month(_ d: Date = Date()) -> Month {
        (UserDefaults.standard.data(forKey: key(d))).flatMap { try? JSONDecoder().decode(Month.self, from: $0) } ?? Month()
    }

    /// Two at once would lose one of them.
    private static let books = NSLock()

    /// Adds one reply's tokens. Returns its cost if the price is known.
    @discardableResult public static func record(_ c: Cloud.Config, _ t: Cloud.Tokens) -> Double? {
        books.lock(); defer { books.unlock() }
        var m = month()
        m.input += t.input; m.output += t.output; m.cacheRead += t.cacheRead; m.cacheWrite += t.cacheWrite
        let cost = price(c.provider, c.model, prompt: t.input + t.cacheRead + t.cacheWrite).map { dollars(t, $0) }
        if let cost { m.dollars += cost } else { m.unpriced += t.input + t.output + t.cacheRead + t.cacheWrite }
        UserDefaults.standard.set(try? JSONEncoder().encode(m), forKey: key())
        return cost
    }

    /// Adds what a live conversation cost. The company says how many tokens of which kind there were, and `Live` knows their prices.
    static func record(_ s: Live.Spent) {
        books.lock(); defer { books.unlock() }
        var m = month()
        m.input += s.tokens; m.dollars += s.dollars
        UserDefaults.standard.set(try? JSONEncoder().encode(m), forKey: key())
    }
    /// Dollars left this month, if the person set a limit.
    static var left: Double? { cap > 0 ? cap - month().dollars : nil }

    /// This month so far, for Settings.
    public static func summary() -> String {
        let m = month()
        let total = m.input + m.output + m.cacheRead + m.cacheWrite
        if total == 0 { return Said("Nothing used yet this month.").text }
        let tokens = total.formatted(), cost = money(m.dollars)
        if m.unpriced == 0 { return Said("This month: \(tokens) tokens, about \(cost).").text }
        let unknown = m.unpriced.formatted()
        return m.dollars > 0 ? Said("This month: \(tokens) tokens, about \(cost) (\(unknown) at a price LordMouse doesn't know).").text
            : Said("This month: \(tokens) tokens (\(unknown) at a price LordMouse doesn't know).").text
    }

    static func money(_ dollars: Double) -> String { String(format: "$%.2f", dollars) }

    /// Dollars a month to stop at. 0 means no limit.
    public static var cap: Double {
        get { UserDefaults.standard.double(forKey: "spend.cap") }
        set { UserDefaults.standard.set(max(0, newValue), forKey: "spend.cap") }
    }
    /// Why the cloud AI can't be used now, if the monthly limit is reached.
    public static func overCap() -> Said? {
        guard cap > 0 else { return nil }
        let limit = cap
        return month().dollars >= limit ? Said("You've reached your limit of \(money(limit)) for this month. Raise it in LordMouse Settings, or use Apple Intelligence.") : nil
    }
}
