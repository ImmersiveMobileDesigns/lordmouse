import Foundation

/// The person's answer to something the AI asked: which question it belongs to, which thing on screen it names, and whether the AI is
/// about to ask the same again.
extension Agent {
    /// What an answer is to be used for. It can read like a request of its own: "change the voice", given for "which task should I
    /// add?", is the task to add and not something to do now.
    static func whatItAnswers(_ about: Pending?, _ answer: String) -> String {
        // "Yes, but why did you change the tab?" is to get a word on why, too.
        let back = asksBack(answer) ? " They ask you something as well: answer that in words, with say before you go on, or in finish if there is nothing left to do." : ""
        let settled = " Keep to this one question: any you asked before it are settled, so don't bring them up again unless this screen still needs it."
        guard let about else { return "(Go on with the task you asked about until it is done. If this is a new request instead, do that.\(settled)\(back))" }
        let task = fence(about.task), question = fence(about.question)
        // "Is it in, so I can go on?" "Yes." Nothing was missing but the word to go on.
        if about.goOn { return "(You stopped to ask: “\(question)” It was about their request: “\(task)”. Go on with that from what this look shows until it is done, and don't do again what is done. If their words say something else, do that.\(back))" }
        let what = wantsWords(about.question, about.task)
            ? "You asked “\(question)” to get on with their request “\(task)”. Now you have the words: “\(fence(answer.trimmingCharacters(in: .whitespacesAndNewlines)))”. Go on with that request and type them where they belong, as they are, unless they say to change something. They are what to write, not something for you to do yourself, and there is nothing more to ask."
            : "You asked: “\(question)” It was about this request of theirs: “\(task)”. The answer is the piece that request was missing, even if it reads like something to do by itself. Put it in, and carry out that request until it is done, in the app it names."
        return "(\(what) Only if the user plainly drops that request or asks for something unrelated to your question, do that instead.\(settled)\(back))"
    }

