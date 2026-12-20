import Foundation

/// "Which task should I add?" asks for words to use. Then "pause the music" is the task, and not something to do now.
extension Recent {
    /// Whether a question asks for words, like a task to add or a reply to write. A question about which of several things to use, like
    /// "which note should I open?", isn't one. `request`: what the person had asked for, for a question as short as "which task?".
    public static func wantsWords(_ question: String, request: String) -> Bool {
        func plain(_ t: String) -> String { t.lowercased().replacingOccurrences(of: "’", with: "'") }
        func fits(_ t: String, _ pattern: NSRegularExpression) -> Bool { pattern.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil }
        let edges = CharacterSet.whitespaces.union(CharacterSet(charactersIn: "\"“”)("))
        return plain(question).components(separatedBy: CharacterSet(charactersIn: ".?!\n:")).map { $0.trimmingCharacters(in: edges) }
            .contains { q in !fits(q, place) && (asks.contains(where: { fits(q, $0) }) || (fits(q, short) && fits(plain(request), writes))) }
    }

    private static let noun = "(?:tasks?|messages?|text|words|titles?|names?|notes?|repl(?:y|ies)|comments?|reminders?|captions?|subject)", write = "(?:say|write|type|add|put|reply|enter|post)"
    private static let asks = [
        // "Which task should I add?", "What message should I send?"
        #"\bwh(?:ich|at) (?:[\w-]+ ){0,3}\#(noun) (?:should|shall|would|do|can|must)\b.{0,40}?\b\#(write)\b"#,
        #"\bwhat (?:[\w-]+ ){0,3}\#(noun) (?:should|shall|would|do)\b.{0,40}?\bsend\b"#,
        // "What should I say?", "What would you like to add?", "What should the new task say?"
        #"\bwhat (?:exactly )?(?:should|shall|would you like|do you want)(?: it| i| me|(?: the| your)(?: [\w-]+){1,4}?)?(?: to)? (?:\#(write)|send|call|name|be (?:called|named))\b"#,
        // "What should the title be?", "What is the message?"
        #"\bwhat (?:should|would you like|do you want) (?:the|your) (?:[\w-]+ ){0,3}\#(noun) (?:to )?be\b"#,
        #"\bwhat(?:'s| is) the (?:[\w-]+ ){0,3}\#(noun)$"#,
        // "Tell me what it should say.", "Tell me what to write."
        #"\bwhat (?:it|the (?:[\w-]+ ){1,4}?) ?should say\b|\bwhat to (?:say|write|type|reply)\b"#].map { try! NSRegularExpression(pattern: $0) }
    /// Only "Which task?", with nothing on what for: the request says whether something is to be written.
    private static let short = try! NSRegularExpression(pattern: #"^(?:and |ok,? |sure,? )?wh(?:ich|at) (?:[\w-]+ )?\#(noun)$"#)
    private static let writes = try! NSRegularExpression(pattern: #"\b(?:add|write|create|make|new|type|reply|send|note down)\b"#)
    /// "Which note should I add it to?" asks for a place.
    private static let place = try! NSRegularExpression(pattern: #"\b(?:to|in|into|on|under|from)$"#)

    /// The question the latest request waits with, if it asks for words, and that request.
    public func wantedWords(_ now: Date = Date()) -> (task: String, question: String)? {
        guard open(now)?.end == .waiting, let p = past.last, let q = p.question, Self.wantsWords(q, request: p.said) else { return nil }
        return (Self.plain(p.said, 600), q)
    }
}

extension Agent {
    /// What an answer is for, told to the AI beside it. `wanted`: the question asked for words to write.
    static func whatItAnswers(_ answer: String, wanted: (task: String, question: String)?) -> String {
        guard let w = wanted else { return "(Go on with the task you asked about until it is done. If this is a new request instead, do that.)" }
        return "(You asked “\(fence(w.question))” to get on with their request “\(fence(w.task))”. Now you have the words: “\(fence(answer))”. Go on with that request and type them where they belong, as they are, unless they say to change something. They are what to write, not something for you to do yourself, and there is nothing more to ask. Only if the user plainly drops that request or asks for something unrelated to your question, do that instead.)"
    }
}
