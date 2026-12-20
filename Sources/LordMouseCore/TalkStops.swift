import Foundation

/// More ways to say "stop" than the word by itself: "cancel that", "can you stop now", "Oh my god, stop!", and a "stop" in the middle of what
/// other people say. Only for a task under way, a question about one, or LordMouse talking: anywhere else "cancel that" can be a request.
extension Talk {
    /// Said about the task itself while it runs, or in answer to a question.
    static let callOff: Set<String> = ["quit that", "quit this", "quit doing that", "quit doing this", "end that", "shut it down", "terminate", "terminate it", "terminate this", "terminate that", "dont do anything", "dont do anything else", "dont do anything more", "dont do anything yet",
        "dont go on", "dont continue", "dont carry on", "dont keep going", "dont proceed", "no more", "thatll do", "that will do", "ive had enough", "i have had enough", "i changed my mind", "ive changed my mind", "i have changed my mind", "changed my mind",
        "forget about it", "forget about that", "drop it", "drop that", "leave it alone", "leave that", "leave that alone", "leave this", "quit", "exit", "never mind that", "never mind it", "nevermind that", "scrap that", "scrap it", "scratch that", "end it", "end this",
        "kill it", "abort it", "cancel all of it", "cancel all that", "cancel all of that", "cancel all this", "cancel the lot", "cancel that", "cancel it", "cancel this", "cancel everything", "cancel all", "cancel it now", "cancel that now", "cancel the task", "dont do that", "dont do this", "forget it", "forget that",
        "leave it", "abort that", "cancel this task", "cancel the whole thing", "abort the task", "call it off", "quit it", "knock it off", "cut it out"]
    /// The ones that are about all of it, and not only about the step LordMouse is asking about.
    static let allOff: Set<String> = ["cancel all of it", "cancel all that", "cancel all of that", "cancel all this", "cancel the lot", "quit", "exit", "end it", "kill it", "cancel everything", "cancel all", "cancel the task", "cancel this task", "cancel the whole thing", "abort the task"]
    /// The ones that people say to each other as often, at the table or about what they want. With others talking they are asked about.
    static let mild: Set<String> = ["no more", "thatll do", "that will do", "ive had enough", "i have had enough", "i changed my mind", "ive changed my mind", "i have changed my mind", "changed my mind"]
    /// What a phrase that only asks it to stop is made of: "can you stop now", "stop what you're doing", "that's enough". Any other word
    /// makes it a request or a change: "stop the music", "stop at page three", "that's not enough".
    static let stopping: Set<String> = ["stop", "enough", "halt", "abort", "terminate"]
    static let aroundStop: Set<String> = ["instant", "typing", "clicking", "scrolling", "of", "mission", "completely", "make", "wait", "reading", "it", "now", "please", "you", "can", "could", "would", "will", "just", "ok", "okay", "right", "that", "this", "thats", "is", "there", "here", "everything", "all", "already", "no",
        "i", "said", "told", "doing", "what", "youre", "are", "want", "need", "to", "have", "should", "must", "working", "talking", "listening", "hey", "so", "for", "me", "immediately", "oh", "god", "thank", "thanks", "and"]
    /// Sends it away. While it works this stops the task.
    static let away: Set<String> = ["go away", "leave me alone", "leave us alone", "go to sleep", "get lost", "go away now", "leave me alone now"]
    /// What people say in front of a "stop" that is meant as one: "please stop", "can you stop that", "I said stop".
    private static let lead = ["please ", "just ", "now ", "hey ", "ok ", "okay ", "no ", "oh ", "my god ", "god ", "right ", "wait ", "hold on ", "so ", "um ", "uh ", "well ", "alright ", "all right ", "can you ", "could you ", "would you ", "will you ", "you must ", "you have to ", "i said ", "i want you to "]
    private static func afterLead(_ n: String) -> String {
        var t = n
        while let l = lead.first(where: t.hasPrefix) { t = String(t.dropFirst(l.count)) }
        return t
    }

    // MARK: small pieces

