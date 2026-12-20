import Foundation

/// Words that come while LordMouse talks: its own voice in the microphone, or the person who doesn't wait for the end of an answer.
extension Talk {
    /// Whether words heard over LordMouse's own voice are the person's all the same: enough of them, and hardly any that it says itself.
    /// Strict, as its own words, misheard, would else be taken for a request.
    public static func isTheirs(_ heard: String, over speaking: String) -> Bool {
        if speaking.isEmpty || isEcho(heard, of: speaking) { return false }
        let h = Language.norm(heard), joined = Words.plain(heard)
        // No spaces to go by in Japanese, Korean and Chinese.
        if RiskWords.isJoined(joined) {
            let c = Array(joined), s = Words.plain(speaking)
            guard c.count >= 6 else { return false }
            let pairs = (0..<(c.count - 1)).map { String(c[$0...($0 + 1)]) }
            return pairs.filter { s.contains($0) }.count * 5 <= pairs.count
        }
        let said = Set(Language.norm(speaking).split(separator: " ").map(String.init)), words = h.split(separator: " ").map(String.init)
        // One that differs in a letter or two is most likely one of its own that was misheard. Little words are in everything it says.
        let own = words.filter { w in said.contains(w) || (w.count > 3 && said.contains { abs($0.count - w.count) < 3 && Apps.distance(w, $0) * 3 <= w.count }) }
        return words.count - own.count >= 3 && own.count * 3 <= words.count
    }
    /// The person's part of a phrase that LordMouse's own voice may have begun: "open Calculator instead" of "The report has nine pages open
    /// Calculator instead". Nil when it is all its own, or too little to tell.
    public static func theirs(_ heard: String, over speaking: String) -> String? {
        if isTheirs(heard, over: speaking) { return heard }
        let w = heard.split(whereSeparator: \.isWhitespace).map(String.init), own = Set(Language.norm(speaking).split(separator: " ").map(String.init))
        guard w.count > 4 else { return nil }
        for i in 2..<(w.count - 2) where !own.contains(Language.norm(w[i])) {
            let rest = w[i...].joined(separator: " ")
            if isEcho(w[..<i].joined(separator: " "), of: speaking), isTheirs(rest, over: speaking) { return rest }
        }
        return nil
    }
    /// Whether somebody said yes while LordMouse was still talking. It never counts, since it may be LordMouse's own voice, but whoever
    /// said it should know that.
    public static func yesOver(_ heard: String, _ speaking: String) -> Bool {
        if isYes(heard) { return !isEcho(heard, of: speaking) }
        // "Send the message? Yes": its question, and their answer to it.
        let w = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        guard w.count > 1, let last = w.last, isYes(last), !(" " + Language.norm(speaking) + " ").contains(" " + Language.norm(last) + " ") else { return false }
        return isEcho(w.dropLast().joined(separator: " "), of: speaking)
    }

    // MARK: a yes or a no while it reads out a question

    /// What people begin with before they answer.
    private static let leadIns: Set<String> = ["um", "uh", "oh", "ah", "hmm", "well", "ok", "okay", "please"]
    /// Whether one word is a yes, or a no, in English or the person's languages.
    static func yesOrNo(_ w: String) -> Bool? {
        func among(_ english: Set<String>, _ words: KeyPath<Words, [String]>, _ tongue: KeyPath<Tongue, [String]>) -> Bool {
            english.contains(w) || Words.own.contains { $0.spaced && $0[keyPath: words].contains { Words.plain($0) == w } } || Tongue.own.contains { $0[keyPath: tongue].contains { Words.plain($0) == w } }
        }
        return w.isEmpty ? nil : among(["no", "nope", "nah"], \.no, \.no) ? false : among(["yes", "yeah", "yep", "yup"], \.yes, \.yes) ? true : nil
    }
    private static func split(_ s: String) -> [String] { Words.plain(s).split(separator: " ").map(String.init) }
    /// The yes or the no that words begin with.
    public static func firstAnswer(_ said: String) -> Bool? { split(said).first { !leadIns.contains($0) }.flatMap(yesOrNo) }
    public static func beginsWithAnAnswer(_ said: String) -> Bool { isYes(said) || onlyNo(said) || isNotYet(said) || firstAnswer(said) != nil }
    /// Too unsure to be taken for a yes. 0: the recogniser doesn't tell.
    public static func unsureAnswer(_ said: String, sure: Float) -> Bool { sure > 0 && sure < sureYes && !isNo(said) && firstAnswer(said) != false }

