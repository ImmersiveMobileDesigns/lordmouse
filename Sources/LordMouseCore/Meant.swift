import Foundation

/// Whether words heard in a conversation were for LordMouse, or are people talking to each other.
/// Plain rules about the words, so they take no time and nothing leaves this Mac. They know English. In any other language what is
/// said counts as meant for LordMouse. They are never certain, so what they doubt isn't thrown away: LordMouse asks "Was that for me?".
public enum Meant: Int, Comparable, Sendable {
    /// Nothing to do, whoever they were for: "thank you", "oh, nice".
    case nothing
    /// What people say to each other: "No, I don't", "He told me yesterday".
    case people
    /// A question about somebody: "How old is she?" Right after an answer of LordMouse's it is about that, else about whoever they talk of.
    case about
    /// Either: "the blue one", "tell him I'm late".
    case unsure
    /// Something to do or to answer: "make the text bigger", "what's the weather like".
    case likely
    /// A plain command, or something to open that is there: "scroll down", "open YouTube".
    case sure
    public static func < (a: Meant, b: Meant) -> Bool { a.rawValue < b.rawValue }

    /// The moment in which words were heard.
    public struct Moment: Sendable {
        /// LordMouse asked the person something and waits for the answer.
        public var asked = false
        /// It did or said something for them a moment ago: what follows is likely for it too. `told`: that was an answer.
        public var justNow = false, told = false
        /// The words can go on from what was done or said last. See `goesOn`.
        public var more = false
        /// People were heard talking to each other a moment ago. `among`: more than one phrase of it.
        public var people = false, among = false
        /// A task is under way: true when an AI does it, which can tell for itself what a remark is worth.
        public var atWork: Bool?
        /// The person told that task to wait. Most likely somebody else has their ear.
        public var waits = false
        /// How sure the recognizer was, from 0 to 1.
        public var sure: Float = 1
        public init() {}
    }
    public enum Verdict: Equatable, Sendable {
        case act
        /// It could be for LordMouse: ask, and take a spoken yes.
        case ask
        /// People are talking to each other, and a spoken yes could be theirs: ask, and take only a press of the button.
        case press
        /// Most likely not: left alone, with the button there for a while.
        case leave
        /// Not worth a word.
        case pass
    }

    public static func weigh(_ said: Meant, _ m: Moment) -> Verdict {
        // Right after its question whatever is said is the answer: a message to write can be any words at all.
        if m.asked, !m.people, !m.among { return m.justNow || said > .about ? .act : .ask }
        // Words it wasn't sure of have to be a plain command.
        let words: Meant = m.sure < 0.5 ? (said == .likely ? .unsure : said == .unsure ? .people : said) : said
        // LordMouse is who they are talking with: it did something for them just now, or an AI is at work for them.
        let withIt = !m.people && (m.atWork ?? m.justNow)
        switch words {
        case .nothing: return .pass
        case .sure: return .act
        case .about: return withIt && m.told ? .act : .leave
        case .likely:
            // "Can you send me the address?" while it waits: that would make the task go on.
            if m.waits { return m.people ? .press : .ask }
            return withIt || !m.among ? .act : .press
        case .unsure:
            // "The blue one" is about what it just did. "Bring me the file" is for somebody all the same.
            return withIt && m.more ? .act : m.people ? .leave : .ask
        case .people: return .leave
        }
    }

    // MARK: all that was said

    /// How likely words were for LordMouse. `english`: whether they were said in English.
    public static func byWords(_ said: String, english: Bool = true) -> Meant {
        // "Again?" and "Home?" are asked of whoever is there.
        if english, said.trimmingCharacters(in: .whitespaces).hasSuffix("?"), words(said).count == 1 { return .unsure }
        if plain(said) { return .sure }
        guard english else { return .likely }
        // "Do I have Photoshop installed?" is about this Mac. "Do we have the heater installed?" isn't.
        let asks = Apps.asks(said)
        var house = false
        if case .one(let n)? = asks { house = fitted(n, said) && !Apps.sure(said) }
        if asks != nil, !house { return .likely }
        func rate(_ s: String) -> Meant { plain(s) ? .sure : one(words(s)) }
        let all = sentences(said).flatMap { s -> [Meant] in
            // "Print me a copy too, would you?" is asked of whoever is there. "Scroll down, would you?" can only be done here.
            if let rest = beforeWouldYou(s) { return [plain(rest) ? .sure : min(rate(rest), .unsure)] }
            return aroundCanYou(s).map(rate)
        }
        let best = all.max() ?? .nothing
        // People who talk for a while say something that could be a request, too.
        let theirs = all.filter { $0 == .people || $0 == .about }.count
        let w = words(said)
        let favour = theirs > 0 && sentences(said).contains { s in after(bare(s), M.youCan) != nil && !s.contains(",") }
        let inTheirTime = w.indices.contains { after(Array(w[$0...]), M.inTheirTime) != nil }
        return house || theirs * 2 >= all.count && (theirs > 1 || favour) || inTheirTime ? min(best, .unsure) : best
    }

    /// Whether words are something to do, and not only about something: "open YouTube", but not "settings" or "the blue one".
    public static func orders(_ said: String) -> Bool {
        let w = bare(said)
        return w.count > 1 && (plain(said) || (!M.be.contains(w[1]) && [.pc, .either].contains(plainly(w[0]))))
    }
    /// Whether words can go on from what LordMouse did or said last: "the blue one", "a bit bigger", "not that one, the other one".
    public static func goesOn(_ said: String) -> Bool {
        let w = bare(said)
        guard let first = w.first, w.count < 9, !any(w, M.life), plainly(first) != .human else { return false }
        if w.contains(where: { (M.others.contains($0) && !["it", "them", "they"].contains($0)) || ["you", "your", "yours", "yourself", "i", "me", "my", "anyone", "anybody", "someone", "somebody"].contains($0) }) { return false }
        return plainly(first) != .loose || w.contains { ["it", "that", "this", "again", "one", "ones"].contains($0) }
    }
    /// "Hello" is there to begin with, or to try out whether it hears.
    public static func greets(_ said: String) -> Bool { words(said).contains { ["hello", "hi", "hey", "morning", "afternoon", "evening", "there"].contains($0) } }
    /// Whether words ask for a yes or a no. A yes that follows is most likely the answer to that, and not to "Was that for me?".
    public static func yesOrNo(_ said: String) -> Bool {
        let w = bare(said)
        guard let first = w.first, !["what", "who", "whose", "whom", "which", "when", "where", "why", "how"].contains(first) else { return false }
        return said.trimmingCharacters(in: .whitespaces).hasSuffix("?") || (w.count > 2 && ["is", "are", "was", "were", "does", "did", "has", "can", "could", "should", "would", "will", "shall", "am", "may", "might"].contains(first))
            || (["do", "have"].contains(first) && ["you", "we", "i", "they", "these", "those"].contains(at(w, 1)))
    }

