import Foundation

/// Longer ways to say no, wait and go on, and which yes is one. A yes to something risky has to be plain and has to be the person's:
/// "yes, but not that one", an "okay" said to somebody else and a video that says "yes" approve nothing. A no always counts.
extension Talk {
    /// "Not yet": no to a question, and for a task under way a reason to wait, not to end it.
    static let notYet: [String] = ["not yet", "not now", "noch nicht", "todavía no", "aún no", "ainda não", "agora não", "pas encore", "pas maintenant", "non ancora", "non ora", "nog niet", "अभी नहीं", "まだ", "아직", "还没有", "还没"]
    /// A no in more words. People say these to each other as well, so they only count as the answer to a question.
    static let refusals: Set<String> = ["i dont think so", "no i dont think so", "skip it", "skip that", "skip this", "skip this one", "skip that one", "no need", "theres no need", "no theres no need", "negative", "not really", "no not really", "not today", "not this time", "maybe later", "please no", "god no",
        "i said no", "no i said no", "no way", "absolutely not", "of course not", "certainly not", "definitely not", "better not", "rather not", "id rather not", "id rather you didnt", "i dont want that",
        "i dont want it", "no i dont want that", "no i dont want it", "not that"]
    /// What was said before was for somebody else.
    static let notYouWords: Set<String> = ["im not talking to you", "i am not talking to you", "not talking to you", "im not speaking to you", "i wasnt talking to you", "i was not talking to you", "were not talking to you",
        "we are not talking to you", "we werent talking to you", "im talking to someone else", "im talking to somebody else", "that wasnt for you", "that was not for you", "it wasnt for you", "this isnt for you", "that isnt for you",
        "not for you", "not you", "no not you", "no that wasnt for you"]
    /// They want nothing, as an answer to "what can I do?".
    static let nothing: Set<String> = ["no more", "thatll do", "that will do", "nothing", "nothing else", "nothing more", "nothing right now", "nothing for now", "no nothing", "no nothing else", "nothing at all", "no thanks", "no thank you", "no im good", "im good", "no im fine"]
    /// The ones that can hardly be anything but a yes to LordMouse, in every language. All others, like "okay", "sure" and "go ahead",
    /// people say to each other all day long.
    static let plainYes: [String] = ["ya", "yes", "confirm", "ja", "jawohl", "bestätigen", "sí", "si", "confirmar", "confirma", "oui", "confirme", "confirmer", "हाँ", "हां", "sì", "conferma", "confermo", "はい", "イエス", "네", "예", "bevestig", "sim", "confirmo", "是", "是的", "确认",
        "હા", "હાજી", "યસ", "ਹਾਂ", "हो", "होय", "হ্যাঁ", "হাঁ", "ஆம்", "ஆமாம்", "అవును", "ہاں", "да", "نعم", "iya", "evet",
        "sí si us plau", "ano", "ναι", "kyllä", "כן", "da", "igen", "tak", "áno", "ใช่", "так", "vâng"]
    /// What a phrase can begin with to look like a yes without being one.
    private static let yesLike = yes.union(["yup", "alright", "all right", "go for it", "of course", "yes of course"])

    // MARK: in any language, or the person's own

    static func anywhere(_ said: String, _ words: KeyPath<Words, [String]>, _ tongue: KeyPath<Tongue, [String]>) -> Bool { says(said, [], words, anyLanguage: true) || Tongue.hasAnywhere(said, tongue) }
    static func theirs(_ said: String, _ words: KeyPath<Words, [String]>, _ tongue: KeyPath<Tongue, [String]>) -> Bool { says(said, [], words) || Tongue.has(said, tongue) }

    // MARK: no

