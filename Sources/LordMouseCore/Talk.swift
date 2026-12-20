import Foundation

/// What a spoken phrase means in a conversation, given what LordMouse is doing when it is heard.
/// Plain rules, so they always do the same thing, and a yes is only ever a clear yes.
///
/// The lists here are the English ones; the other languages have theirs in `Words`. A yes and a "carry on" count only in English
/// and the languages the person uses. A no, a stop and a wait count in every language: holding back when it wasn't asked is harmless.
public enum Talk {
    /// What LordMouse is doing when the phrase arrives: listening for the next request, carrying one out,
    /// waiting for a yes or no before something risky, or saying something out loud.
    public enum Mode: Sendable { case idle, working, asking, speaking }

    public enum Intent: Equatable, Sendable {
        case yes, no
        /// End the conversation, stop the task, or stop talking but keep listening.
        case end, stop, quiet
        /// Nothing is under way, and they want nothing: stop listening and get out of the way.
        case leave
        case pause, resume
        /// A change of plan while it works.
        case steer(String)
        /// Something new to do.
        case request(String)
        case ignore
    }

    static let end: Set<String> = ["goodbye", "bye", "bye bye", "thats all", "that is all", "thats it", "end conversation", "end the conversation",
        "stop listening", "were done", "we are done", "im done", "i am done", "thank you thats all", "good bye", "stop conversation", "thanks thats all", "that will be all",
        "thats all i need", "thats all i needed", "thats all i wanted", "thats all for today", "thats all for me", "thatll be all", "all done", "im done here", "im finished", "i am finished", "were finished", "we are finished", "im all done", "were all done",
        "thats all for now", "that is all for now", "thats it for now", "no thats all", "no thats it", "no that is all", "nope thats all", "nope thats it", "bye for now", "goodbye for now", "thats everything", "no thats everything", "stop the conversation", "end this conversation"]
    static let yes: Set<String> = ["yes", "yeah", "yep", "yes please", "yes do it", "do it", "go ahead", "confirm", "yes go ahead", "ok", "okay", "sure", "yes confirm"]
    static let no: Set<String> = ["no", "nope", "nah", "naw", "no thanks", "no thank you", "dont", "do not", "cancel", "stop", "no dont", "dont do it", "never mind", "nevermind"]
    /// "Stope" is how a short "stop" between other people's words is written down now and then. Nobody says that word.
    static let stop: Set<String> = ["stop", "cancel", "stop that", "stop it", "never mind", "nevermind", "abort", "halt", "stope"]
    static let pause: Set<String> = ["wait", "pause", "hold on", "wait a second", "hang on", "one moment", "one sec", "just a sec", "wait a moment", "wait a sec",
        "hold off", "hold off for now", "hold off on that", "no wait", "one minute", "hold it", "hold it there", "hold it right there", "hold up", "wait there", "wait here", "not so fast", "stand by"]
    /// "Karyon" and "carrion" are what "carry on" is often written down as when it is said by itself.
    static let resume: Set<String> = ["carryon", "karyon", "carrion", "carry on", "continue", "go on", "resume", "keep going", "go ahead", "ok carry on", "okay carry on", "you can continue", "go"]
    static let quiet: Set<String> = ["stop", "quiet", "be quiet", "shush", "stop talking", "ok stop", "shut up", "silence", "hush"]
    /// Sounds, not words.
    static let noise: Set<String> = ["um", "uh", "hmm", "mm", "ah", "er", "oh", "the", "a"]
    /// Words that are a whole request by themselves. Any other single word needs the recogniser to be sure of it.
    static let alone: Set<String> = ["undo", "redo", "copy", "paste", "cut", "save", "print", "back", "forward", "refresh", "reload", "close", "minimize", "maximize",
        "next", "previous", "play", "mute", "unmute", "screenshot", "search", "enter", "escape", "delete", "home", "settings", "help", "up", "down", "top", "bottom",
        "again", "faster", "slower"]
    /// How sure the recogniser must be of any other single word before it counts as a request.
    static let sureAlone: Float = 0.8
    /// What a short "stop" turns into when the recogniser mishears it. Said alone while LordMouse is working, talking
    /// or asking, any of these holds it back: stopping when it wasn't asked is harmless, not stopping when asked is not.
    static let likeStop: Set<String> = ["stock", "stuff", "staff", "soft", "sauce", "saw", "tough", "draw", "shop", "step", "stab", "sop", "sob", "top", "tops", "start",
        "star", "store", "stood", "stoop", "drop", "stomp", "stump", "stub", "stuck", "stoke", "spot", "sort", "sought", "thought", "taught", "stall", "stole",
        "storm", "stalk", "talk", "dock", "strop"]
    static func soundsLikeStop(_ n: String) -> Bool { !n.contains(" ") && (n.hasPrefix("stop") || likeStop.contains(n) || nearlyStop(n)) }