    /// Whether words say nothing by themselves, like the "please" that is left of "Stop, please".
    static func addsNothing(_ said: String) -> Bool { words(said).allSatisfy(M.fillers.contains) }
    /// How likely words were for LordMouse when a task was just told to stop. They may be the rest of that sentence, said after a
    /// breath: "Stop … the task". So only what plainly asks for something counts as a request then: an order, a wish or a question.
    public static func afterAStop(_ said: String, _ m: Meant) -> Meant {
        if m != .likely || orders(said) || Language.isQuestion(said) { return m }
        let w = bare(said)
        return (after(w, M.youCan) ?? after(w, M.iWant)).map { !$0.isEmpty } ?? false ? m : .unsure
    }

    /// Whether words are only against something: "not that one", "don't send it", "that's the wrong window".
    public static func turnsDown(_ said: String) -> Bool { throughout(said, against) }
    /// Whether words only say that something is wrong or wasn't wanted: those, and "I didn't ask for that".
    public static func complains(_ said: String) -> Bool { throughout(said) { against($0) || grumbles($0) } }
    /// Whether they can only be what is left of "Stop …": those, and "deleting my files".
    public static func leftOfAStop(_ said: String) -> Bool { throughout(said) { against($0) || grumbles($0) || trails($0) } }
    /// The rest of "Stop …": "deleting my files", "for a minute", "until I say so", "right there".
    private static func trails(_ w: [String]) -> Bool {
        if w[0].hasSuffix("ing") {
            let b = String(w[0].dropLast(3)), c = Array(b)
            let short = c.count > 2 && c[c.count - 1] == c[c.count - 2] ? String(c.dropLast()) : b
            if [b, b + "e", short].contains(where: { plainly($0) != .none }) { return true }
        }
        if ["until", "till", "before", "unless", "because"].contains(w[0]) { return w.count < 9 && ["i", "you", "it", "the", "that", "this", "we", "they"].contains(at(w, 1)) }
        // "For now", "with the mouse". Not "with the mouse, draw a circle".
        return ["for", "with", "right", "there", "here", "at"].contains(w[0]) && w.count < 7 && !w.dropFirst().contains { [.pc, .either].contains(plainly($0)) }
    }
    /// Between commas as well: "not that one, the other one" does ask for something. "No" and "please" by themselves say nothing here.
    private static func throughout(_ said: String, _ fits: ([String]) -> Bool) -> Bool {
        let all = sentences(said).flatMap { $0.split(separator: ",") }.map { bare(String($0)) }.filter { !$0.isEmpty }
        return !all.isEmpty && all.allSatisfy(fits)
    }
    private static func against(_ w: [String]) -> Bool {
        // "Don't forget the attachment" and "not only the first one" ask for more, and "don't stop" for the same.
        if begins(w, "do not") { return !["forget", "worry", "stop", "miss", "mind", "just", "only", "hesitate", "bother", "rush", "hurry", "you", "we", "they", "i", "know"].contains(at(w, 2)) }
        if w[0] == "not" { return !["only", "just", "bad", ""].contains(at(w, 1)) }
        if ["i do not want", "i do not need", "never do", "that is not", "it is not", "this is not"].contains(where: { begins(w, $0) }) { return true }
        return !M.asking.contains(w[0]) && w.count < 9 && w.contains { ["wrong", "incorrect"].contains($0) } && ![.pc, .either].contains(plainly(w[0]))
    }
    private static func grumbles(_ w: [String]) -> Bool {
        (w[0] == "leave" && w.last == "alone") || ["i did not", "i never", "i was not", "you did not", "you are not", "you should not", "you got it wrong", "you misunderstood", "you misheard"].contains { begins(w, $0) }
    }

    // MARK: another request altogether