    static func isNotYet(_ said: String) -> Bool {
        let p = Words.plain(said), n = key(said.replacingOccurrences(of: ",", with: ""))
        return notYet.contains { Words.plain($0) == p } || isBare(Set(notYet), n.hasPrefix("no ") ? String(n.dropFirst(3)) : n)
    }
    /// Whether it is a no and nothing more, which people say to each other all the time. "Cancel" isn't.
    public static func onlyNo(_ said: String) -> Bool { isNo(said) && !isStop(said) && !callsOff(said) }
    /// Whether words can be nothing but a no, whoever else is talking: "no", "stop", "cancel that".
    public static func plainlyNo(_ said: String) -> Bool { isNo(said) || stopsAll(said) || callsOff(said) || isNotYet(said) || soundsLikeStop(key(said)) }
    /// Whether it is a no with more to it: "No, don't send it", "I said no", "not that one".
    static func turnsDown(_ said: String) -> Bool {
        let said = afterWait(said) ?? said
        if refused(said) || refuses(said) || Meant.turnsDown(said) { return true }
        // "Not that one, the other one": whatever comes after it, what was asked about isn't wanted.
        let p = parts(said)
        return p.count > 1 && Meant.turnsDown(p[0]) && !p.dropFirst().contains { isYes($0) || isResume($0) || key($0).contains("go on") || key($0).contains("go ahead") }
    }
    private static func refused(_ said: String) -> Bool { refusals.contains(key(once(said))) }

    /// Whether a change is against what is being done: "don't send it", "no, the other one", "nein, das andere". An AI is told so. Plain
    /// steps can't be told anything, and carrying on with them is just what the person doesn't want. Only what is clearly that:
    /// "don't forget the attachment" and "no rush" are changes like any other, and stopping would lose them.
    public static func refuses(_ all: String) -> Bool {
        let said = afterWait(all) ?? all, n = key(said), w = words(n)
        // "No, don't stop!"
        if " \(n) ".contains(" dont stop ") || " \(n) ".contains(" do not stop ") { return false }
        // The words before the first comma, when more follow: "no, …".
        if let i = said.firstIndex(where: { ",.;:!，、。！，،।–—".contains($0) }), said[said.index(after: i)...].contains(where: { !$0.isWhitespace }) {
            let first = String(said[..<i])
            if !isNotYet(first), isNo(first) || isStop(first) || callsOff(first) { return true }
        }
        func next(_ start: [String]) -> String? { w.starts(with: start) && w.count > start.count ? w[start.count] : nil }
        if let verb = next(["dont"]) ?? next(["do", "not"]) { return !["forget", "worry", "stop", "miss", "mind", "just", "only", "hesitate", "bother", "rush", "hurry"].contains(verb) }
        // "No the other one", as a recogniser writes it without the comma. Not "no rush" or "no spaces".
        if let x = next(["no"]) { return ["the", "not", "i", "that", "thats", "this", "its", "dont", "use", "wait", "stop", "you"].contains(x) }
        return next(["stop"]).map { $0.count > 4 && $0.hasSuffix("ing") } ?? false
    }
    /// What words say not to do: "use that one" of "No, don't use that one".
    private static func afterDont(_ said: String) -> String? {
        let b = bare(key(afterWait(said) ?? said)), n = b.hasPrefix("no ") ? String(b.dropFirst(3)) : b
        return ["dont ", "do not ", "never "].first(where: n.hasPrefix).map { String(n.dropFirst($0.count)) }
    }
    /// Whether words say not to do something, whoever they were for: "don't use that one", "don't tell Rosa".
    public static func tellsNotTo(_ said: String) -> Bool { afterDont(said) != nil }
    /// Whether that is something that can be done on a screen, and nobody is in it: "don't use that one", "don't touch it". Not "don't tell
    /// her" and "don't say that".
    public static func notToDo(_ said: String) -> Bool {
        guard let rest = afterDont(said) else { return false }
        return !["say", "tell", "talk", "speak", "ask", "look", "listen", "watch", "be", "wake", "start", "cut", "hit", "push", "pull", "work", "follow", "believe", "think", "worry", "argue", "shout"].contains(words(rest).first ?? "")
            && Meant.goesOn(rest.hasPrefix("touch ") ? String(rest.dropFirst(6)) : rest)
    }

    // MARK: yes