    /// The same in the person's own languages: one letter away from their word for stop, like "forma" for "ferma" or "pera" for "para".
    private static func nearlyStop(_ n: String) -> Bool {
        let w = Words.plain(n)
        guard w.count > 3, !RiskWords.isJoined(w) else { return false }
        return Words.own.contains { l in
            l.latin && ![\Words.yes, \.resume, \.alone, \.end, \.pause].contains { l.has(w, $0) }
                && l.stop.contains { let s = Words.plain($0); return s.count > 3 && !s.contains(" ") && oneLetterApart(w, s) }
        }
    }
    static func oneLetterApart(_ a: String, _ b: String) -> Bool {
        if a == b { return true }
        let x = Array(a), y = Array(b)
        guard abs(x.count - y.count) < 2 else { return false }
        var i = 0
        while i < min(x.count, y.count), x[i] == y[i] { i += 1 }
        return x[(i + (x.count >= y.count ? 1 : 0))...].elementsEqual(y[(i + (y.count >= x.count ? 1 : 0))...])
    }

    /// Whether what was said is one of a list's phrases, in English or another language.
    static func says(_ said: String, _ english: Set<String>, _ list: KeyPath<Words, [String]>, anyLanguage: Bool = false) -> Bool {
        if english.contains(key(said)) { return true }
        let w = Words.plain(said)
        if w.isEmpty { return false }
        // "Stopp, bitte": the polite words don't matter. For a yes they do: only the exact phrases count.
        return (anyLanguage ? Words.all : Words.own).contains { $0.has(w, list) || (list != \Words.yes && !$0.has(w, \.pause) && $0.has(Words.plain($0.withoutPolite(said)), list)) }
    }
    static func isYes(_ s: String) -> Bool { says(s, yes, \.yes) || Tongue.has(s, \.yes) }
    /// "Oh no" is what people say when something goes wrong, and answers nothing.
    static func isNo(_ said: String) -> Bool {
        let s = once(said), n = key(s)
        return no.contains(n) || (!n.hasPrefix("oh ") && isBare(no, n)) || anywhere(s, \.no, \.no) || afterWait(said).map(isNo) ?? false
    }
    static func isPause(_ said: String) -> Bool { let s = once(said), n = key(s); return isBare(pause, n) || waits(n) || anywhere(s, \.pause, \.pause) }
    static func isResume(_ s: String) -> Bool { let n = key(s); return isBare(resume, n) || goesAhead(n) || theirs(s, \.resume, \.resume) }
    static func isQuiet(_ said: String) -> Bool { let s = once(said); return isBare(quiet, key(s)) || says(s, quiet, \.quiet) }
    static func isEnd(_ s: String) -> Bool { let n = key(s); return isBare(end, n) || theirs(s, \.end, \.end) || (onlyStops(n) && n.contains("listening")) }
    static func isNoise(_ s: String) -> Bool { says(s, noise, \.noise) }

    /// A yes or a no to a question LordMouse asked, or nil when it is neither.
    public static func answer(_ said: String) -> Bool? { isYes(said) ? true : isNo(said) || isStop(said) ? false : nil }

    /// Whether words can only hold LordMouse back: stop, wait, no, not yet, that's all, in any language. Hearing one that wasn't said does no harm.
    public static func holdsBack(_ said: String) -> Bool { interrupts(said) || isNo(said) || isNotYet(said) }

    /// Words said or typed while a task runs that are about the task itself: stop, wait or carry on. Nil for a change of plan.
    /// `sure`: how sure the recogniser was, or nil when they were typed. Only words it wasn't sure of are taken for a misheard "stop".
    public static func order(_ said: String, sure: Float? = nil) -> Intent? {
        let n = key(said)
        if isNotYet(said) || pausesTask(n) { return .pause }
        if isStop(said) || callsOff(said) || isQuiet(said) || isNo(said) || isEnd(said) || (sure.map { $0 > 0 && $0 < sureAlone } ?? false && soundsLikeStop(n)) { return .stop }
        return isPause(said) || waitsFirst(said) ? .pause : isResume(said) ? .resume : nil
    }