    /// Whether words said while a task runs ask for something else, so that they take its place: "open Calculator", "play some music". A change
    /// goes on from the task: "use the blue one", "send it to Rosa". So does a small step, like "scroll down". What is doubtful counts as a
    /// change: the AI hears that as well, and nothing is lost.
    public static func beginsAnew(_ said: String, english: Bool = true) -> Bool {
        if !english { return sentences(said).count < 2 && opens(said) }
        let each = sentences(said)
        let empty = each.prefix { words($0).allSatisfy(M.leads.contains) }.count
        let begun = Array(each.prefix(empty + 1)), rest = each.dropFirst(empty + 1)
        let verb = begun.last.flatMap { bare($0).first } ?? ""
        var adds = true
        for s in rest {
            let w = words(s), lead = w.prefix(while: M.leads.contains), r = Array(w.dropFirst(lead.count))
            // "Write an email to Rosa. Don't send it yet." asks for that much. "Don't open it" after "open YouTube" takes it back.
            let only = begins(r, "do not") && r.count > 2 && r[2] != verb && !["stop", "bother", "worry", "mind", "do", "start", "begin"].contains(r[2])
            let all = " \(w.joined(separator: " ")) "
            let off = [" later ", " mistake ", " kidding ", " wrong ", " let me ", " i will do ", " talking to ", " in a minute ", " in a second ", " in a moment ", " in a bit ", " in a while ", " changed my mind ", " second thought ", " not for you ", " no need ", " never mind ", " not yet ", " not now ", " go on ", " carry on "].contains { all.contains($0) }
            if off || lead.contains(where: { ["no", "nope", "nah"].contains($0) }) || ["ignore", "forget", "cancel", "skip", "drop", "leave", "stop", "wait", "hold", "pause", "resume", "continue", "keep", "finish"].contains(at(r, 0))
                || (begins(r, "do not") && !only) || (complains(s) && !only) || (Talk.holdsBack(s) && !only) || Talk.order(s) != nil { return false }
            // "Send a message to Rosa. Tell her I'll be there." These words are the message.
            if ["send", "write"].contains(verb), ["tell", "say", "ask"].contains(at(r, 0)) { continue }
            // "Check my email. The code is in the last one." says something about the task under way.
            if goesBack(w) || w.last == "there" || w.contains("back") || w.contains("undo") { return false }
            adds = adds && (only || w.allSatisfy { M.leads.contains($0) || M.thanks.contains($0) || M.andThanks.contains($0) } || byWords(s) >= .likely)
        }
        return anew(begun.joined(separator: ", ")) && (adds || anew(said))
    }
    private static func opens(_ said: String) -> Bool {
        guard plain(said), let s = Language.steps(said).first, case .open? = Language.instant(s) else { return false }
        return true
    }
    private static func anew(_ said: String) -> Bool {
        let all = words(said), lead = Array(all.prefix(while: M.leads.contains)), full = Array(all.dropFirst(lead.count))
        guard let first = full.first else { return false }
        // "Open YouTube in a new tab" is what "open YouTube" is.
        let w = withoutPlace(full)
        // "Yes, open Finder" may only agree with what it is doing.
        let agrees = lead.contains { ["yes", "yeah", "yep", "yup"].contains($0) }
        let opening = opens(said) || (!agrees && (!lead.isEmpty || w.count < full.count) && opens(w.joined(separator: " ")))
        if lead.contains(where: { ["and", "then", "also", "but", "because", "no", "nope", "nah", "maybe", "perhaps"].contains($0) }) { return false }
        // "Open it", "send that file".
        if goesBack(w) || [1, 2].contains(where: { ["it", "them", "those", "these"].contains(at(w, $0)) }) || at(w, 1) == "that" { return false }
        // "Open a window, please" is about the room, or a step in a browser. "Open the file" is about what it works on.
        if first == "open", w.contains("window") { return false }
        if first == "open", at(w, 1) == "the", w.count == 3, ["file", "files", "document", "picture", "photo", "image", "video", "email", "message", "page", "link", "tab"].contains(w[2]) { return false }
        if opening { return true }
        let makes = ["create", "write", "generate", "upload"].contains(first), joins = ["to", "with", "about", "of", "for", "from", "in", "on", "at", "under", "over", "into", "by", "that", "saying", "called", "named"]
        func time(_ from: Int) -> Bool { w.dropFirst(from).contains(where: M.days.contains) }
        // Where in the work under way, or how often in it: "at the end", "for each year". Not "at the end of the week" and "every Monday".
        let there = w.indices.contains { i in ["at", "from", "to", "on"].contains(w[i]) && at(w, i + 1) == "the" && ["end", "top", "bottom", "start", "beginning", "middle", "left", "right", "side"].contains(at(w, i + 2)) && !time(i + 3) }
        let every = !["search", "schedule"].contains(first) && w.indices.contains { i in w[i] == "for" && (makes ? ["each", "every", "all"].contains(at(w, i + 1)) : ["each", "every"].contains(at(w, i + 1)) && !time(i + 2)) }
        // "Now send it" goes on with it as well.
        if there || every || lead.contains("now") { return false }
        // "Share this document with Rosa" is about what it works on. "Close this window" and "audit this report in ChatGPT" aren't.
        let this = w.contains("this")
        let elsewhere = this && first != "open" && w.indices.contains { i in ["in", "with", "using"].contains(w[i]) && any(Array(w[(i + 1)...].prefix(1)), M.pc) && !any(Array(w[(i + 1)...].prefix(1)), M.stepsOn) }
        // "A summary of the page" is a part of the work. "An email with a summary" is something of its own.
        let tail = Array(w.dropFirst(["for", "about"].contains(at(w, 1)) ? 2 : 1))
        let what = Array(tail.prefix { !joins.contains($0) }), of = Array(tail.prefix { !joins.contains($0) || ["about", "of", "from"].contains($0) })
        let part = makes && first != "upload" && any(what, M.parts)
        // "Upload a photo" is a step as well, and "upload my last photo" is not.
        let whose = first == "upload" ? ["my", "last", "latest"] : ["my", "a", "an", "new", "last", "latest"]
        // "From my desktop" says where it is.
        func place(_ i: Int) -> Bool { i > what.count && of[i] == "my" && ["desktop", "download", "downloads", "document", "documents", "phone", "computer", "laptop", "pc", "mac", "drive"].contains(at(of, i + 1)) }
        let named = of.indices.contains { whose.contains(of[$0]) && !place($0) } || (first != "upload" && w.dropFirst().contains { ["today", "tomorrow"].contains($0) })
        // Of a thing on a computer these are a task of their own when they say whose or which it is: "check my email". "The report" can be what this
        // task is about, and a button or a link is a step in it.
        let rest = Array(w.dropFirst())
        let own = any(rest, M.pc) && !part && (elsewhere || (!any(rest, M.stepsOn) && ((this && first == "close") || named)))
        switch first {
        case "play", "google", "launch": return w.count > 1 && !["the", "from", "at", "on", "back", "only", "just", "faster", "slower", "louder"].contains(w[1])
        case "search": return at(w, 1) == "for" && w.count > 2
        case "send", "share", "write", "create", "generate", "open", "close", "download", "upload", "find", "show", "check", "read", "translate", "summarize", "summarise", "compare", "schedule", "install", "uninstall", "audit", "review": return own
        default: return false
        }
    }
    /// What is asked for, with the "now" that was said before it: "now write a message to Rosa" is the next step in the task under way.
    public static func withNow(_ asked: String, heard: String) -> String {
        let h = words(heard), w = words(asked)
        guard !w.isEmpty, h.count >= w.count, let i = (0...(h.count - w.count)).first(where: { Array(h[$0..<($0 + w.count)]) == w }) else { return asked }
        return h[..<i].contains("now") ? "now \(asked)" : asked
    }
    /// Whether something in these words is about what was there before: "the second one", "a cheaper flight", "in Chrome instead".
    private static func goesBack(_ w: [String]) -> Bool {
        w.indices.contains { i in
            switch w[i] {
            // "Next Monday" and "later today" say when.
            case "next": return !M.days.contains(at(w, i + 1)) || (i > 0 && w[i - 1] == "the")
            case "later": return !["", "today", "tonight", "tomorrow", "this", "on", "in", "at"].contains(at(w, i + 1))
            // "Play Closer by the Chainsmokers" names a song. "Play better music" doesn't.
            case let x where M.ofTwo.contains(x): return i != 1 || w[0] != "play" || ["music", "song", "songs", "stuff", "tracks", "tunes"].contains(at(w, 2))
            case let x: return ["one", "ones", "instead", "too", "same", "other", "others", "another", "rest", "again", "else", "also", "before", "first", "second", "third", "previous", "different"].contains(x)
                || ["after that", "as well", "when you", "once you", "when it", "once it", "after you"].contains("\(x) \(at(w, i + 1))")
            }
        }
    }
    private static func withoutPlace(_ w: [String]) -> [String] {
        guard let i = w.lastIndex(of: "in"), i > 1 else { return w }
        let place = w[(i + 1)...]
        return place.allSatisfy { ["a", "an", "another", "the", "new", "separate", "private", "incognito", "browser", "window", "tab", "please"].contains($0) } && (place.contains("window") || place.contains("tab")) ? Array(w[..<i]) : w
    }
    /// Whether a request holds these words already: "open YouTube", while it does "Open YouTube and find a video about baking bread".
    public static func holds(_ request: String, _ said: String) -> Bool {
        func bare(_ s: String) -> String { " " + Language.norm(s).split(separator: " ").map(String.init).filter { !M.leads.contains($0) }.map { $0 + " " }.joined() }
        return bare(said).count > 1 && bare(request).contains(bare(said))
    }

    /// Whether what is "installed" is something in a house, or somebody has it done, and it is no app.
    private static func fitted(_ name: String, _ said: String) -> Bool {
        let w = words(name), all = words(said)
        if w.isEmpty || all.contains(where: { ["app", "apps", "application", "program", "software", "pc", "mac", "computer", "laptop"].contains($0) }) { return false }
        // A product is written with capitals and without "the": "Candy Crush", and not "the AC".
        let i = all.count >= w.count ? (0...(all.count - w.count)).first { Array(all[$0..<($0 + w.count)]) == w } : nil
        let withThe = i.map { $0 > 0 && ["the", "my", "our", "your", "new"].contains(all[$0 - 1]) } ?? false
        let named = w.filter { $0 != "office" }
        func house(_ x: String) -> Bool { any([x], M.life) || any([x], M.opened) || any([x], M.builtIn) }
        if !withThe, !named.allSatisfy(house), name.split(separator: " ").allSatisfy({ $0.first!.isUppercase || $0.first!.isNumber }) { return false }
        return named.first.map(M.others.contains) ?? false || named.contains("getting") || named.contains(where: house)
    }