    /// The answer somebody gives while LordMouse is still talking: "yes", a no in their words, or all they said when they began with one of
    /// these. It approves nothing risky, since it may be LordMouse's own voice after all.
    /// `speaking`: all that LordMouse says. `near`: what it was reading at that moment.
    public static func answerOver(_ all: String, over speaking: String, near: String) -> String? {
        let heard = Wake.called(all, busy: true) ?? all, w = split(heard)
        if isYes(heard) || onlyNo(heard), !isEcho(heard, of: near) { return isYes(heard) ? "yes" : heard }
        guard let (at, begins) = answerAt(w, speaking, near) else { return yesOver(heard, speaking) ? "yes" : nil }
        let word = yesOrNo(w[at]) == true ? "yes" : "no"
        if at + 1 == w.count { return word }
        // "Yes, read that one": all of it, as people answer in the words of the question.
        if begins { return heard }
        // After LordMouse's own words, which may go on after it. Anything else that follows is theirs, and may take the yes back.
        return (" " + split(speaking).joined(separator: " ") + " ").contains(" " + ([w[at - 1]] + w[(at + 1)...]).joined(separator: " ")) ? word : nil
    }
    /// Whether somebody answers while LordMouse is still talking, whatever else they say. Then it need not read on.
    public static func cutsIn(_ heard: String, over speaking: String, near: String) -> Bool { answerOver(heard, over: speaking, near: near) != nil || answerAt(split(heard), speaking, near) != nil }

    /// Where there is a yes or a no of the person's, and whether they began with it. Else nothing but LordMouse's words may stand before it:
    /// "I told him no" is no answer.
    private static func answerAt(_ w: [String], _ speaking: String, _ near: String) -> (Int, Bool)? {
        let s = split(speaking)
        for i in w.indices where yesOrNo(w[i]) != nil {
            let before = w[..<i], begins = before.allSatisfy(leadIns.contains)
            // By itself there is only what LordMouse was reading just then to go by. Else the words beside it tell.
            let own = w.count == 1 ? isEcho(w[0], of: near) : isItsOwn(w, i, begins, s)
            if !own, begins || isEcho(before.joined(separator: " "), of: speaking) { return (i, begins) }
        }
        return nil
    }
    /// Whether a word heard among others is LordMouse's: it says that word, a longer one or one that sounds like it, beside the same words.
    /// When they began with it, that takes more: "No, send it to Rosa" isn't "to send it".
    private static func isItsOwn(_ w: [String], _ at: Int, _ begins: Bool, _ s: [String]) -> Bool {
        let it = w[at], after = Array(w[(at + 1)...])
        return s.indices.contains { j in
            let same = s[j] == it, longer = s[j].hasPrefix(it) || s[j].hasSuffix(it) || (it == "no" && s[j].hasPrefix("know"))
            guard same || longer || oneLetterApart(s[j], it) else { return false }
            if at > 0, j > 0, s[j - 1] == w[at - 1] { return true }
            // The last word heard may be half of one.
            func next(_ n: Int) -> Bool { !after.isEmpty && after.prefix(n).enumerated().allSatisfy { k, x in j + 1 + k < s.count && (s[j + 1 + k] == x || (k + 1 == after.count && s[j + 1 + k].hasPrefix(x))) } }
            if same {
                if next(1) { return true }
                // The word beside it can have been written down wrong. Then two of the next ones tell, side by side.
                let later = Array(s[(j + 1)..<min(j + 7, s.count)])
                return zip(after, after.dropFirst()).prefix(5).contains { a, b in zip(later, later.dropFirst()).contains { $0 == a && $1 == b } }
            }
            let enough = begins ? (longer ? 3 : 4) : 2
            return (!begins || after.count >= enough) && next(enough)
        }
    }
}
