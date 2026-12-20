import Foundation

/// LordMouse's name in a conversation, where it listens without it: "Hey LordMouse, stop", "stop, LordMouse", and the name by itself.
/// Whatever comes with the name is surely for LordMouse, however many others are talking.
extension Wake {
    /// How a recogniser writes the name in an Indian voice, among others. These are words of their own, so they only count after a greeting
    /// ("OK, load mouse") or before a word that holds LordMouse back ("Load mouse, stop"), which does no harm when it wasn't meant.
    static let nearly = ["load mouse", "loadmouse", "lod mouse", "lot mouse", "lourd mouse"]

    /// What follows when words begin with nearly the name, with no greeting: "stop" in "Load mouse, stop."
    static func afterNearly(_ said: String) -> String? {
        // It ends within these, however it is written. What comes after them can be half a minute of talk.
        for e in said.indices.prefix(40) {
            let end = said.index(after: e)
            if end < said.endIndex, said[end].isLetter || said[end].isNumber { continue }
            if nearly.contains(Language.norm(String(said[..<end]))) { return trimmed(said[end...]) }
        }
        return nil
    }
    /// The same, when it is a word that holds LordMouse back and nothing else.
    static func heldBack(_ said: String) -> String? { afterNearly(said).flatMap { Talk.holdsBack($0) ? $0 : nil } }
    /// Whether the phrase has LordMouse's own name in it, not one the person gave it.
    static func isOwn(_ phrase: String) -> Bool { let w = words(phrase); return w.count <= 3 && w.suffix(2) == ["lord", "mouse"] }
    /// Whether words so far can still become that: "Load m…", "OK, load mouse, st…".
    static func mayBeNearly(_ said: String) -> Bool {
        var w = Language.norm(said).split(separator: " ").map(String.init)
        if let g = w.first, greetings.contains(g) { w.removeFirst() }
        let n = w.joined(separator: " ")
        return nearly.contains { $0.hasPrefix(n) || n.hasPrefix($0 + " ") }
    }
    /// What comes behind its name, or behind the whole phrase, however little that is. Nil when it doesn't begin with one.
    static func behindTheName(_ said: String) -> String? {
        for p in [phrase, "Hey LordMouse"] {
            let all = words(p), name = all.dropFirst().joined(separator: " ")
            if starts(said, with: p) { return rest(said, after: p) }
            if all.count > 1, starts(said, with: name, also: []) { return rest(said, after: name, also: []) }
        }
        return nil
    }
    static func trimmed(_ s: some StringProtocol) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters)) }

    /// What words said in a conversation ask for when they call LordMouse by name, first or last: "stop" for "Hey LordMouse, stop",
    /// "LordMouse, stop" and "stop, LordMouse". Nothing is left of the name by itself. Nil when it is only talked about, like
    /// "LordMouse is great" and "open LordMouse". A name of the person's own can be somebody's cat: without "Hey" it counts only
    /// with something to do. `busy`: whether a task runs, which a stop in the middle of other talk would be for.
    public static func called(_ said: String, busy: Bool) -> String? { called(said, by: phrase, learnt: learnt, busy: busy) }

    static func called(_ all: String, by phrase: String, learnt: [String], busy: Bool) -> String? {
        let said = all.trimmingCharacters(in: .whitespacesAndNewlines)
        func holds(_ s: String) -> Bool { Talk.holdsBack(s) || Talk.wantsNothing(s) }
        // "LordMouse, please" is its name and nothing more.
        func asked(_ s: String) -> String { Meant.addsNothing(s) ? "" : s }
        func marked(_ s: Substring) -> Bool { s.last { !$0.isWhitespace }.map { !$0.isLetter && !$0.isNumber } ?? false }
        // It answers to its real name too, whatever else it is called.
        for (phrase, learnt) in [(phrase, learnt), ("Hey LordMouse", [])] {
            let own = isOwn(phrase), all = words(phrase)
            if all.count < 2 { continue }
            let name = all.dropFirst().joined(separator: " ")
            // What is left of "Stop, LordMouse" when the voice paused in it. As a request "load mouse" says nothing.
            if own, let r = afterNearly(said), Meant.addsNothing(r) { return "" }
            if starts(said, with: name, also: []) {
                let left = rest(said, after: name, also: [])
                let comma = said.range(of: left, options: .backwards).map { marked(said[..<$0.lowerBound]) } ?? marked(said[...])
                func request() -> Bool { Meant.orders(left) || (Language.isQuestion(left) && Meant.byWords(left) >= .likely) }
                if left.isEmpty || holds(left) || (own && (comma || Talk.saysYes(left) || request())) || (!own && comma && request()) { return asked(left) }
            } else if starts(said, with: phrase, also: learnt) { return asked(rest(said, after: phrase, also: learnt)) }
            // At the end. "Load mouse" there is the name only after a word that holds it back, as it is at the beginning.
            // Only the last few words can be it, however long they talked before.
            var tried = 0
            for i in said.indices.dropFirst().reversed() where !isInWord(said, i) {
                if tried == all.count + 6 { break }
                tried += 1
                let end = String(said[i...]), named = words(end).joined(separator: " ") == name
                if !named, !(own && nearly.contains(Language.norm(end))) { continue }
                let left = trimmed(said[..<i])
                let asks = named && ((own && (Talk.saysYes(left) || marked(said[..<i]))) || (marked(said[..<i]) && Meant.orders(left)))
                if holds(left) || asks || (own && Meant.addsNothing(left)) { return asked(left) }
            }
            // In the middle of other talk, or of a video, nothing but a stop counts: "… and then he went home, hey LordMouse, stop, and …".
            if busy, afterTheName(said, phrase, learnt).contains(where: Talk.beginsWithStop) { return "stop" }
        }
        return nil
    }
    private static func isInWord(_ s: String, _ i: String.Index) -> Bool { let c = s[s.index(before: i)]; return c.isLetter || c.isNumber }

    /// What follows the name, each time that it is said, wherever that is.
    static func afterTheName(_ said: String, _ phrase: String, _ learnt: [String]) -> [String] {
        let own = isOwn(phrase), name = words(phrase).dropFirst().joined(separator: " ")
        if name.isEmpty { return [] }
        return said.indices.filter { (said[$0].isLetter || said[$0].isNumber) && ($0 == said.startIndex || !isInWord(said, $0)) }.compactMap { i in
            let s = String(said[i...]), head = s.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: false).prefix(9).joined(separator: " ")
            // Of what comes after each word only the beginning can be the name.
            if own, let r = afterNearly(s) { return r }
            if starts(head, with: name, also: []) { return rest(s, after: name, also: []) }
            return starts(head, with: phrase, also: learnt) ? rest(s, after: phrase, also: learnt) : nil
        }
    }

    /// Whether the newest words of somebody who talks on (`now`) tell LordMouse to stop, by name. `before`: what was said before them.
    /// `breath`: whether a breath comes after them. Without it a "stop" at their end may be half of "stop the music", and the next words tell.
    static func stopsByName(_ before: String, _ now: String, breath: Bool) -> Bool { stopsByName(before, now, breath: breath, phrase, learnt) }
    static func stopsByName(_ before: String, _ now: String, breath: Bool, _ phrase: String, _ learnt: [String]) -> Bool {
        // The name can begin before the newest words, and end in them. What was said earlier than that has no part in it.
        let early = before.split(whereSeparator: \.isWhitespace).suffix(12).joined(separator: " "), (all, from) = Talk.joined(early, now, fresh: true)
        // Most talk has nothing like the name in it, and then there is nothing to work out.
        guard [phrase, "Hey LordMouse"].contains(where: { mentions(all, $0, learnt) }) else { return false }
        func called(_ s: String) -> String? { Self.called(s, by: phrase, learnt: learnt, busy: false) }
        // "Stop | LordMouse", and "stop, LordMouse" in one breath.
        if breath, called(now).map(Talk.saysStop) ?? false { return true }
        if from > 0, called(now) == "", Talk.stopAfter("", String(all.prefix(from)).trimmingCharacters(in: CharacterSet(charactersIn: " ,")), fresh: true) == "" { return true }
        return [(phrase, learnt), ("Hey LordMouse", [])].contains { p, l in afterTheName(all, p, l).contains { Talk.beginsWithStop($0) && (breath || !Talk.tellsToStop($0)) } }
    }
    private static func mentions(_ said: String, _ phrase: String, _ learnt: [String]) -> Bool {
        let t = words(said).joined(), n = Language.norm(said)
        return t.contains(words(phrase).dropFirst().joined()) || (isOwn(phrase) && nearly.contains(where: n.contains)) || learnt.contains { t.contains(words($0).joined()) }
    }

    /// Whether they want LordMouse itself out of the way: "close LordMouse", "turn yourself off". "Close, LordMouse" would otherwise be
    /// "close", which is for the window in front of them.
    public static func closesIt(_ said: String) -> Bool { closesIt(said, phrase) }
    static func closesIt(_ said: String, _ phrase: String) -> Bool {
        let polite: Set<String> = ["please", "can", "could", "would", "will", "you", "now", "just", "ok", "okay", "hey", "the", "and"]
        var t = " \(words(said).joined(separator: " ")) "
        for name in [words(phrase).dropFirst().joined(separator: " "), "lord mouse", "yourself"] where !name.isEmpty { t = t.replacingOccurrences(of: " \(name) ", with: " itself ") }
        var all = t.split(separator: " ").map(String.init).filter { !polite.contains($0) }
        if all.count > 2, ["app", "panel", "window", "program"].contains(all.last!), all[all.count - 2] == "itself" { all.removeLast() }
        return ["close itself", "quit itself", "exit itself", "hide itself", "dismiss itself", "end itself", "shut itself", "shut itself down", "shut down itself", "turn itself off", "turn off itself", "switch itself off", "switch off itself", "close itself down"].contains(all.joined(separator: " "))
    }
}