    /// Whether the words are a plain yes.
    public static func saysYes(_ said: String) -> Bool { isYes(said) }
    /// Whether words that are a yes are one that people say to each other all the time: "okay", "sure", "ठीक है".
    public static func looseYes(_ said: String) -> Bool {
        let p = Words.plain(said)
        return !plainYes.contains { let y = Words.plain($0); return RiskWords.isJoined(p) ? p.hasPrefix(y) : words(p).contains(y) }
    }
    /// Whether it only begins with a yes, like "yes, the first one" and "yeah, I know". That approves nothing, but it may have been meant to.
    /// Not "okay, stop" and "okay, cancel that", which are a no.
    public static func nearlyYes(_ said: String) -> Bool {
        if isYes(said) || turnsDown(said) || holdsBack(said) { return false }
        // `key` takes "okay" off, so the words are looked at as they were said.
        return parts(said).first.map { isYes($0) || yesLike.contains(key($0)) } ?? false || Language.norm(said) == "please do" || ["yes", "yeah", "yep", "yup", "ok", "okay", "sure", "alright"].contains(words(Language.norm(said)).first ?? "")
    }
    /// Whether it begins with a yes and goes on as people talk to each other: "Yeah, he told me", "Okay, are you coming?" Then the yes was
    /// for one of them. Not "yes, the first one".
    public static func yesToSomebody(_ said: String) -> Bool {
        if !nearlyYes(said) || agrees(said) { return false }
        let w = said.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let n = (1..<max(w.count, 1)).last(where: { let s = w[..<$0].joined(separator: " ").trimmingCharacters(in: .punctuationCharacters); return isYes(s) || yesLike.contains(key(s)) }) else { return false }
        let rest = w[n...].joined(separator: " ")
        return rest.hasSuffix("?") || [.people, .about].contains(Meant.byWords(rest))
    }
    /// What is left of words that begin with a yes: "I'm sure" of "Yes, I'm sure".
    private static func afterYes(_ n: String) -> String? { yesLike.filter { n.hasPrefix($0 + " ") }.max { $0.count < $1.count }.map { String(n.dropFirst($0.count + 1)) } }
    /// Whether words agree in another way than with a plain yes: "Yes, I'm sure", "that's fine", "correct". They approve nothing. But whoever
    /// says them to a question is most likely answering it, so they are no sign of people talking to each other.
    public static func agrees(_ said: String) -> Bool {
        let agreeing: Set<String> = ["im sure", "i am sure", "you can", "you may", "you can do it", "you can do that", "thats fine", "that is fine", "its fine", "it is fine", "correct", "thats correct", "that is correct", "thats right", "that is right", "looks good", "looks good to me", "looks right", "looks fine",
            "absolutely", "definitely", "certainly", "sounds good", "sounds good to me", "please do", "approved", "approve", "approve it", "affirmative", "confirmed", "i confirm", "i agree", "agreed", "by all means", "thats okay", "thats ok", "its okay", "its ok", "go on", "go on then", "carry on", "continue", "proceed", "do that", "do so", "go", "yes", "okay"]
        let n = key(said), left = afterYes(n)
        return !isYes(said) && (isBare(agreeing, left ?? n) || left.map { isBare(["sir", "maam", "boss", "exactly", "it is", "i do", "i am", "i want that", "i want to", "thank you", "thanks", "indeed", "right", "fine"], $0) } ?? false)
    }
    /// Whether words say to do just what was asked about: "send it" at "Send the message?", "yes, delete it" at "Press Delete?". Only what it
    /// would do counts, not a name in the question: "Yes, Rosa?" says nothing about sending. And words that call something off are never a
    /// yes, whatever was asked: "forget it" at "Forget everything?". Only with a yes in front, as in "yes, cancel it" at "Press Cancel order?".
    public static func doesIt(_ said: String, asked: String) -> Bool {
        let n = key(said), left = afterYes(n)
        func off(_ s: String) -> Bool { holdsBack(s) || plainlyNo(s) || refused(s) }
        if !n.hasPrefix("yes "), off(said) || left.map(off) ?? false { return false }
        let presses: Set<String> = ["press", "click", "double", "right", "tap", "choose", "select", "turn", "off", "on"]
        let a = words(Language.norm(asked.replacingOccurrences(of: "-", with: " "))), first = a.first ?? ""
        // "Press Delete basket": the word on the button.
        let button = presses.contains(first) ? a.dropFirst().first { !presses.contains($0) && !["the", "a", "yes", "ok", "okay", "no"].contains($0) } : nil
        let w = words(left ?? n), about: Set<String> = ["it", "that", "this", "them", "those", "these", "all", "now", "please"]
        guard let verb = w.first, verb.count > 2, !about.contains(verb), !["the", "and", "for", "not", "you", "your"].contains(verb) else { return false }
        return (verb == first || verb == button) && (left != nil || w.count > 1) && w.dropFirst().allSatisfy(about.contains)
    }
    /// Whether a phrase says that somebody is talking to somebody, while LordMouse waits for a yes or a no.
    public static func isTalk(_ said: String) -> Bool {
        yesToSomebody(said) || (!key(said).isEmpty && !isNoise(said) && !isYes(said) && !nearlyYes(said) && !agrees(said) && !isPause(said) && !pausesTask(key(said)) && !waitsFirst(said) && !holdsBack(said))
    }