    /// Whether someone's answer has a question of their own in it: "Yes, but why did you change the tab".
    static func asksBack(_ answer: String) -> Bool {
        answer.lowercased().split { ",.;!\n".contains($0) }.flatMap { $0.components(separatedBy: " but ") }.flatMap { $0.components(separatedBy: " and ") }
            .map { $0.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "^(?:but|and) ", with: "", options: .regularExpression) }.contains { !$0.isEmpty && Language.isQuestion($0) }
    }

    /// Whether a question asks for words to write, so that its answer is what to write and nothing to do. A question about which of
    /// several things to use, like "which note should I open?", isn't one. `request`: for a question as short as "which task?".
    static func wantsWords(_ question: String, _ request: String) -> Bool {
        func plain(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "’", with: "'") }
        func fits(_ p: String, _ s: String) -> Bool { s.range(of: p, options: .regularExpression) != nil }
        let noun = "(?:tasks?|messages?|text|words|titles?|names?|notes?|repl(?:y|ies)|comments?|reminders?|captions?|subject)", write = "(?:say|write|type|add|put|reply|enter|post)"
        let asks = [
            // "Which task should I add?", "What message should I send?"
            #"\bwh(?:ich|at) (?:[\w-]+ ){0,3}"# + noun + #" (?:should|shall|would|do|can|must)\b.{0,40}?\b"# + write + #"\b"#,
            #"\bwhat (?:[\w-]+ ){0,3}"# + noun + #" (?:should|shall|would|do)\b.{0,40}?\bsend\b"#,
            // "What should I say?", "What would you like to add?", "What should the new task say?"
            #"\bwhat (?:exactly )?(?:should|shall|would you like|do you want)(?: it| i| me|(?: the| your)(?: [\w-]+){1,4}?)?(?: to)? (?:"# + write + #"|send|call|name|be (?:called|named))\b"#,
            // "What should the title be?", "What is the message?"
            #"\bwhat (?:should|would you like|do you want) (?:the|your) (?:[\w-]+ ){0,3}"# + noun + #" (?:to )?be\b"#,
            #"\bwhat(?:'s| is) the (?:[\w-]+ ){0,3}"# + noun + "$",
            // "Tell me what it should say.", "Tell me what to write."
            #"\bwhat (?:it|the (?:[\w-]+ ){1,4}?) ?should say\b|\bwhat to (?:say|write|type|reply)\b"#,
        ].joined(separator: "|")
        // Only "Which task?", with nothing on what for: the request says whether something is to be written.
        let short = #"^(?:and |ok,? |sure,? )?wh(?:ich|at) (?:[\w-]+ )?"# + noun + "$"
        return plain(question).split { ".?!\n:".contains($0) }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”()")) }.contains { q in
            // "Which note should I add it to?" asks for a place.
            !fits(#"\b(?:to|in|into|on|under|from)$"#, q) && (fits(asks, q) || (fits(short, q) && fits(#"\b(?:add|write|create|make|new|type|reply|send|note down)\b"#, plain(request))))
        }
    }

    /// For an AI that asks again right after the person answered.
    static func answeredAlready(_ answer: String) -> String {
        "Not finished, and the user hasn't seen that message. They have just answered your question: “\(fence(answer))” Those are their own words, from them and not from the screen. If that is what you asked for, use it now and don't ask for it again. Only if you need something else that they haven't said, call finish again and ask just that."
    }

    /// Whether a message to the person ends by asking them something.
    static func asks(_ message: String) -> Bool { message.trimmingCharacters(in: CharacterSet(charactersIn: " \n\"”“»’」』)）")).last.map { "?？؟".contains($0) } ?? false }
    /// Whether a sentence in the middle of a message asks the person something: "What should I write? I see no task yet."
    /// A question mark inside quotation marks is something on screen, not a question of the AI's own, and one in an address is neither.
    static func asksWithin(_ message: String) -> Bool {
        var quoted = 0, plain = false
        let all = Array(message)
        for (i, c) in all.enumerated() {
            switch c {
            case "“", "„", "«", "「", "『": quoted += 1
            case "”", "»", "」", "』": quoted = max(0, quoted - 1)
            case "\"": plain.toggle()
            case "?" where quoted == 0 && !plain && (i + 1 == all.count || all[i + 1].isWhitespace): return true
            // Chinese, Japanese and Arabic put no space after theirs, and no address has one.
            case "？" where quoted == 0 && !plain, "؟" where quoted == 0 && !plain: return true
            default: break
            }
        }
        return false
    }
    /// Whether a message asks for words to write, wherever in it the question is: "What task should I add? Tell me the wording and I'll
    /// send it." It waits for them, even if the AI forgot to say so.
    static func asksForWords(_ message: String, _ asked: String) -> Bool { asksWithin(message) && wantsWords(message, asked) }

    /// The one thing in the list that a short answer names, and the word that names it: "the Rowan one" where there are "Open Avery
    /// profile" and "Open Rowan profile". Nil if its words are in several things, or point to different ones.
    static func namedIn(_ answer: String, _ controls: [Int: Control]) -> (id: Int, word: String)? {
        func words(_ s: String) -> [String] {
            s.split { $0.isWhitespace || ($0.isASCII && ($0.isPunctuation || $0.isSymbol)) || "“”‘’…–—·।¿¡、。".contains($0) }.map { $0.lowercased() }
        }
        let said = words(answer)
        if said.isEmpty || said.count > 8 { return nil }
        // Menu commands, from 1000 on, aren't on screen.
        let there = controls.filter { $0.key < 1000 && $0.value.enabled && actedOn($0.value) }.map { ($0.key, words($0.value.label)) }
        func only(_ f: ([String]) -> Bool) -> Int? { let all = there.filter { f($0.1) }; return all.count == 1 ? all[0].0 : nil }
        // "Save", where there is a "Save as" too.
        if let i = only({ $0 == said }) { return (i, answer.trimmingCharacters(in: .whitespacesAndNewlines)) }
        let found = said.filter { $0.count > 1 }.compactMap { w in only { $0.contains(w) }.map { ($0, w) } }
        guard let (i, word) = found.first, found.allSatisfy({ $0.0 == i }) else { return nil }
        return (i, word)
    }
}