    /// A command LordMouse knows by itself, which nobody says to a person. The first step tells: "open YouTube and play a song".
    private static func plain(_ said: String) -> Bool {
        guard let first = Language.steps(said).first else { return false }
        let n = Language.norm(first), w = bare(said)
        // People say these to each other as well.
        if ["take that back", "cut it", "cut that", "copy that", "go up", "go down", "further down", "enter", "press down", "press harder", "hit him", "hit her"].contains(n) { return false }
        // "Can you open the mail?" and "let's go to the store" can be said to anybody. "Can you scroll down?" can't.
        let put = after(w, M.youCan) != nil || begins(w, "let us")
        func theirs(_ l: [String]) -> Bool { w.contains(where: l.contains) }
        // With somebody else in the room "down a bit" and "a bit louder" are as likely for them.
        if Quick.find(first) != nil { return n.range(of: onlyHere, options: .regularExpression) != nil }
        switch Language.instant(first) {
        case .open(let what)?: return !put && !n.hasPrefix("go to ") && Finder_.resolve(what, apps: Apps.now().names) != nil
        // "Type your password", "type it again", "type faster".
        case .type?: return n.hasPrefix("type ") && !put && !theirs(["your"]) && !["it", "that", "this", "faster", "slower", "again", "here"].contains(at(w, 1))
        // "Search your bag", "search the car".
        case .search?: return n.hasPrefix("search ") && !put && !theirs(["your", "his", "her", "their"]) && (n.hasPrefix("search for ") || !any(Array(w.dropFirst()), M.life))
        // "Remember to call mum", "tell me when you're ready", "change the subject to football".
        case .remember?, .forgetAll?, .watch?, .set?, .recall?, .expect?, nil: return false
        case .click?: return !put && any(w, M.pc)
        default: return true
        }
    }
    /// What only a computer has, so that nobody says it to a person: "scroll down a bit", "next tab".
    private static let onlyHere = #"\b(?:scroll\w*|page|pages|tab|tabs|volume|mute|unmute|muted|sound|audio|click|clicks|mouse|cursor|pointer|minimi[sz]e|maximi[sz]e|full ?screen|snap|dock|drag|command|cmd|control|ctrl|option|shift|alt|key|keys|arrow|press|browser|app|application|switch|mac|computer|laptop)\b"#

    // MARK: words

    private typealias M = MeantWords
    private static func at(_ w: [String], _ i: Int) -> String { w.indices.contains(i) ? w[i] : "" }
    /// Whether a word is in a set, by itself or as one of several: "tabs" is there with "tab".
    private static func inSet(_ s: Set<String>, _ w: String) -> Bool {
        if s.contains(w) { return true }
        guard w.hasSuffix("s"), w.count > 3 else { return false }
        let x = String(w.dropLast())
        return s.contains(x) || (x.hasSuffix("e") && s.contains(String(x.dropLast())))
    }
    private static func any(_ w: [String], _ s: Set<String>) -> Bool { w.contains { inSet(s, $0) } }
    private static func bare(_ s: String) -> [String] { Array(words(s).drop(while: M.leads.contains)) }
    private static func begins(_ w: [String], _ start: String) -> Bool { let s = start.split(separator: " ").map(String.init); return w.count >= s.count && Array(w.prefix(s.count)) == s }
    /// What is left after one of these beginnings, the longest that fits.
    private static func after(_ w: [String], _ starts: [String]) -> [String]? {
        starts.filter { begins(w, $0) }.map { $0.split(separator: " ").count }.max().map { Array(w.dropFirst($0)) }
    }