    // MARK: a yes to something risky

    /// What the panel says to a yes that approved nothing.
    public enum Hint: Sendable, Equatable {
        /// It wasn't heard well.
        case unsure
        /// It may be somebody else's, or it takes a button.
        case button
        /// There was more to it than a yes.
        case plainly
    }
    /// The moment in which something was said while LordMouse waits for a yes or a no.
    public struct Asked: Sendable {
        /// Seconds from the question until they began to say this; less than nothing when that was before it.
        public var after: TimeInterval = 1
        public var sure: Float = 1
        /// It was heard over LordMouse's own voice, a song or a video plays, or people talked to each other a moment ago.
        public var own = false, playing = false, people = false
        /// A yes, or words that may have been for somebody else, came a moment before: this yes may belong to that.
        public var yesBefore = false
        /// It was said with LordMouse's name, or with the shortcut held.
        public var surely = false
        /// The question is whether to let an agent or a phone in, or a link: that takes a press.
        public var needsButton = false
        public init() {}
    }
    public enum Reply: Equatable, Sendable { case yes, no, stopAll, end, hint(Hint), talk, nothing }
    /// Whether a yes was something else while it was still being heard: "Yet." is written down as "Yeset", and then as "Yes.". `seen`: the words so
    /// far, one after the other. A real one only grows, "Ye", "Yes", "Yes, please", or was another yes on the way.
    public static func wavered(_ seen: [String], to said: String) -> Bool {
        guard isYes(said) else {
            // "LordMouse, yes": the same, by what was said to it.
            guard let left = Wake.called(said, busy: true), left != said, isYes(left) else { return false }
            if Wake.behindTheName(said) != nil { return wavered(seen.compactMap(Wake.behindTheName).filter { !$0.isEmpty }, to: left) }
            // "Yes, LordMouse": the name grows behind the yes.
            let yes = Words.plain(left) + " ", all = Words.plain(said)
            return seen.contains { s in let p = Words.plain(s); return !isYes(s) && !all.hasPrefix(p) && !(p + " ").hasPrefix(yes) }
        }
        // Spelled as a yes is looked up: "Si" and "Sí", "はい、お願いします" and "はいお願いします" are the same. By their smallest signs, as "हा" grows into "हाँ".
        let all = Words.plain(said).unicodeScalars
        return seen.contains { s in !isYes(s) && !all.starts(with: Words.plain(s).unicodeScalars) }
    }
    /// How sure a yes counts that wavered. Never 0: that means the recogniser doesn't tell, and then a yes counts.
    public static let unsure: Float = 0.4
    /// How long after a question "yeah" and "okay" are the answer. Later they are most likely said to somebody.
    static let looseFor: TimeInterval = 15