    /// "Stop, stop, stop" is "stop". Never so for a yes: "yes, yes, yes" is how people talk to each other.
    static func once(_ t: String) -> String {
        let w = t.split(whereSeparator: \.isWhitespace).map(String.init), n = w.map(Language.norm)
        guard w.count > 1 else { return t }
        for size in 1...(w.count / 2) where w.count % size == 0 && (size..<w.count).allSatisfy({ n[$0] == n[$0 % size] }) { return w[..<size].joined(separator: " ") }
        return t
    }
    /// One word taken off that people put around such words without meaning more by it: "okay, cancel that, bro". Never off a yes.
    private static func peel(_ n: String) -> String? {
        if let b = ["actually ", "um ", "umm ", "uh ", "uhm ", "er ", "hmm ", "sorry ", "all right ", "ok ", "okay ", "alright ", "right ", "so ", "well ", "oh ", "hey ", "now ", "just ", "please "].first(where: n.hasPrefix) { return String(n.dropFirst(b.count)) }
        return [" sorry", " already", " man", " bro", " dude", " buddy", " mate", " yaar", " bhai", " boss", " please", " okay", " ok", " alright", " now", " then", " thanks", " thank you"].first(where: n.hasSuffix).map { String(n.dropLast($0.count)) }
    }
    /// All of them taken off.
    static func bare(_ n: String) -> String { var t = n; while let p = peel(t) { t = p }; return t }
    /// Whether it is one of a list's phrases, with or without what people put around it. "Not now, man": its own "now" stays.
    static func isBare(_ list: Set<String>, _ n: String) -> Bool {
        var t: String? = n
        while let x = t { if list.contains(x) { return true }; t = peel(x) }
        return false
    }
    static func fits(_ n: String, _ pattern: String) -> Bool { n.range(of: pattern, options: .regularExpression) != nil }
    static func words(_ n: String) -> [String] { n.split(separator: " ").map(String.init) }