    /// How sure the recogniser must be of a "yes" before it lets a risky step go ahead. A clear one is well above it.
    static let sureYes: Float = 0.6
    /// How sure it must be of words heard while a song or a video plays. Those of the song come out unsure; the person's are nearer.
    static let sureOverSound: Float = 0.55
    /// A yes that may have been made up from noise. 0 means the recogniser didn't say how sure it was.
    public static func unsureYes(_ said: String, sure: Float) -> Bool { isYes(said) && sure > 0 && sure < sureYes }
    /// Words that are probably from the song or video that is playing. A stop or a wait always gets through.
    public static func fromSound(_ said: String, sure: Float) -> Bool { sure > 0 && sure < sureOverSound && !interrupts(said) }

    /// Keeps count of requests that get nowhere, so a conversation that isn't hearing the person ends by itself:
    /// nobody should have to get a "stop" through to something that can't hear them.
    public struct Patience: Sendable {
        public enum Verdict: Sendable { case goOn, notHeard, noSense }
        private var misses = 0, lost = 0
        public init() {}
        /// `unclear`: the AI couldn't tell at all what was wanted. `overSound`: something was playing, so that was probably the song.
        public mutating func after(gotSomewhere: Bool, unclear: Bool, stopped: Bool, overSound: Bool) -> Verdict {
            if unclear {
                if overSound { return .goOn }
                misses += 1; lost += 1
            } else if gotSomewhere { misses = 0; lost = 0 }
            else if !stopped { misses += 1; lost = 0 }
            let v: Verdict = lost >= 2 ? .noSense : misses >= 3 ? .notHeard : .goOn
            if v != .goOn { self = Patience() }
            return v
        }
    }

    /// Words LordMouse must never miss, for the recogniser to expect beside the names on screen.
    public static var mustHear: [String] {
        var out = ["stop", "wait", "carry on", "yes", "no", "cancel", "that’s all", "undo", "close"]
        for w in Words.own { out += [w.yes[0], w.no[0]]; out += w.stop.prefix(3); out += w.pause.prefix(2); out += w.resume.prefix(2); out += w.end.prefix(2) }
        for t in Tongue.own { out += [t.yes[0], t.no[0]]; out += t.stop.prefix(3); out += t.pause.prefix(2); out += t.resume.prefix(2); out += t.end.prefix(1) }
        return out
    }

    /// Chinese, Japanese and Thai are written without spaces, so there more than a few characters are more than one word.
    static func oneWord(_ n: String) -> Bool {
        if n.contains(" ") { return false }
        let unspaced = n.unicodeScalars.contains { (0x0E00...0x0E7F).contains($0.value) || (0x3040...0x30FF).contains($0.value) || (0x3400...0x9FFF).contains($0.value) }
        return !unspaced || n.count <= 3
    }