    /// What words come to while a question waits. `asked`: what it asks whether to do, in English and as it is on screen. `intent`: what the
    /// words are by themselves. Only a plain yes, that can only be the person's, says yes.
    public static func reply(_ said: String, _ intent: Intent, asked: [String], _ m: Asked) -> Reply {
        let does = !m.own && asked.contains { doesIt(said, asked: $0) }
        if intent == .no, !does {
            // "No, I don't" can be for whoever else is talking. A plain no always counts.
            if m.people, !m.surely, !plainlyNo(said) { return .hint(.plainly) }
            return stopsAll(said) ? .stopAll : .no
        }
        // "Bye" and "that's it" may be about anything that goes on in the room.
        if intent == .end, !does { return m.surely || (m.people ? endsListening(said) : endsPlainly(said)) ? .end : .hint(.plainly) }
        let yes = intent == .yes || does
        // Its own voice may have said that yes.
        if m.own || (isYes(said) && !yes) { return isYes(said) ? .hint(.unsure) : .nothing }
        if m.needsButton, yes || nearlyYes(said) || agrees(said) { return .hint(.button) }
        if yes, m.sure > 0, m.sure < sureYes { return .hint(.unsure) }
        if !m.surely, !does, yesToSomebody(said) { return .talk }
        let near = !yes && (nearlyYes(said) || agrees(said))
        // A video can say "yes" as clearly as the person does, and so can somebody they talk to. One from before the question was about something else.
        if yes || near, !m.surely, m.playing || m.people || m.yesBefore { return .hint(.button) }
        if yes, m.after < 0 { return .hint(.plainly) }
        if near || (yes && !m.surely && (does || looseYes(said)) && m.after > looseFor) { return .hint(.plainly) }
        if yes { return .yes }
        return !m.surely && (m.sure == 0 || m.sure >= 0.5) && isTalk(said) ? .talk : .nothing
    }

    // MARK: wait

