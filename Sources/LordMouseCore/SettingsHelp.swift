import Foundation

/// What Settings and Setup say about what was chosen there, and what they ask first.

// MARK: when a workflow runs next

extension Workflow.Schedule {
    /// The line under a schedule: when it runs next, or that it never will.
    public func nextWords(after now: Date = Date(), calendar: Calendar = .current) -> (coming: Bool, words: Said) {
        guard let t = next(after: now, calendar: calendar) else { return (false, Said("That time has passed, so it won’t run. Choose a later one.")) }
        var day = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).day().month(.wide)
        if calendar.component(.year, from: t) != calendar.component(.year, from: now) { day = day.year() }
        let time = Date.FormatStyle(date: .omitted, time: .shortened, calendar: calendar, timeZone: calendar.timeZone)
        return (true, Said("Runs next on \(t.formatted(day)) at \(t.formatted(time))."))
    }
}

// MARK: checking the connection

extension Cloud {
    /// Only models that can chat and use tools: not speech, pictures, embeddings or safety filters.
    public static func canChat(_ model: String) -> Bool {
        let x = model.lowercased()
        return !["whisper", "orpheus", "guard", "tts", "embed", "moderation", "transcri", "dall-e", "image", "audio", "speech", "playai"].contains(where: x.contains)
    }

    /// What "Check connection" says once the provider has answered with its models.
    public static func connected(_ model: String, among models: [String], _ p: Provider) -> Said {
        let m = model.trimmingCharacters(in: .whitespaces), n = models.count
        // A plan's own choice has no name to say, and Claude Code takes more names than it lists. A name that was left out of the list may be fine.
        if n == 0 || m == "default" || p.runsProgram && !lists(models, m) || !m.isEmpty && !canChat(m) { return Said("Connected.") }
        if m.isEmpty { return Said("Connected. Press Choose to pick one of the \(n) models.") }
        return lists(models, m) ? Said("Connected. \(m) is ready.") : Said("Connected, but “\(m)” isn’t one of this key’s \(n) models. Press Choose to pick one.")
    }
    /// Whether a model is in the list, also under a short name that the provider takes for it.
    static func lists(_ models: [String], _ model: String) -> Bool {
        let m = model.lowercased()
        return models.contains { id in
            let id = id.lowercased()
            if id == m || id == "models/" + m || id == m + ":latest" { return true }      // Gemini's own way to write it, and Ollama's
            // "claude-haiku-5-5" is the newest "claude-haiku-5-5-20251001", and OpenRouter takes "vendor/model:nitro".
            if id.hasPrefix(m + "-") { let day = id.dropFirst(m.count + 1); return day.count == 8 && day.allSatisfy(\.isNumber) }
            return m.contains("/") && m.hasPrefix(id + ":")
        }
    }
}

// MARK: what the chosen AI still needs

extension Preferences {
    /// What is missing first, for Settings to open at.
    public enum Missing: Sendable {
        case program, key, model, address

        static func first(installed: Bool, needsKey: Bool, key: @autoclosure () -> String, model: String, address: String) -> Missing? {
            if !installed { return .program }
            if needsKey, key().isEmpty { return .key }
            return model.isEmpty ? .model : address.isEmpty ? .address : nil
        }
    }
    public static func missing(_ p: Cloud.Provider = provider) -> Missing? {
        p == .onDevice ? nil : .first(installed: notInstalled(p) == nil, needsKey: p.needsKey, key: Keys.get(p), model: model(p), address: address(p))
    }
}

// MARK: what was remembered

extension Memory {
    /// The notes after one was edited. What came in meanwhile stays, and one that is gone stays gone.
    static func changed(_ notes: [Note], _ id: UUID, to text: String) -> [Note] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return notes }      // Forget is there for that
        return notes.map { n in var n = n; if n.id == id { n.text = t }; return n }
    }
    public static func change(_ id: UUID, to text: String) { let old = notes, new = changed(old, id, to: text); if new != old { notes = new } }
}

// MARK: keeping things for a shorter time

/// Fewer days delete what is older at once and for good.
public enum Keeping {
    /// `oldest`: when the oldest saved thing is from, or nil when nothing is saved. 0 days keep nothing.
    public static func deletes(days: Int, oldest: Date?, now: Date = Date()) -> Bool {
        guard let oldest else { return false }
        return days <= 0 || oldest < now.addingTimeInterval(-Double(days) * 86400)
    }
}