    /// Words as the lists spell them: "That's all" is "thats all", "don't" is "dont".
    static func key(_ s: String) -> String { Language.norm(Language.clean(s).replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")) }

    /// Whether words heard while LordMouse is talking should cut it off: only ones that mean stop or wait.
    /// Anything else heard then may be its own voice in the microphone.
    public static func interrupts(_ said: String) -> Bool { isStop(said) || callsOff(said) || isQuiet(said) || isPause(said) || isEnd(said) }

    /// Whether words so far already mean stop, so a running task is halted without waiting for the pause after them.
    /// `over`: what LordMouse is saying. Its own words and the person's "stop" then arrive as one phrase, so a "stop"
    /// at the end counts too, unless LordMouse says that word itself.
    public static func halts(_ said: String, over speaking: String = "") -> Bool {
        if isStop(said) || isQuiet(said) { return true }
        // "He told me. Stop!", and "Stop, he told me."
        if speaking.isEmpty { return stopAfter("", said, fresh: true) != nil }
        if key(said).split(separator: " ").last == "stop" { return !(" " + Language.norm(speaking) + " ").contains(" stop ") }
        let heard = Words.plain(said), saying = Words.plain(speaking)
        // Thai is the only one of these written without spaces.
        if Tongue.own.contains(where: { t in t.stop.contains { let s = key($0), h = key(said), w = key(speaking); return t.code == "th" ? h.hasSuffix(s) && !w.contains(s) : (" " + h).hasSuffix(" " + s) && !(" " + w + " ").contains(" " + s + " ") } }) { return true }
        return Words.own.contains { l in
            l.stop.contains { let s = Words.plain($0); return l.spaced ? (" " + heard).hasSuffix(" " + s) && !(" " + saying + " ").contains(" " + s + " ") : heard.hasSuffix(s) && !saying.contains(s) }
        }
    }

    /// True when what was heard is LordMouse's own voice coming back through the microphone.
    public static func isEcho(_ heard: String, of speaking: String) -> Bool {
        let h = Language.norm(heard).split(separator: " "), joined = Words.plain(heard)
        // No spaces to go by in Japanese, Korean and Chinese, so pairs of characters are compared instead of words.
        if RiskWords.isJoined(joined) {
            let c = Array(joined), s = Words.plain(speaking)
            if c.count < 2 { return s.contains(joined) }
            let pairs = (0..<(c.count - 1)).map { String(c[$0...($0 + 1)]) }
            return pairs.filter { s.contains($0) }.count * 10 >= pairs.count * 7
        }
        guard !h.isEmpty, !speaking.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
        let s = " " + Language.norm(speaking) + " "
        return h.filter { s.contains(" \($0) ") }.count * 10 >= h.count * 7
    }

    /// `speaking`: what it is saying, or said a moment ago. `own`: the phrase began while LordMouse was talking or just
    /// after, so it may be its own voice. `sure`: how sure the recogniser is of the words, 0 to 1.
    /// `question`: what LordMouse just asked the person, when it is waiting for the answer.
    public static func route(_ mode: Mode, _ said: String, speaking: String, own: Bool, sure: Float, question: String? = nil) -> Intent {
        let first = plain(mode, said, speaking, own, sure)
        guard let question, !own, mode == .idle || mode == .speaking else { return first }
        let echo = !speaking.isEmpty && isEcho(said, of: speaking)
        // "How long should it ring?" "One minute." "Shall I go on?" "Not yet."
        if !echo, answersAll(said, question, first, mode) { return .request(Language.clean(said)) }
        guard first == .ignore, !echo, !key(said).isEmpty, !isNoise(said) else { return first }
        return answers(said, question) ? .request(Language.clean(said)) : first
    }

    static func plain(_ mode: Mode, _ said: String, _ speaking: String, _ own: Bool, _ sure: Float) -> Intent {
        let n = key(said)
        if n.isEmpty || isNoise(said) { return .ignore }
        // A lone "stop" always gets through, even if LordMouse is saying that very word. So does a lone no to a question.
        let stopped = loneStop(said), stops = stopped || isStop(said) || soundsLikeStop(n)
        if !stopped, !(mode == .asking && isNo(said)), !speaking.isEmpty, isEcho(said, of: speaking) { return .ignore }
        if isEnd(said) { return .end }
        // One word the recogniser wasn't sure of is not a request: noise comes out as words like "sauce".
        let tooLittle = oneWord(n) && !says(said, alone, \.alone) && sure < sureAlone
        switch mode {
        // Only a clear yes counts, and never one heard over LordMouse's own voice. Anything else waits, so a stray
        // word never approves a risky step. A word that sounds like "stop" is a no.
        case .asking:
            if isYes(said) { return own ? .ignore : .yes }
            return isNo(said) || stops || isQuiet(said) || callsOff(said) || isNotYet(said) || (!own && !nearlyYes(said) && turnsDown(said)) ? .no : .ignore
        case .working:
            if stops || callsOff(said) || isQuiet(said) { return .stop }
            if isPause(said) || isNotYet(said) || pausesTask(n) || (!own && waitsFirst(said)) { return .pause }
            if own || notYou(said) { return .ignore }
            if isNo(said) { return .stop }
            return wantsNothing(said) ? .ignore : isResume(said) ? .resume : tooLittle ? .ignore : .steer(Language.clean(said))
        // "Stop" cuts it short, and it goes on listening. "Wait" does as well. What sends it away does so now, too.
        case .speaking:
            if stops || isQuiet(said) || isPause(said) || isNotYet(said) || (leaves(said) && callsOff(said) && !isBare(away, n)) { return .quiet }
            return leaves(said) ? .leave : own || tooLittle || isNo(said) ? .ignore : .request(Language.clean(said))
        case .idle:
            // One that began while LordMouse was still talking was about that.
            if leaves(said) { return own ? .quiet : .leave }
            // Nothing is running or being asked, so a lone "no" or "wait" has nothing to act on.
            return own || tooLittle || isNo(said) || isPause(said) || isNotYet(said) ? .ignore : .request(Language.clean(said))
        }
    }
}