    /// "Give me a second", "hold on for a minute", "wait five minutes", "wait for me", "wait until I'm back". With something else to wait
    /// for, like "wait until the page has loaded", it is a step like any other.
    static func waits(_ key: String) -> Bool {
        let n = bare(key)
        return fits(n, #"^(?:no )?(?:(?:wait|hold on|hang on|hold up|hold off|give me|give us|gimme|pause|(?:i|we) (?:just |only )?need)(?: for)?(?: just)? (?:\d{1,3}|a|one|another|two|three|four|five|six|seven|eight|nine|ten|fifteen|twenty|thirty|forty|sixty|a couple of|a couple|a few|half a) (?:more )?(?:little )?(?:seconds?|secs?|moments?|minutes?|mins?|bit|tick|while|longer|little)|(?:a|one|another) (?:more )?(?:second|sec|moment|minute|min))$"#)
            || (fits(n, #"^(?:no )?(?:wait|hold on|hang on|pause)(?: there| here)? (?:until|till|til|while|for|because) (?:i|im|ill|ive|me|us|we|were|weve|my|our)(?: \S+){0,6}$"#) && !n.contains(" then ") && !n.contains(" and "))
    }
    /// "Pause it", "pause the task": about LordMouse's own work while there is any. Otherwise about a song or a video.
    static func pausesTask(_ key: String) -> Bool { isBare(["pause it", "pause this", "pause that", "pause the task", "pause this task", "pause everything", "pause the whole thing", "pause for now", "pause here", "pause there"], key) }
    /// What follows a wait at the beginning: "cancel that" of "Wait, cancel that". That says more than the wait does.
    static func afterWait(_ said: String) -> String? {
        guard let r = said.range(of: #"^\W*(?:(?:no|oh|okay|ok|actually)\W+)*(?:(?:wait|hold on|hang on)\W+)+(?:(?:a|one) (?:second|sec|minute|moment)\W+)?(?=\w)"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        return String(said[r.upperBound...])
    }
    /// About what is being done just now: "why is it doing that?", "what did you do?" After a wait that is no request, and it goes on waiting.
    public static func wonders(_ said: String) -> Bool { asksWhatGoesOn(bare(key(said))) }
    private static func asksWhatGoesOn(_ n: String) -> Bool { fits(n, #"^(?:(?:what|whats|why)(?: \w+){0,3} (?:doing|happening|going on)|what happened|(?:what|why) did (?:you|it) (?:just )?do)(?: (?:that|this|it|there|here|now|right now|again))*$"#) }
    /// "Wait, what are you doing?", "Hold on, let me check": it begins with a wait, and what follows asks for nothing LordMouse could do. Not
    /// "wait, use the blue one", which is a change of plan, nor "wait, not that one", which is against what it does.
    static func waitsFirst(_ said: String) -> Bool {
        // What the person does themselves; a question about what is going on, or what is there; and an idea.
        let mine = #"^(?:let me|let us|i need to|i have to|i had to|ive got to|i got to|i gotta|i must|i should|i will|ill|im|i am|i forgot|i just|i cant|we need to|we have to|were)\b"#
        let what = #"^(?:what|whats|why|where|wheres|who|whos|how|thats|that is|this is|its|it is|theres|there is)\b"#, idea = #"^(?:what about|how about|what if|why not|why dont)\b"#
        func wait(_ s: String) -> Bool { let n = key(once(s)); return isBare(pause, n) || waits(n) }
        func idle(_ s: String) -> Bool {
            let n = key(s)
            if fits(n, mine) || asksWhatGoesOn(n) { return true }
            if Meant.turnsDown(s) || fits(n, idea) { return false }
            let m = Meant.byWords(s)
            return (m <= .about && m != .nothing) || (m < .likely && fits(n, what))
        }
        let p = parts(said)
        if let first = p.first, p.count > 1, wait(first) { return p.dropFirst().allSatisfy { wait($0) || isNoise($0) || idle($0) } }
        // Written down without a comma: "wait what are you doing".
        let n = key(said)
        guard p.count == 1, let r = n.range(of: #"^(?:no |actually |okay |ok |oh )*(?:wait|hold on|hang on)(?: wait)*(?: (?:a|one) (?:second|sec|minute|moment))? (?=.)"#, options: .regularExpression) else { return false }
        let rest = String(n[r.upperBound...])
        return (fits(rest, mine) || fits(rest, what) || asksWhatGoesOn(rest)) && idle(rest)
    }
    /// Whether it begins with a "wait" and goes on: "Wait, no!", "Hold on, not that one". Whatever the rest was for, the wait holds a task, as
    /// it does by itself.
    public static func beginsWithAWait(_ said: String) -> Bool {
        let p = parts(said)
        return (p.count > 1 && isPause(p[0])) || afterWait(said).map { isNo($0) || Meant.turnsDown($0) } ?? false
    }
    /// "Wait" and "hold on" in so many words. The longer ones, like "give me a minute" and "wait for me", people say to each other as well.
    public static func plainlyWaits(_ said: String) -> Bool {
        let s = once(said)
        return !Language.norm(said).hasSuffix(" for me") && !isNotYet(said) && (isBare(pause, key(s)) || anywhere(s, \.pause, \.pause) || pausesTask(key(said)))
    }
    /// "You can go on", "continue the task", "carry on with it".
    static func goesAhead(_ key: String) -> Bool {
        fits(bare(key), #"^(?:yes |yeah |yep |sure )?(?:you can |you may |lets |and )?(?:carry on|continue|go on|resume|keep going|proceed|unpause|go ahead)(?: with)?(?: (?:it|this|that|the task|this task|your task|the work|your work|what you were doing|working|(?:from )?where you left off|from there|from here))?$"#)
    }

    // MARK: the end of a conversation

    /// Whether it ends the listening in so many words. "Bye" and "that's it" can be for somebody else.
    public static func endsListening(_ said: String) -> Bool { let n = key(said); return isEnd(said) && (n.contains("listening") || n.contains("conversation")) }
    /// Whether it plainly ends the conversation: those, "that's all" and "goodbye". "I'm done", "that's it" and "bye" may be about anything
    /// that goes on in the room, which is no reason to give up a task.
    public static func endsPlainly(_ said: String) -> Bool {
        let n = key(said)
        // Only the English ones can be told apart.
        return endsListening(said) || (isEnd(said) && ((n.contains("all") && !n.contains("all done")) || n.contains("everything") || n.hasPrefix("good") || n.contains(" good")))
    }
    /// Whether words end the conversation, whoever they were for.
    public static func ends(_ said: String) -> Bool { isEnd(said) }
    /// Whether what was said before was for somebody else than LordMouse.
    public static func notYou(_ said: String) -> Bool { isBare(notYouWords, key(said)) }
    /// Whether they want nothing of it: "nothing else", "no thanks".
    public static func wantsNothing(_ said: String) -> Bool { isBare(nothing, key(said)) || nothing.contains(Language.norm(said.replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: ""))) }
    /// Whether words send LordMouse away when nothing is under way. "Cancel that" doesn't: it can be about what is on screen.
    static func leaves(_ said: String) -> Bool {
        let n = key(once(said))
        // "Stop the task" with none under way is about LordMouse all the same.
        return isStop(said) || isQuiet(said) || allStops(said) || isBare(away, n) || isBare(["forget it", "leave it", "forget about it", "quit it", "knock it off", "drop it", "leave it alone", "never mind that", "never mind it", "quit", "exit", "dont do anything", "dont do anything else"], n)
            || (namesTask(n) && ["stop", "abort", "halt", "cancel"].contains(where: bare(n).hasPrefix)) || notYou(said) || wantsNothing(said)
    }
    /// Whether words that were surely for LordMouse ask for nothing when nothing is under way: "stop", "no", "wait". Not "cancel that",
    /// which can be about what is on screen.
    public static func asksNothing(_ said: String) -> Bool { leaves(said) || isEnd(said) || isNo(said) || isPause(said) || isNotYet(said) }

    // MARK: "Was that for me?"

    /// The answer to it. Only a plain yes is one: people talking to each other say "yeah" and "okay" all the time.
    public static func wasForMe(_ said: String) -> Bool? {
        let n = key(said)
        // "No, that was for Rosa", "I was talking to Rosa".
        let other = n.range(of: #"^(?:no )*(?:(?:it|that|this) (?:was|is)|thats|its|i was|im|i am)(?: just| only)?(?: meant| said| talking| speaking)? (?:for|to|with) (?!(?:you|lordmouse)\b)\S+(?: \S+){0,3}$"#, options: .regularExpression) != nil
        if isNo(said) || isStop(said) || notYou(said) || other || ["it wasnt", "no it wasnt", "it was not", "no it was not", "no that wasnt", "that wasnt", "no it isnt", "it isnt"].contains(n) { return false }
        let plainly = ["yes i was talking to you", "yes it was for you", "yes that was", "yes", "yes please", "yes it was", "it was", "yes that was for you", "that was for you", "yes for you", "yes do it", "yes do that"].contains(n)
        return plainly || (!yes.contains(n) && theirs(said, \.yes, \.yes)) ? true : nil
    }

    /// What the panel says beside words that may not have been for LordMouse: that it left them alone, or a question. Among people who talk to
    /// each other a yes could be theirs, so it takes LordMouse's name. `again`: it heard something like a yes and isn't sure of it.
    public enum Wonder: Sendable, Equatable { case leaves, asks, byName, again }
    /// How something was said while that stands there. `after`: it began after the question came up. `yesBefore`: somebody said a yes just
    /// before that may have been for somebody else. `waits`: a task waits, so "go ahead" is about that.
    public struct Aside: Sendable {
        public var sure: Float = 0, surely = false, people = false, playing = false, after = true, yesBefore = false, working = false, waits = false
        public init() {}
    }
    public enum Mine: Sendable, Equatable {
        case yes, no, nothing
        /// A yes that doesn't count yet: the question stays, and says what will.
        case ask(Wonder)
    }
    /// Whether words answer "Was that for me?", which was asked about `about`.
    public static func isMine(_ said: String, about: String, _ w: Wonder, _ m: Aside) -> Mine {
        let answer = wasForMe(said), clear = (w == .asks || w == .again) && m.after && !m.playing && !m.people && (m.sure == 0 || m.sure >= sureYes)
        // "Yeah", "okay" and "go ahead" are for whoever asked, as long as nobody else is heard. Not just after something that may have been said
        // to somebody, who may be the one they answer.
        let mild = answer == nil && w != .leaves && !(m.waits && order(said) == .resume) && (isYes(once(said)) || yesLike.contains(key(said)) || (!m.working && agrees(said)))
        if answer == true, m.surely || clear { return .yes }
        // Saying it once more is as good as a yes.
        if answer == nil, clear, Language.norm(said) == Language.norm(about) { return .yes }
        if mild, m.surely || (clear && !m.yesBefore) { return .yes }
        guard w != .leaves, m.after else { return .nothing }
        if answer == true || mild { return .ask(w == .byName || m.people || m.playing || (mild && m.yesBefore) ? .byName : .again) }
        // "Stop" is more than a no to that, and the task has no part in it otherwise.
        return answer == false && (m.working ? !saysStop(said) : !stopsAll(said)) ? .no : .nothing
    }

    // MARK: an answer to its question

    private static func aTime(_ said: String) -> Bool { let w = words(key(said)); return w.count < 4 && w.contains { ["second", "seconds", "sec", "minute", "minutes", "min"].contains($0) } }
    private static func asksHowLong(_ question: String) -> Bool { let q = " \(Language.norm(question)) "; return ["how long", "how many minutes", "how many seconds", "minutes", "seconds", "timer", "duration", "when"].contains { q.contains(" \($0) ") } }
    /// Whether words are a name the question offers: "Avery or Rowan?" They are written with a capital, after its first word.
    static func offers(_ said: String, _ question: String) -> Bool {
        let n = key(said)
        return question.split { !$0.isLetter && !$0.isNumber }.dropFirst().contains { $0.count > 1 && $0.first!.isUppercase && Language.norm(String($0)) == n }
            || (RiskWords.isJoined(n) && n.count > 1 && Words.plain(question).contains(Words.plain(said)))
    }
    /// Whether words are one of the answers to a question LordMouse asked: a yes, a no, "not yet", "nothing", or a name it offers.
    static func answers(_ said: String, _ question: String) -> Bool { isYes(said) || isNo(said) || isNotYet(said) || wantsNothing(said) || offers(said, question) }
    /// Whether words that mean something else anywhere else are the answer to its question: "one minute", "nothing", "not yet".
    static func answersAll(_ said: String, _ question: String, _ first: Intent, _ mode: Mode) -> Bool {
        (first == .leave && wantsNothing(said)) || (first == .quiet && mode == .speaking && isNotYet(said)) || (isPause(said) && aTime(said) && asksHowLong(question))
    }

    // MARK: half a sentence

    /// Whether a phrase stops in the middle of a sentence, as when the person paused to think: "open Chrome and". Only English.
    public static func dangling(_ said: String) -> Bool {
        // Not "on" or "in": "turn it on" and "sign in" are whole.
        let w = words(Language.norm(said))
        return w.count > 1 && ["and", "then", "to", "the", "a", "an", "for", "with", "of", "from", "at", "my", "or", "but", "called", "named", "into"].contains(w.last!)
    }
    /// Whether a word like "stop" or "no" after half a sentence takes that back: "send it to … no, stop". Not in "press the … cancel", which
    /// names a button, nor in "reply with yes or … no". And "that's all" after "add milk, eggs and …" only says that there is no more to come.
    public static func takesBack(_ half: String, _ then: String) -> Bool {
        let n = Language.norm(half)
        if !holdsBack(then) { return false }
        if n.hasSuffix(" the") || n.hasSuffix(" a"), words(n).contains(where: { ["press", "click", "tap", "hit", "push", "select", "choose", "pick"].contains($0) }), !plainlyWaits(then) { return false }
        if isEnd(then), !endsListening(then), !saysStop(then) { return false }
        return !(n.hasSuffix(" or") && onlyNo(then))
    }
}

extension Tongue {
    /// The phrases of all of these languages, as `Talk.key` writes them.
    private static func keyed(_ list: KeyPath<Tongue, [String]>) -> Set<String> { Set(all.flatMap { $0[keyPath: list].map(Talk.key) }) }
    private static let stops = keyed(\.stop), noes = keyed(\.no), pauses = keyed(\.pause)
    /// Whether it is one of them in any language at all: a stop, a no or a wait. Holding back when it wasn't asked is harmless.
    static func hasAnywhere(_ said: String, _ list: KeyPath<Tongue, [String]>) -> Bool {
        let n = Talk.key(said)
        return !n.isEmpty && (list == \Tongue.stop ? stops : list == \Tongue.no ? noes : list == \Tongue.pause ? pauses : []).contains(n)
    }
}