    /// Where one sentence ends and the next begins. "Drop.app" is one word.
    private static func sentences(_ s: String) -> [String] {
        let c = Array(s); var out = [""]
        for (i, x) in c.enumerated() {
            if ".?!;\n".contains(x), i + 1 >= c.count || c[i + 1].isWhitespace { out.append("") } else { out[out.count - 1].append(x) }
        }
        return out.filter { $0.contains { $0.isLetter || $0.isNumber } }
    }
    /// What is asked for in "close the door, would you?". Nil when a sentence doesn't end like that.
    private static func beforeWouldYou(_ s: String) -> String? {
        guard let r = s.range(of: #"[ ,](?:(?:would|will|can|could) you(?: please)?|won['’]t you|would you mind)[^\p{L}\p{N}]*$"#, options: [.regularExpression, .caseInsensitive]) else { return nil }
        let rest = String(s[..<r.lowerBound]).trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        // "What else can you" is a piece of a question.
        return words(rest).first.map { !M.asking.contains($0) } ?? false ? rest : nil
    }
    /// "The text is too small, can you zoom in": what is asked for stands behind the comma. So it does in "once it's open, scroll down".
    private static func aroundCanYou(_ s: String) -> [String] {
        let low = s.lowercased()
        var cut = [", can you ", ", could you ", ", would you ", ", please "].compactMap { low.range(of: $0)?.lowerBound }.filter { $0 > low.startIndex }.min()
        if cut == nil, let x = bare(s).first, ["once", "when", "whenever", "if", "after", "before", "as"].contains(x), let from = low.range(of: x) { cut = low.range(of: ", ", range: from.lowerBound..<low.endIndex)?.lowerBound }
        return cut.map { [String(low[..<$0]), String(low[low.index($0, offsetBy: 2)...])] } ?? [s]
    }
    private static let short = ["let's": "let us", "lets": "let us", "gonna": "going to", "wanna": "want to", "gotta": "have to", "gimme": "give me", "lemme": "let me", "cannot": "can not", "can't": "can not", "cant": "can not", "won't": "will not",
        "dunno": "do not know", "dont": "do not", "didnt": "did not", "doesnt": "does not", "isnt": "is not", "im": "i am", "ive": "i have", "whats": "what is", "thats": "that is", "theres": "there is",
        "wheres": "where is", "hows": "how is", "whos": "who is", "ya": "you", "u": "you"]
    /// The words, with the short forms written out: "I'm" is "i am", "let's" is "let us", "don't" is "do not", "today's" is "today".
    static func words(_ s: String) -> [String] {
        var out: [String] = []
        let lower = s.lowercased().replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "‘", with: "'")
        for part in lower.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }) {
            let w = part.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
            if w.isEmpty { continue }
            if let two = short[w] { out += two.split(separator: " ").map(String.init); continue }
            if let (e, more) = [("n't", "not"), ("'re", "are"), ("'ve", "have"), ("'ll", "will"), ("'d", "would"), ("'m", "am")].first(where: { w.hasSuffix($0.0) }) { out += [String(w.dropLast(e.count)), more]; continue }
            guard w.hasSuffix("'s") else { out.append(w); continue }
            let b = String(w.dropLast(2))
            out.append(b)
            if ["it", "that", "this", "there", "here", "what", "who", "where", "when", "how", "why", "he", "she", "everything", "something", "everyone", "name"].contains(b) { out.append("is") }
        }
        // "No one reads that" is about nobody. "No, one is enough" has its comma.
        if lower.contains("no one"), let i = out.indices.dropFirst().first(where: { out[$0 - 1] == "no" && out[$0] == "one" }) { out[i - 1] = "nobody"; out.remove(at: i) }
        // "Look up the train times" is a search, and "work out what that comes to" finds something. "Look up, there's a bird" and "work out every day" don't.
        var i = 0
        while i + 2 < out.count {
            if ["look up", "look for", "figure out", "work out"].contains("\(out[i]) \(out[i + 1])"),
               !["there", "here", "at", "when", "now", "from", "and", "to", "in", "on", "with", "every", "everybody", "everyone", "guys", "more", "your"].contains(out[i + 2]) { out[i] = out[i + 1] == "up" ? "google" : "find"; out.remove(at: i + 1) }
            i += 1
        }
        return out
    }

    // MARK: one sentence

    private static func one(_ all: [String]) -> Meant {
        guard !all.isEmpty else { return .nothing }
        if all.allSatisfy(M.fillers.contains) || (!M.asking.contains(all[0]) && any(all, M.thanks) && all.allSatisfy { M.thanks.contains($0) || M.andThanks.contains($0) || M.leads.contains($0) }) { return .nothing }
        // "Oh no", "well, okay".
        if all.count > 1, all.allSatisfy(M.leads.contains) { return .nothing }
        var w = all
        while w.count > 1, M.leads.contains(w[0]) { w.removeFirst() }
        if w.count == 1 { return oneWord(w[0], ledUpTo: all.count > 1) }
        if let r = after(w, M.youCan) {
            let rest = Array(r.drop(while: M.leads.contains))
            // "Can you hear me?" is for LordMouse, or for whoever is on the phone.
            return begins(rest, "hear me") ? .unsure : begins(rest, "see my") ? .likely : command(rest)
        }
        // "Good morning, what's on today?"
        if let rest = after(w, ["good morning", "good afternoon", "good evening"]), rest.count > 2 { return one(rest) }
        // "Give me five", "give me two more minutes". Not "give me five ideas".
        if begins(w, "give me"), w.count < 7, !any(w, M.pc), w.count == 3 && ["two", "five", "ten"].contains(w[2]) || w.dropFirst(2).contains(where: { ["minutes", "minute", "seconds", "second", "secs", "hour", "hours", "days"].contains($0) }) { return .people }
        // "Honestly, the price of onions these days."
        if let rest = after(w, M.opinion), !rest.isEmpty { return min(one(rest), .unsure) }
        if let rest = after(w, M.saidToPeople) { return any(rest, M.pc) ? .unsure : .people }
        // "One more episode and then bed", "both of them".
        if begins(w, "one more") { return .unsure }
        if w.count < 5, w[1] == "of", ["both", "all", "one", "none", "neither", "either", "some", "most", "two", "three"].contains(w[0]) { return .unsure }
        if let rest = after(w, ["i am looking for", "looking for", "i was looking for"]) { return any(rest, M.life) && !any(rest, M.pc) ? .unsure : .likely }
        if let rest = after(w, ["i want to know", "i need to know", "i would like to know", "do you know", "tell me", "i wonder"]) {
            if M.asking.contains(at(rest, 0)) { return question(rest) }
            if rest.count > 2, ["if", "whether"].contains(rest[0]) { return min(whether(rest), w[1] == "wonder" ? .unsure : .likely) }
            // "Tell me you didn't delete it."
            if w[0] == "tell", let x = rest.first, M.others.contains(x) || ["you", "i"].contains(x) { return .people }
        }
        if let rest = after(w, M.iWant) { return wish(rest) }
        if let rest = after(w, ["let me hear", "let me watch", "let me listen to"]), !rest.isEmpty, !any(rest, M.others), !any(rest, M.life), !any(rest, M.pc) { return .unsure }
        if let rest = after(w, M.allOfUs) {
            // "Let's play some music" is for LordMouse. "Let's go" and "we should tell him" aren't.
            return M.together.contains(at(rest, 0)) || !any(rest, M.pc) ? .people : min(command(rest), w[0] == "let" ? .likely : .unsure)
        }
        if let rest = after(w, M.iSaid) { return any(rest, M.others) || rest.isEmpty ? .people : max(command(rest), .unsure) }
        // "Do it again" is no question, and "have a look" isn't either.
        if M.asking.contains(w[0]), !["do", "have"].contains(w[0]) || ["you", "we", "i", "they", "he", "she", "these", "those"].contains(w[1]) { return question(w) }
        // "Mark is here" and "sound is off" begin with a name for something, not with something to do.
        return verb(w[0]) != nil && !M.be.contains(w[1]) ? command(w) : statement(w)
    }
    private static func oneWord(_ w: String, ledUpTo: Bool) -> Meant {
        if Quick.find(w) != nil { return .sure }
        if inSet(M.pc, w) || Finder_.resolve(w, apps: Apps.now().names) != nil { return .likely }
        return M.others.contains(w) || M.be.contains(w) || M.cutOff.contains(w) || M.human.contains(w) || (ledUpTo && w == "i") ? .people : .unsure
    }

    private enum Verb { case pc, either, loose, human, none }
    private static func plainly(_ w: String) -> Verb { M.pcVerbs.contains(w) ? .pc : M.verbs.contains(w) ? .either : M.loose.contains(w) ? .loose : M.human.contains(w) ? .human : .none }
    /// What is to be done, and whether the word was in another form: "paused the video" is what comes out of "pause the video" when its end
    /// runs into the next word.
    private static func verb(_ w: String) -> (Verb, other: Bool)? {
        if plainly(w) != .none { return (plainly(w), false) }
        var tries = [["gave": "give", "given": "give", "giving": "give", "sent": "send", "shown": "show", "made": "make", "making": "make", "found": "find", "wrote": "write", "written": "write", "writing": "write"][w] ?? ""]
        for end in ["s", "es", "d", "ed", "ing"] where w.hasSuffix(end) {
            let b = String(w.dropLast(end.count)); tries.append(b)
            if end == "ing" { tries.append(b + "e") }
            // "Skipped", "stopping".
            if b.count > 3, b.last == b.dropLast().last { tries.append(String(b.dropLast())) }
        }
        for t in tries { let v = plainly(t); if v != .none { return v == .pc || v == .either ? (v, true) : nil } }
        return nil
    }
    private static func isPC(_ w: String) -> Bool { verb(w).map { $0.0 == .pc } ?? false }
    private static func does(_ w: String) -> Bool { verb(w).map { $0.0 == .pc || $0.0 == .either } ?? false }

    /// Whether something is somebody's, or done with somebody: "check your email", "take the camera with you".
    private static func theirs(_ w: [String]) -> Bool {
        let to = ["behind", "with", "beside", "near", "to", "from", "around", "show", "tell", "give", "send", "ask", "see", "help", "bring", "text", "email", "get", "teach", "thank", "remind"]
        return w.indices.contains { i in w[i] == "your" ? !itsOwn(w[0], Array(w[(i + 1)...])) : w[i] == "yours" || (w[i] == "you" && i > 0 && to.contains(w[i - 1])) }
    }
    /// Whether "your" is about LordMouse: "change your voice", "show me your settings". People say "lower your voice" to each other.
    private static func itsOwn(_ first: String, _ rest: [String]) -> Bool {
        switch rest.first(where: { !["own", "last", "first", "old", "new", "current", "default", "keyboard", "speaking", "previous"].contains($0) }) ?? "" {
        case "setting", "settings", "shortcut", "version", "model", "history", "memory": true
        case "voice", "accent", "language": !["lower", "raise", "drop", "keep", "mind", "watch"].contains(first)
        case "name": ["change", "say", "tell"].contains(first)
        case "answer": ["repeat", "read", "copy", "save", "translate", "shorten", "summarize", "summarise"].contains(first)
        default: false
        }
    }

    /// Something to do: how likely it is for LordMouse to do. "Check your email" is said to whoever has one.
    private static func command(_ w: [String]) -> Meant { theirs(w) ? min(toDo(w), .unsure) : toDo(w) }
    private static func toDo(_ w: [String]) -> Meant {
        guard let first = w.first else { return .unsure }
        // "Don't open that" and "don't forget the attachment": about what it does. "Don't cry", "don't use your phone": not.
        if begins(w, "do not") {
            guard w.count > 2 else { return .people }
            let what = w[2], rest = Array(w.dropFirst(3))
            let here = does(what) || (what == "use" && rest.contains { ["it", "that", "this", "these", "those", "one", "ones"].contains($0) })
            let toSomebody = theirs(rest) || any(rest, M.others) || any(rest, M.life) || M.human.contains(what) || ["tell", "ask", "let", "talk", "speak", "look", "wait", "say", "be"].contains(what)
            return here || (any(rest, M.pc) && !toSomebody) ? .unsure : .people
        }
        guard let (kind, other) = verb(first) else { return statement(w) }
        let rest = Array(w.dropFirst()), next = at(rest, 0)
        // "Call it holiday plans" gives something a name.
        if ["call", "name"].contains(first), rest.count > 1, ["it", "this", "that"].contains(next) { return .likely }
        // "Send me the address", "send him the invoice": as often said to somebody who has it.
        if ["send", "forward", "bring", "email", "text", "message", "hand", "share", "drop"].contains(first), rest.count > 1, ["me", "us", "him", "her", "them"].contains(next) { return .unsure }
        // "Wake me up in twenty minutes": an alarm can, and so can a friend.
        if begins(w, "wake me") { return .unsure }
        // "Message Rosa that the keys are under the mat": whatever is in it, a computer sends it.
        if ["message", "email", "text"].contains(first), !rest.isEmpty { return .likely }
        // "Tell Neha I am running late" can be a message as well. "Tell your brother to come" can't.
        if ["tell", "ask"].contains(first), rest.count > 2, !["your", "me", "us", "you"].contains(next), !any(rest, M.pc) { return .unsure }
        // "Remind me in an hour to drink water": whatever it is about. "Remind me again why we came" is for whoever knows.
        if begins(w, "remind me") {
            let asks = rest.dropFirst().prefix(3).contains { ["why", "who", "how", "again"].contains($0) || (["what", "where", "which"].contains($0) && !any(rest, M.pc)) }
            return rest.count < 2 || asks ? .unsure : .likely
        }
        // "Look at this picture of my son": shown to somebody. "Print the picture of my son" isn't.
        if ["look", "see", "show", "watch", "take", "give", "get", "have", "share", "check"].contains(first), rest.contains(where: { ["picture", "pictures", "photo", "photos", "pic", "pics", "video", "videos", "selfie", "selfies"].contains($0) }), any(rest, M.kin) { return .unsure }
        // "Skip five minutes", "go back ten seconds": about what is playing.
        if rest.contains(where: { ["second", "seconds", "minute", "minutes"].contains($0) }), ["skip", "rewind"].contains(first) || (["go", "jump"].contains(first) && ["back", "forward", "ahead"].contains(next)) { return .likely }
        // A page sells seats, and an app has a whiteboard. "Write it on the whiteboard" is about the one on the wall.
        func onScreen(_ x: String) -> Bool {
            x.hasPrefix("seat") && ["book", "reserve", "find", "choose", "select", "pick"].contains(first) || x.hasPrefix("whiteboard") && !["write", "draw", "put", "wipe", "clean", "erase", "look", "bring", "move", "use"].contains(first)
        }
        let pc = any(rest, M.pc), life = rest.contains { inSet(M.life, $0) && !onScreen($0) }, others = any(rest, M.others)
        // "Check what the pound is worth": a question in other words.
        if first == "check", rest.count > 2, !life, !others, !rest.contains("your") {
            if ["if", "whether"].contains(next) { return whether(rest) }
            if M.asking.contains(next) { return question(rest) }
        }
        if ["back", "forward", "next", "up", "down", "left", "right"].contains(next), ["go", "move"].contains(first) || (first == "turn" && ["up", "down"].contains(next)), !life { return .likely }
        // "…, can you get me in?" says nothing about whose it is.
        let yours = rest.indices.contains { i in ["yours", "yourself", "yourselves"].contains(rest[i]) || (rest[i] == "your" && !itsOwn(first, Array(rest[(i + 1)...]))) || (rest[i] == "you" && !(i > 0 && ["can", "could", "would", "will"].contains(rest[i - 1]))) }
        let byHand = M.byHand.contains(first)
        // "Open the window, it's boiling in here."
        let ofARoom = pc && rest.filter { inSet(M.pc, $0) }.allSatisfy { $0.hasPrefix("window") } && (any(rest, M.room) || life)
        // "Open the first one", "close the other one".
        let picks = rest.count > 1 && rest.contains { ["one", "ones", "tab"].contains($0) } && rest.contains { ["first", "second", "third", "fourth", "fifth", "last", "next", "previous", "other", "top", "bottom"].contains($0) }
        let m: Meant
        switch kind {
        case .pc:
            m = first == "google" ? .likely : !pc && (life || yours || (first == "search" && others) || ["here", "harder", "faster", ""].contains(next)) || (yours && rest.count < 4) ? .unsure : .likely
        case .either:
            // "Give me five ideas for a birthday gift." "Give me a glass of water" is for whoever has it.
            if first == "give", next == "me", any(Array(rest.dropFirst().prefix(5)), M.answers) { m = .likely }
            else if ofARoom { m = .unsure }
            // Which one, on a computer?
            else if first == "open", rest.allSatisfy({ ["the", "a", "that", "window", "windows"].contains($0) }) { m = .unsure }
            else if pc { m = .likely }
            // "Turn on gift wrap": something with a name.
            else if ["turn", "switch"].contains(first), ["on", "off", ""].contains(next), rest.count > 1, !life, !yours, !others { m = .likely }
            // "Order a pizza", "call a taxi": a computer can, and so can whoever is there.
            else if life, !yours, !others, first == "order" || (first == "call" && any(rest, M.ordered)) { m = .unsure }
            // "Close the door behind you", "finish your homework". "Close them" can be about windows.
            else if byHand, life || yours || rest.contains(where: { M.others.contains($0) && !["they", "them", "their", "theirs"].contains($0) }) { m = .people }
            else if byHand, picks, !["give", "drop", "buy"].contains(first) { m = .likely }
            // "Open Zendry", "open the harbour": a name LordMouse doesn't know, or one that was heard wrong.
            else if first == "open", !any(rest, M.opened), rest.contains(where: { !["the", "a", "an", "my", "up", "it", "this", "that", "these", "those", "one", "ones", "here", "there", "now", "again", "for", "me", "wide"].contains($0) }) { m = .likely }
            else if byHand || yours { m = .unsure }
            // "Show me", "send her": nothing to go by.
            else if life || rest.allSatisfy({ ["me", "him", "her", "us", "you"].contains($0) }) { m = .unsure }
            // "Stop crying": no word for what a computer does.
            else if ["stop", "start", "finish"].contains(first), next.hasSuffix("ing"), next.count > 4, !isPC(next) { m = .unsure }
            else { m = any(rest, M.be) && others ? .unsure : .likely }
        case .loose: m = pc ? .likely : others && ["tell", "ask"].contains(first) ? .unsure : life || others ? .people : .unsure
        case .human, .none: m = pc ? .unsure : .people
        }
        return other && (!pc || rest.contains { ["yesterday", "ago", "earlier"].contains($0) }) ? min(m, .unsure) : m
    }

    /// "If the pharmacy is open", as the question it is.
    private static func whether(_ rest: [String]) -> Meant { question(["is"] + rest.dropFirst()) }

    /// What follows "I want", "I need to" or "help me".
    private static func wish(_ rest: [String]) -> Meant {
        guard let first = rest.first else { return .people }
        // "I'd like that."
        if rest.count == 1, ["it", "that", "this"].contains(first) { return .people }
        // "I need to talk to you about the project."
        if M.together.contains(first), !rest.contains(where: { ["lordmouse", "claude", "chatgpt", "ai"].contains($0) }) { return .people }
        if any(rest, M.pc) { return theirs(rest) ? .unsure : .likely }
        // "I want to order a pizza", "I need a taxi": a computer can do something about it, and so can a friend.
        let does = isPC(first) || ["order", "buy", "book", "find", "call", "send", "write", "reserve", "arrange", "plan", "compare"].contains(first), kind = verb(first)?.0
        if any(rest, M.ordered) || (any(rest, M.life) && does), first != "you", kind != .loose, kind != .human { return .unsure }
        if any(rest, M.life) || any(rest, M.others) || first == "you" { return .people }
        switch kind {
        // "I need to pay the electricity bill." "I want to watch something about penguins": a computer can show it.
        case .loose? where first == "pay" || (["watch", "listen", "hear", "see", "know", "learn"].contains(first) && rest.count > 1): return .unsure
        case .loose?, .human?: return .people
        case nil: return rest.count > 10 || ["it", "that", "this", "to"].contains(first) ? .unsure : .likely
        default: return command(rest)
        }
    }

    private static let didIt: Set<String> = ["left", "took", "ate", "drank", "used", "moved", "touched", "broke", "turned", "switched", "closed", "opened", "shut", "locked", "parked", "hid", "brought", "put", "borrowed", "dropped", "stole"]
    private static let aroundThem: Set<String> = ["it", "my", "our", "window", "printer", "laptop", "computer", "keyboard", "mouse", "camera", "speaker", "speakers", "headphones", "charger", "calculator", "phone", "cable"]
    private static let comeAndGo: Set<String> = ["anyone", "anybody", "someone", "somebody", "coming", "sitting", "waiting", "eating", "sleeping", "leaving"]
    private static func question(_ w: [String]) -> Meant {
        // What is left of "tell me who …".
        if w.count < 2 { return .unsure }
        let pc = any(Array(w.dropFirst()), M.pc), near = Array(w.dropFirst().prefix(5))
        func starts(_ l: [String]) -> Bool { l.contains { begins(w, $0) } }
        // "What about", "why not": half a question, which a talk is full of.
        if starts(["what about", "how about", "what if", "how come", "why not", "what else", "what happened", "what now", "what is that", "what is this", "what is it", "what is wrong", "who is it", "who is that", "who was that", "who was it", "what was that", "what was it"]) { return pc ? .likely : .unsure }
        if starts(["is that", "is this", "is it"]), w.count < 3 || (w.count < 5 && w.dropFirst(2).contains { ["right", "true", "ok", "okay", "fine", "correct", "so", "you", "him", "enough", "real", "all"].contains($0) }) { return .people }
        // "How did the interview go?" is about somebody's day. Only a computer knows how the download is going.
        let went = starts(["how did", "how is", "how are"]) && w.dropFirst(3).contains { ["go", "going"].contains($0) }
            && !w.contains { ["download", "upload", "update", "export", "import", "backup", "scan", "build", "search", "installation"].contains($0.hasSuffix("s") ? String($0.dropLast()) : $0) }
        if went || starts(["how was", "how were"]) { return pc ? .unsure : .people }
        // "Who left the window open?": whoever was there knows. "Who took that photo?" can be looked up.
        if w[0] == "who", didIt.contains(w[1]), w.dropFirst(2).contains(where: { aroundThem.contains($0) || inSet(M.life, $0) || inSet(M.opened, $0) }) { return .unsure }
        // "How do you spell it?" asks how anybody would.
        if begins(w, "how do you"), w.count > 3, ["say", "pronounce", "use", "get"].contains(w[3]) || does(w[3]) { return .likely }
        if near.contains(where: { ["you", "your", "yours", "yourself"].contains($0) }) {
            // What LordMouse can be asked about itself. "Is there a setting to change your voice?"
            if near.contains("your"), w.contains(where: { ["setting", "settings", "shortcut", "voice", "language", "version", "model"].contains($0) }) { return .likely }
            let itself = ["doing", "there", "listening", "hear", "ready", "finished", "finish", "done", "working", "name", "help", "able", "do", "understand", "say", "said"]
            if any(w, M.life) { return .people }
            return pc || w.dropFirst().contains(where: does) || (w.count < 8 && itself.contains(w.last!)) || begins(w, "what are you doing") || (begins(w, "are you") && itself.contains(w[min(2, w.count - 1)])) ? .unsure : .people
        }
        if near.contains(where: M.others.contains) {
            // "What did Rosa say in her last message?" A computer can look.
            if ["what", "when", "which", "where"].contains(w[0]), w.contains(where: { ["message", "messages", "email", "emails", "mail", "chat"].contains($0) }) { return .likely }
            // "How old is she?", "where was he born?"
            let about = near.contains(where: M.third.contains) && ["what", "who", "whose", "where", "when", "how", "which"].contains(w[0]) && w.count < 10 && !w.contains { inSet(M.life, $0) && !inSet(M.family, $0) }
            return pc || w.count < 4 ? .unsure : about ? .about : .people
        }
        // "What did Rosa say in her last message?", with the name first.
        if any(w, M.others), ["what", "when", "which", "where"].contains(w[0]), w.contains(where: { ["message", "messages", "email", "emails", "mail", "chat"].contains($0) }) { return .likely }
        // "Is anyone sitting here?", "did the parcel come?", "is there any milk left?": about what goes on around them.
        var around = w.contains(where: comeAndGo.contains)
        if ["did", "has", "have", "was", "were"].contains(w[0]), ["the", "my", "our", "everyone"].contains(w[1]) { around = true }
        if ["is", "are"].contains(w[0]), w[1] == "there", w.last == "left" { around = true }
        if w[0] == "who", ["is", "was"].contains(w[1]), at(w, 2).count > 4, at(w, 2).hasSuffix("ing") { around = true }
        if w.indices.dropFirst().contains(where: { w[$0 - 1] == "in" && w[$0] == "here" }) { around = true }
        if !pc, around { return .unsure }
        // "Should I bring the files?"
        if ["should", "shall", "can", "may"].contains(w[0]), w[1] == "i", ["bring", "take", "come", "wait", "leave", "sit", "eat", "carry", "hold", "pick", "drop", "go"].contains(at(w, 2)) { return .unsure }
        if any(w, M.life), !pc { return .unsure }
        if near.contains("i") { return pc || (["how", "where"].contains(w[0]) && ["do", "can", "should", "would"].contains(w[1])) ? .likely : .unsure }
        return M.cutOff.contains(w.last!) && w.count < 4 ? .unsure : .likely
    }

    /// Anything that isn't put as something to do or to answer.
    private static func statement(_ w: [String]) -> Meant {
        guard let first = w.first else { return .unsure }
        let things = w.filter { inSet(M.pc, $0) }.count, either: Meant = things > 0 ? .unsure : .people, isA = M.be.contains(at(w, 1))
        switch first {
        // "I can't see the button", "I don't get it".
        case "i":
            if at(w, 2) == "not", ["see", "find", "hear", "open", "read", "get", "access", "understand", "connect", "click", "type", "want"].contains(at(w, 3)) { return things > 0 ? .likely : .unsure }
            return ["have", "got", "see", "get", "forgot", "lost", "deleted", "closed"].contains(at(w, 1)) ? either : .people
        // "You opened the wrong one."
        case "you": return w.dropFirst().contains { ["wrong", "missed", "forgot"].contains($0) || isPC($0) } ? .unsure : either
        case "nobody", "everybody", "everyone", "somebody", "someone", "anybody", "anyone": return .people
        case _ where M.others.contains(first) || first == "your": return isA || w.count > 5 ? .people : either
        // "It's too loud", "that's not the one": about what is on screen, or anything else.
        case "it", "this", "that", "these", "those", "there":
            guard isA else { break }
            if any(w, M.others) || any(w, M.life) { return .people }
            return w.dropFirst(2).contains { ["wrong", "not", "too", "still", "stuck", "broken", "loud", "quiet", "slow", "small", "big", "dark", "bright", "missing", "frozen", "empty"].contains($0) } ? .unsure : either
        case _ where M.past.contains(first): return either
        // "Not that window": about what was done, or what somebody else does.
        case "not": return .unsure
        default: break
        }
        // A piece of a sentence, or words that make none: "kind of a in the".
        if M.cutOff.contains(w.last!) || w.contains(where: { M.others.contains($0) || ["i", "you", "your"].contains($0) }) { return either }
        // "On this page which button is the right one": a question that begins with something else.
        if things > 0, w.contains(where: { ["what", "which", "how", "where"].contains($0) }) { return .likely }
        // "My laptop died yesterday", "the parcel arrived".
        if w.dropFirst().contains(where: { M.be.contains($0) || (M.past.contains($0) && $0 != "left") || ($0.count > 3 && $0.hasSuffix("ed") && !$0.hasSuffix("eed")) }) { return either }
        // "Volume down", "the next tab", "in the browser", "music stop".
        if things > 0 || w.contains(where: isPC) {
            // "My boss reads every email", "the app keeps crashing": that somebody or something does it, not that it should be done.
            if let i = deed(w) { return any(Array(w[..<i]), M.kin) ? .people : .unsure }
            return w.count < 8 || things > 1 ? .likely : .unsure
        }
        // "The second one on the left" picks something, and "the same for the other two" goes on from what was done.
        let picks = w.contains { ["one", "ones", "first", "second", "third", "last", "other", "left", "right", "top", "bottom"].contains($0) } || w.prefix(2).contains { ["same", "another", "next", "previous", "more"].contains($0) }
        return any(w, M.life) || w.count > (picks ? 8 : 5) ? .people : .unsure
    }

    /// Where the word stands that tells what somebody does or did: "Dad wants the laptop back", "Rosa sent the file". Nil for a thing by its
    /// name, like "my recent downloads" and "the sent folder".
    private static func deed(_ w: [String]) -> Int? {
        let does = ["wants", "needs", "likes", "loves", "hates", "says", "thinks", "knows", "gets", "goes", "comes", "keeps", "uses", "seems", "lives", "works", "sends", "reads", "writes", "makes", "takes", "gives", "brings", "tells", "asks", "buys", "pays", "eats", "sleeps", "sits", "feels", "owns"]
        let did = ["sent", "made", "found", "wrote", "gave", "broke", "lost", "won", "left", "paid", "brought", "kept"]
        // What it is done to: "reads every email". Not "orders this month".
        let on = ["the", "a", "an", "my", "your", "his", "her", "their", "our", "this", "that", "these", "those", "every", "all", "some", "any", "more", "it", "him", "them", "me", "us", "too"]
        // "The likes on that post", "the one that says accept".
        let names = ["the", "a", "an", "my", "your", "our", "his", "her", "their", "this", "that", "these", "those", "which", "who", "on", "to", "all", "new", "last", "latest", "recent"]
        let when = ["day", "morning", "afternoon", "evening", "night", "week", "weekend", "month", "year", "time"]
        return w.indices.dropFirst().dropLast().prefix(6).first { i in
            !names.contains(w[i - 1]) && (does.contains(w[i]) || (on.contains(w[i + 1]) && !when.contains(at(w, i + 2)) && (did.contains(w[i]) || (w[i].hasSuffix("s") && verb(w[i])?.other == true))))
        }
    }
}