    /// What stands between commas and full stops, with where each one ends and whether a sentence ends with it.
    struct Piece { let text: String; var to: Int, ends: Bool }
    private static let breaks: Set<Character> = [",", ".", "!", "?", ";", ":", "…", "–", "—", "，", "、", "。", "！", "？", "،", "।", "؟"]
    private static let endings: Set<Character> = [".", "!", "?", "…", "。", "！", "？", "।", "؟"]
    static func pieces(_ c: [Character]) -> [Piece] {
        var out: [Piece] = [], from = 0
        func add(_ to: Int, _ ends: Bool) {
            let bit = c[from..<to]
            if bit.contains(where: { $0.isLetter || $0.isNumber }) {
                out.append(Piece(text: String(bit).trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: marks), to: to, ends: ends))
            } else if !out.isEmpty { out[out.count - 1].to = to; out[out.count - 1].ends = out.last!.ends || ends }
            from = to
        }
        for (i, x) in c.enumerated() where breaks.contains(x) { add(i + 1, endings.contains(x)) }
        if from < c.count { add(c.count, false) }
        return out
    }
    private static let marks = CharacterSet(charactersIn: ",.!?;:…–—，、。！？،।؟").union(.whitespacesAndNewlines)
    static func parts(_ said: String) -> [String] { pieces(Array(said)).map(\.text) }
    private static func after(_ c: [Character], _ to: Int) -> String { String(c[to...]).trimmingCharacters(in: .whitespacesAndNewlines) }

    // MARK: is it a stop?

    /// "Can you stop it now", "stop stop stop".
    static func onlyStops(_ key: String) -> Bool {
        let n = key.replacingOccurrences(of: "the task", with: "it").replacingOccurrences(of: "the conversation", with: "it").replacingOccurrences(of: "at once", with: "now").replacingOccurrences(of: "hold on", with: "wait").replacingOccurrences(of: "my god", with: "god")
        let w = words(n)
        // "Stop it! Stop it! Stop it! Stop it! Stop!" is as long as they want it to be.
        return (w.count < 9 || (w.count < 40 && Set(w).count * 3 <= w.count)) && w.contains(where: stopping.contains) && w.allSatisfy { stopping.contains($0) || aroundStop.contains($0) }
    }
    /// "Stop the current task", "cancel my request", "end this job": what LordMouse is doing. Not "cancel the print job", "the other task"
    /// or "kill the process", which are about something on screen.
    static func namesTask(_ key: String) -> Bool {
        let n = bare(key)
        return fits(n, #"^(?:stop|cancel|end|kill|quit|abort|drop|halt|forget|scrap|terminate|interrupt|exit)(?: (?:doing|working on|with|about))? (?:this|the|that|your|my|all)(?: (?:current|whole|entire|running|last|the|of|your|my|this))* (?:task|tasks|request|requests|job|jobs|work|process|operation|thing|action|command)(?: (?:immediately|completely|already))?$"#)
            && !(n.hasPrefix("kill") && n.hasSuffix("process"))
    }
    /// The same while there is a task, or a question about one: "stop task", "end task".
    static func endsTask(_ key: String) -> Bool { namesTask(key) || fits(bare(key), #"^(?:stop|cancel|end|quit|abort|halt|terminate) (?:current |last )?(?:task|job|request)(?: immediately)?$"#) }

    /// Whether a phrase comes to "stop" with something else around it: "Oh my god, stop!", "Wait, stop", "Stop, that's wrong". Not "when
    /// the song ends, stop" and "he said: stop", which are about another moment or somebody else.
    static func stopsAmong(_ said: String) -> Bool {
        let c = Array(said), p = pieces(c)
        guard p.count > 1, let first = p.first?.text, let last = p.last?.text else { return false }
        // "I told you to stop!" is one as well. Not "it should stop now" and "what stop is this?"
        func about(_ n: String) -> Bool { !n.contains("enough") && ["it", "what", "that", "this", "is", "there", "are"].contains(words(n).first ?? "") }
        func stop(_ s: String) -> Bool { let n = key(s); return isStop(s) || (onlyStops(n) && !about(n)) }
        if stop(last) {
            let before = p.dropLast(), w = Set(words(key(before.map(\.text).joined(separator: " "))))
            let later = !w.isDisjoint(with: ["when", "whenever", "if", "after", "until", "till", "then", "once", "before", "unless", "while"])
            let told = !w.isDisjoint(with: ["said", "says", "say", "told", "tell", "asked"]) && !w.contains("i")
            // "Send it to Anna. Stop!" calls it off. "Music. Stop." is about the music, and the last of several steps is a step.
            let apart = before.last!.ends
            func asks(_ s: String) -> Bool { Meant.byWords(s) >= .likely && !Meant.complains(s) }
            func step(_ s: String) -> Bool { Meant.afterAStop(s, Meant.byWords(s)) >= .likely && !Meant.complains(s) }
            let fine = apart || before.count == 1 ? !(asks(before.last!.text) && !Meant.orders(before.last!.text)) : !before.contains { step($0.text) }
            if !later, !told, fine { return true }
        }
        // What follows it asks for nothing: "Stop, I didn't say that."
        return stop(first) && p.dropFirst().allSatisfy { stop($0.text) || isNo($0.text) || asksNothingMore($0.text) }
    }
    private static func asksNothingMore(_ s: String) -> Bool { Meant.complains(s) || Meant.byWords(s) < .unsure }
    /// Whether all a phrase does is tell LordMouse to stop, in as many words as it takes.
    static func allStops(_ said: String) -> Bool { onlyStops(key(once(said))) || stopsAmong(said) }
    /// The word itself, with nothing around it.
    static func loneStop(_ said: String) -> Bool { let s = once(said); return stop.contains(key(s)) || anywhere(s, \.stop, \.stop) }
    static func isStop(_ said: String) -> Bool { loneStop(said) || stop.contains(bare(key(once(said)))) }
    static func callsOff(_ said: String) -> Bool {
        let n = key(once(said)).replacingOccurrences(of: "do not ", with: "dont ")
        return isBare(callOff, n) || isBare(away, n) || endsTask(n) || allStops(said) || afterWait(said).map { isStop($0) || callsOff($0) } ?? false
    }
    /// Whether words tell a task to stop, and are nothing else: "stop", "stop it now", "cancel that". Not a "no" or "leave it", which people
    /// say to each other about all kinds of things, nor "be quiet", which children are told.
    public static func saysStop(_ said: String) -> Bool {
        let n = key(once(said))
        return isStop(said) || allStops(said) || endsTask(n) || (callsOff(said) && ["cancel", "abort"].contains(where: bare(n).hasPrefix))
    }
    /// Whether a no to a question is a "stop", which is meant for the whole task and not only for what was asked.
    public static func stopsAll(_ said: String) -> Bool {
        let s = once(said), n = key(s)
        return allStops(said) || anywhere(s, \.stop, \.stop) || onlyStops(bare(n)) || isBare(allOff, n) || isBare(away, n) || endsTask(n) || isQuiet(said)
    }
    /// Whether words are a stop that people say to each other as often: "no more", "I changed my mind".
    public static func mildlyStops(_ said: String) -> Bool { isBare(mild, key(said)) }
    /// Whether words tell to stop, and do nothing else: "stop", "please stop it now", "can you stop that". Not "you should stop" and "what stop
    /// is this?", which are about something, nor "that's enough" and "never mind", which people say to each other as often.
    static func tellsToStop(_ said: String) -> Bool {
        let s = once(said), n = key(s), first = words(afterLead(n)).first ?? ""
        return !n.contains("mind") && !n.contains("enough") && (loneStop(s) || ((stop.contains(bare(n)) || onlyStops(n)) && (stopping.contains(first) || first == "cancel")))
    }

    // MARK: a stop in the middle of other talk

    /// A "stop" with other talk before it, while a task runs: "He told me yesterday. Stop! And then we went home." Gives what was said after
    /// it. People go on talking and a film plays on, and then this is all there is to hear of it. Not "he said: stop", "when the song ends,
    /// stop", or one step of several: "Open the recorder. Stop. Save it." And "No, stop. Use the blue one." is a change of plan.
    public static func stopInside(_ said: String) -> String? { stopPast(said, 0, fresh: false) }

    /// Whether the words right before a breath belong to the "stop" after it, and it is none for LordMouse: "he told me to | stop", "and she
    /// was like | stop". Somebody else can have broken off after any word, so less than that never keeps one from counting: one that is
    /// missed is worse than one too many.
    private static func quotes(_ last: String) -> Bool {
        let w = words(key(last))
        guard let end = w.last else { return false }
        let before = w.count > 1 ? w[w.count - 2] : ""
        // "I said | stop!" and "I told you | stop!" are for LordMouse.
        if w.contains("i"), ["said", "say", "saying", "you"].contains(end) { return false }
        // "He told me | stop". Not "and he told the".
        return ["said", "says", "say", "saying", "shouted", "shouts", "shouting", "yelled", "screamed", "like", "goes", "called", "word", "reads", "wrote", "writes", "spelled", "means", "asked", "asks"].contains(end)
            || (["me", "you", "him", "her", "us", "them", "everyone", "everybody", "someone", "somebody", "it"].contains(end) && ["told", "tell", "tells", "telling", "asked", "asks"].contains(before))
    }
    /// The same for words that a stop said twice has nothing to do with any more: "the bus | stop", "when the song ends | stop".
    private static func takesAStop(_ last: String) -> Bool {
        var w = words(key(last))
        if waitsForMore(w) { return true }
        // "It would just | stop."
        while w.count > 1, ["just", "ever", "really", "finally", "even", "simply", "always", "suddenly", "actually", "probably"].contains(w.last!) { w.removeLast() }
        let end = w.last ?? ""
        // "He told me to | stop", "I have to | stop". Not "and then we went to | stop!"
        let wants: Set<String> = ["told", "tell", "tells", "telling", "asked", "ask", "asks", "said", "want", "wants", "wanted", "need", "needs", "needed", "have", "has", "had", "got", "going", "trying", "try", "tried", "able", "supposed", "ought", "how", "when", "where", "time", "like", "hard", "yelled", "shouted", "begged", "warned"]
        return ["bus", "next", "last", "first", "full", "pit", "dont", "doesnt", "didnt", "wont", "wouldnt", "cant", "couldnt", "shouldnt", "never", "not", "will", "would", "should", "must", "might", "gonna", "lets", "cannot", "gotta", "can", "could", "may"].contains(end)
            || (end == "to" && w.dropLast().suffix(4).contains(where: wants.contains))
            || (w.count > 1 && ["make", "makes", "made", "making", "let", "letting"].contains(w[w.count - 2]) && ["him", "her", "it", "them", "me", "us", "you", "that", "this"].contains(end))
    }
    /// Without the words people begin with that say nothing about what follows: "and then", "so".
    private static func begun(_ w: [String]) -> [String] { Array(w.drop { ["and", "so", "but", "then", "please", "ok", "okay", "well", "now", "or", "also"].contains($0) }) }
    /// Whether words wait for what comes after them: "when the song ends", "if it gets too hot". Not "when we got there it was closed", which
    /// tells of something that is over.
    private static func waitsForMore(_ all: [String]) -> Bool {
        let w = begun(all)
        let past: Set<String> = ["went", "told", "said", "saw", "got", "came", "took", "did", "was", "were", "had", "heard", "thought", "knew", "met", "bought", "ate", "left", "made", "gave", "found", "began", "ran", "spoke", "wrote", "sat", "stood", "lost", "paid", "sent", "kept", "felt", "brought", "didnt"]
        // "Once it's loaded" is still to come.
        let still: Set<String> = ["is", "its", "are", "has", "have", "thats", "theyre", "youre", "get", "gets", "be", "been", "hes", "shes"]
        func over(_ i: Int) -> Bool { past.contains(w[i]) || (w[i].count > 4 && w[i].hasSuffix("ed") && !w[i].hasSuffix("eed")) }
        return ["when", "whenever", "if", "after", "until", "till", "once", "before", "unless", "while"].contains(w.first ?? "") && w.count < 9 && !w.indices.dropFirst().contains { over($0) && !still.contains(w[$0 - 1]) }
    }

    // What plays, which "music … stop" is about.
    private static let plays: Set<String> = ["music", "song", "songs", "video", "film", "movie", "radio", "podcast", "timer", "alarm", "recording", "spotify", "youtube"]
    private static let tells: Set<String> = ["said", "says", "say", "saying", "told", "tell", "tells", "telling", "asked", "asks", "shouted", "shouts", "shouting", "yelled", "screamed", "like", "goes", "called", "word", "reads", "wrote", "writes", "spelled", "means"]
    private static let later: Set<String> = ["when", "whenever", "if", "after", "until", "till", "then", "once", "before", "unless", "while"]
    // Words that a "stop" after them belongs to: "I told him to | stop", "the bus | stop", "it won't | stop".
    private static let itsOwn: Set<String> = ["to", "the", "a", "an", "my", "your", "his", "her", "our", "their", "bus", "next", "last", "first", "full", "pit", "every", "another", "dont", "doesnt", "didnt", "wont", "wouldnt", "cant", "couldnt", "shouldnt", "never", "not", "will", "would", "should", "must", "might", "i", "we", "they", "he", "she", "lets", "gonna", "and"]
    // "Did the rain | stop?"
    private static let asksWith: Set<String> = ["did", "does", "do", "will", "would", "can", "could", "is", "are", "has", "have", "had", "shall", "should", "why", "how", "when", "where", "what", "which"]

    /// The same for the first stop that ends further on than `from`, where the newest words begin. What was said before them was looked at
    /// already, and only tells what the stop is about. `fresh`: they were said after a breath.
    private static func stopPast(_ said: String, _ from: Int, fresh: Bool) -> String? {
        let c = Array(said), p = pieces(c)
        guard p.count > 1 else { return nil }
        func asks(_ s: String) -> Bool { Meant.byWords(s) >= .likely && !Meant.complains(s) }
        func step(_ s: String) -> Bool { Meant.afterAStop(s, Meant.byWords(s)) >= .likely && !Meant.complains(s) }
        func counts(_ i: Int) -> Bool {
            let last = p[i - 1].text, next = i + 1 < p.count ? p[i + 1].text : nil, w = words(key(last))
            // What stands before it in the same sentence, and was said in the same breath: "If it gets too hot, stop."
            let same = Array(p[((p[..<i].lastIndex { $0.ends || (fresh && $0.to <= from) }).map { $0 + 1 } ?? 0)..<i])
            // "He said: stop", "and she was like, stop". After a full stop only when that is what the sentence ends with.
            // Right after a breath the words before it are a sentence of their own, whatever sign the recogniser put there.
            let breath = fresh && from > 0 && p[i - 1].to <= from
            let told = breath ? quotes(last) : w.suffix(same.isEmpty ? 2 : 4).contains(where: tells.contains) && !w.contains("i")
            let twice = tellsToStop(last) || next.map(tellsToStop) ?? false
            // Said twice, it is meant, whatever came before.
            var its = false
            if !twice {
                if breath { its = takesAStop(last) || (String(c[..<p[i].to]).trimmingCharacters(in: .whitespaces).hasSuffix("?") && asksWith.contains(begun(w).first ?? "")) }
                else {
                    // "When the song | ends, stop."
                    let overABreath = !same.isEmpty && fresh && (p[..<i].last { $0.to <= from }).map { waitsForMore(words(key(([$0.text] + same.map(\.text)).joined(separator: " ")))) } ?? false
                    its = same.contains { words(key($0.text)).contains(where: later.contains) } || itsOwn.contains(w.last ?? "") || overABreath
                }
            }
            // "Can you | stop?" is one, as it is without the breath.
            if told || its, !(breath && tellsToStop("\(last) \(p[i].text)")) { return false }
            // Either nothing after it asks for anything, or it is a sentence of its own in the middle of other talk.
            let quiet = p[(i + 1)...].allSatisfy { tellsToStop($0.text) || isNo($0.text) || asksNothingMore($0.text) }
            let apart = (p[i - 1].ends || breath) && p[i].ends && !p[..<i].allSatisfy { isNo($0.text) || tellsToStop($0.text) || isPause($0.text) || isNoise($0.text) }
            // "Music. Stop." is about the music. "Louder" and a breath, then "stop!", isn't.
            let thing = w.count < 3 && (breath ? w.contains(where: plays.contains) : asks(last) && !Meant.orders(last))
            let steps = !breath && ((Meant.orders(last) && next.map(Meant.orders) ?? false) || (same.count > 1 && same.contains { step($0.text) }))
            return (quiet || apart) && !thing && !steps
        }
        guard let i = (1..<p.count).first(where: { p[$0].to > from && tellsToStop(p[$0].text) && counts($0) }) else { return nil }
        // "Stop, stop, stop!" is one.
        return after(c, p[(i..<p.count).prefix { tellsToStop(p[$0].text) }.last ?? i].to)
    }

    /// What was said before, without its last words when `now` begins with them. Two looks at what somebody says can overlap a little.
    private static func lessOverlap(_ before: String, _ now: String) -> String {
        let b = before.split(whereSeparator: \.isWhitespace), n = now.split(whereSeparator: \.isWhitespace).map { key(String($0)) }.filter { !$0.isEmpty }
        let k = stride(from: min(n.count, b.count, 3), to: 0, by: -1).first { k in b.suffix(k).map { key(String($0)) } == Array(n.prefix(k)) } ?? 0
        return b.dropLast(k).last.map { String(before[..<$0.endIndex]) } ?? ""
    }
    /// Both as one, and where the newest words begin in it. `fresh`: a breath came before the newest, so they are heard for the first time,
    /// and "Stop!" after "Stop!" is one more.
    static func joined(_ before: String, _ now: String, fresh: Bool) -> (all: String, from: Int) {
        var b = fresh ? before : lessOverlap(before, now)
        while let l = b.last, " .,…".contains(l) { b.removeLast() }
        let now = now.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.isEmpty { return (now, 0) }
        let mark = "!?।。！？".contains(b.last!) ? " " : fresh ? ". " : ", "
        return (b + mark + now, b.count + mark.count)
    }
    /// Whether the newest words of somebody who talks on (`now`) tell LordMouse to stop, and if so what follows the stop in them. `before`:
    /// what was said before them, which can make it something else: "I told him to | stop", "When the song ends | stop". `fresh`: see `joined`.
    public static func stopAfter(_ before: String, _ now: String, fresh: Bool) -> String? {
        let now = now.trimmingCharacters(in: .whitespacesAndNewlines), (all, from) = joined(before, now, fresh: fresh)
        if from > 0 { return stopPast(all, from, fresh: fresh) }
        // The first thing they say. "Stop, use the blue one" is a change of plan.
        let c = Array(now), p = pieces(c)
        if let k = p.indices.prefix(while: { tellsToStop(p[$0].text) }).last, p[(k + 1)...].allSatisfy({ tellsToStop($0.text) || isNo($0.text) || asksNothingMore($0.text) }) { return after(c, p[k].to) }
        return stopPast(now, 0, fresh: false)
    }

    /// What somebody says while a task runs, breath by breath. The recogniser gives all of it each time and rewrites what it gave before, so
    /// this goes by the words and not by how many letters there were.
    public struct Breaths: Sendable {
        private var before: [String] = []
        public init() {}
        /// The person took a breath after these words.
        public mutating func breath(_ all: String) { before = all.split(whereSeparator: \.isWhitespace).map(String.init) }
        /// What was said since the last breath.
        func newest(_ all: String) -> (before: String, now: String) {
            let w = all.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !before.isEmpty else { return ("", all) }
            // A word more or less may have come of it meanwhile: the last word before the breath tells where it was.
            let last = Language.norm(before.last!), n = before.count
            let at = [0, -1, 1, -2, 2].map { n + $0 }.first { $0 > 0 && $0 <= w.count && Language.norm(w[$0 - 1]) == last } ?? min(n, w.count)
            return (w[..<at].joined(separator: " "), w[at...].joined(separator: " "))
        }
        /// Whether the newest words tell LordMouse to stop, by themselves or by its name. `quiet`: they have stopped talking for a moment.
        /// Without it the "stop" at their end may be half of "stop by the shop".
        public func stops(_ all: String, quiet: Bool) -> Bool {
            let (before, now) = newest(all)
            if now.isEmpty { return false }
            if Wake.stopsByName(before, now, breath: quiet) { return true }
            guard let rest = Talk.stopAfter(before, now, fresh: true) else { return false }
            return quiet || !rest.isEmpty
        }
    }

    // MARK: what comes after a stop

    /// What follows a stop that is said first, as a clause of its own: "Open Calculator." of "Stop! Open Calculator." Nil when it doesn't begin
    /// with one, or nothing comes after it. "Stop the music" isn't one.
    static func afterFirstStop(_ said: String) -> String? {
        let c = Array(said), p = pieces(c)
        guard let last = p.indices.prefix(while: { isStop(p[$0].text) || onlyStops(key(once(p[$0].text))) }).last else { return nil }
        let rest = after(c, p[last].to)
        return rest.contains { $0.isLetter || $0.isNumber } ? rest : nil
    }
    /// What comes after a stop that is said first. "Oh no, wait, stop! No, not that one. Open Calculator." The words around it are about what
    /// is being stopped as well. Nil without a stop, or with nothing after it.
    public static func pastTheStop(_ said: String) -> String? {
        func idle(_ s: String) -> Bool { onlyNo(s) || plainlyWaits(s) || Meant.complains(s) || Meant.byWords(s) == .nothing }
        var rest = said, stopped = false
        while true {
            if let r = afterFirstStop(rest) { rest = r; stopped = true; continue }
            // "Oh my god" and "I told you" are only that in front of a stop.
            if let i = rest.firstIndex(where: { ",.!?;…，、。！？،।؟".contains($0) }) {
                let first = String(rest[..<i]), more = rest[rest.index(after: i)...]
                if idle(first) || (!stopped && saysStop(first + " stop")), more.contains(where: { $0.isLetter || $0.isNumber }) { rest = more.trimmingCharacters(in: .whitespaces); continue }
            }
            return stopped ? rest : nil
        }
    }
    /// Whether words begin with a stop, whatever comes after it: "stop", "please stop it now", "stop and then he said". Not "stop the music",
    /// nor "to stop".
    static func beginsWithStop(_ said: String) -> Bool {
        // What can follow a stop that is about what LordMouse does: "stop it", "stop what you're doing". Not "stop Spotify", "stop at page three"
        // and "stop adding them", which say what to do.
        let goesOn: Set<String> = ["it", "that", "this", "now", "please", "right", "everything", "immediately", "ok", "okay", "no", "there", "here", "doing", "what", "typing", "clicking", "scrolling", "working", "talking", "listening", "reading", "all", "already",
            "and", "but", "or", "so", "because", "then", "thats", "its", "i", "you", "we", "he", "she", "they", "stop", "wait"]
        guard let first = parts(said).first else { return false }
        if isStop(first) { return true }
        let n = key(first), w = words(afterLead(n))
        if let f = w.first, stopping.contains(f), f != "enough" {
            let rest = w.dropFirst().drop { aroundStop.contains($0) }.joined(separator: " ")
            if !rest.isEmpty, Meant.byWords(rest) >= .likely, !Meant.complains(rest) { return false }
            let next = words(n).drop { !stopping.contains($0) }.dropFirst().first
            return next == nil || goesOn.contains(next!)
        }
        // In other languages: "रुको और फिर …". There a "not" comes after its word: "रुको मत" is "don't stop".
        let s = first.split(whereSeparator: \.isWhitespace).map(String.init)
        let indian = first.unicodeScalars.first.map { (0x0900...0x0D7F).contains($0.value) } ?? false
        return (1...max(1, min(s.count, 3))).contains { k in
            guard k <= s.count else { return false }
            let start = s[..<k].joined(separator: " "), x = k < s.count ? s[k] : nil
            if indian { return anywhere(start, \.stop, \.stop) && !["मत", "नहीं", "ना", "न", "नको", "નહીં", "નહિ", "ના", "ਨਾ"].contains(x ?? "") }
            return theirs(start, \.stop, \.stop) && (x.map { ["und", "y", "e", "et", "en"].contains($0) } ?? true)
        }
    }
}
