import Foundation

/// Live voice: one AI hears the person, sees the window they are in and talks back in real time, while LordMouse does the
/// steps. A preview, and off until the person turns it on.
///
/// `Session` holds the rules, `OpenAIVoice` the company's messages, `LiveSocket` the connection and `LiveSound` the
/// microphone and the speakers. `LiveTalk` joins them. The steps are done by `Agent`, under stricter rules: see `LiveSteps`.
public enum Live {
    /// Tokens and what they cost.
    public struct Spent: Equatable, Sendable {
        public var tokens: Int, dollars: Double
        public init(tokens: Int = 0, dollars: Double = 0) { self.tokens = tokens; self.dollars = dollars }
        static func + (a: Spent, b: Spent) -> Spent { .init(tokens: a.tokens + b.tokens, dollars: a.dollars + b.dollars) }
    }

    /// Why a conversation ended.
    public enum Why: Error, CaseIterable {
        /// The person ended it: a button, a key or a word.
        case asked
        case quiet, long, locked, cap, lost, key, credit, busy, model, offline, company, country, microphone, speaker
        /// The account or the key has used up what it may spend this month, by a limit set at the company.
        case limit
        /// Turned away before it began: too much at once, no credit or a limit. Which one isn't known.
        case turnedAway
        /// Turned away before it began, though the key is a real one: it may not use live voice, or not from this country. Which one isn't known.
        case barred
    }

    /// How an answer ended: whole, cut short by the person, or not finished.
    enum How: Equatable, Sendable { case whole, cut, failed(Why?) }

    /// What the company's server says, in LordMouse's own terms.
    enum Event: Sendable {
        /// It knows the rules and the tools, and may be given sound.
        case ready
        case began(String)
        case sound(reply: String, item: String, pcm: [Int16])
        /// The AI's own words, as they are said.
        case words(String)
        case personStarts(String)
        case personStops
        /// What the person said, written down.
        case heard(item: String, text: String)
        case ended(reply: String, calls: [Cloud.Call], how: How, spent: Spent)
        case spent(Spent)
        /// There was already an answer on its way.
        case alreadyAnswering
        case over(Why)
        case nothing
    }

    /// What to tell the server.
    enum Ask: Equatable, Sendable {
        case setup
        case sound([Int16])
        /// Answer now. `talk`: with words only, and no tool.
        case reply(talk: Bool)
        case result(call: String, text: String)
        /// What is in the window, as an item that can be taken out again.
        case screen(item: String, text: String, pictures: [Data])
        /// Something LordMouse tells the AI.
        case tell(String)
        case forget(String)
        case cancel
        /// The answer was cut short: only this much of it was heard.
        case heard(item: String, ms: Int)
    }

    /// What came of a step.
    public struct Stepped: Sendable {
        /// For the AI, in English.
        var text: String
        var screen: String?
        var pictures: [Data] = []
        /// The person said no, stopped it, or it was something LordMouse never does.
        var halted = false
        /// It didn't work, or nothing changed.
        var missed = false
        /// For history and for the person: what was done, if anything was.
        public var outcome: Outcome?
        /// The app it goes on in, when the step opened another.
        public var pid: pid_t?
        /// One step at a time, also while the last one is still being stopped.
        public static let busy = Stepped(text: "Not done: the step before is still stopping. Try again.")
    }

    /// What the rules decide.
    enum Do: Sendable {
        case send(Ask)
        case play(item: String, pcm: [Int16])
        /// Stop talking, at once.
        case quiet
        /// Do this step. `words`: what the person said, to find what they mean on a full screen. They approve nothing.
        case step(Cloud.Call, words: String)
        /// The person said stop: whatever is being done stops.
        case holdBack
        /// What seemed to be the person was LordMouse's own voice.
        case echo
        case spent(Spent)
        case end(Why)
    }

    /// How long it may go on, and what it costs while it isn't counted yet. In seconds and dollars.
    public struct Limits: Sendable {
        public var quiet = 60.0, total = 1800.0
        /// Steps for one thing the person says.
        public var steps = 25
        /// For a minute of the person's voice, and of the AI's.
        public var minute = (person: 0.0, ai: 0.0)
        /// For having an answer begun at all: the rules and the tools it reads first.
        public var answer = 0.0
    }

    /// Samples a second, both ways.
    static let rate = 24_000

    /// A live conversation as plain rules: what comes in, and what to do about it. It has no microphone, no speaker, no
    /// network and no window, so every rule can be tested. Its clock is handed in, in seconds. The words in here are for
    /// the AI, so they are in English.
    struct Session {
        /// A piece of the person speaking: its name, when it began, and whether it began over the AI's voice.
        private struct Piece { var item: String, at: Int, over: Bool }

        let limits: Limits
        private let started: Double
        private var ready = false
        /// When somebody last spoke or something was last done.
        private var last: Double
        /// Counts everything that happens, to tell what came before what.
        private var seq = 1
        /// The answer on its way: its name, and since when. No name yet: it was only asked for.
        private var active: (id: String, since: Double)?
        /// When each answer began.
        private var began: [(id: String, at: Int)] = []
        /// The answer nobody is to hear the rest of.
        private var muted = ""
        /// The person is speaking, and what they said that isn't written down yet.
        private var speaking = false
        private var said: [Piece] = []
        /// The server starts an answer by itself once the person pauses. Since when that is expected.
        private var expected: Double?
        /// Nothing is done from here until the person says something new.
        private var held: Int?
        /// Answers from before this can't do anything any more.
        private var stale = 0
        /// Steps that came after a stop, while what the person said since is still being written down.
        private var parked: (calls: [Cloud.Call], at: Int, since: Double)?
        /// The step being done, and the others of the same answer.
        private var running: Cloud.Call?
        private var queue: [Cloud.Call] = []
        /// The question on the screen waits for the person.
        private var asking = false
        /// Since when a step is being done without a question.
        private var stepping: Double?
        /// An answer is wanted as soon as there is room for one. True: with words only.
        private var want: Bool?
        private var steps = 0
        /// Steps in a row that didn't work.
        private var misses = 0
        private var looks: [String] = [], made = 0
        private var words = ""
        /// What the AI says in this answer, and said in the one before.
        private var aloud = "", before = ""
        /// The answer the server is about to start isn't wanted.
        private var unwanted = false
        /// They began to talk over it, and the server hasn't noticed yet.
        private var over = false
        /// Sound that no bill has come for yet, in samples.
        private var unbilled = (person: 0, ai: 0)
        /// What the answer before this one cost.
        private var bill = 0.0
        private(set) var total = Spent()
        /// Dollars left this month, if there is a limit.
        var left: Double?
        private var failures = 0
        private var ending: (why: Why, since: Double)?
        private(set) var isOver = false
        private var out: [Do] = []

        static let heldBack = "Not done: the user stopped this. Do nothing more until they ask for something new."
        /// The longest one step keeps the microphone on with nobody speaking.
        static let step = 180.0
        /// Steps in a row that may come to nothing before the person is asked what to do.
        static let misses = 5
        private static let minute = Double(rate * 60)

        init(_ limits: Limits, now: Double) { self.limits = limits; started = now; last = now }

        /// Whether the microphone's sound may go out now.
        var listens: Bool { ready && ending == nil && !isOver }
        var hearing: Bool { speaking }
        var thinking: Bool { active != nil || expected != nil }

        private mutating func decided() -> [Do] { defer { out = [] }; return out }

        /// Held, with nothing new from the person since.
        private var heldStill: Bool { held.map { h in said.last.map { $0.at < h } ?? true } ?? false }

        private mutating func count(_ s: Spent) {
            if s == Spent() { return }
            total = total + s
            // Told again by whoever keeps the books, but the next request may come before that.
            left = left.map { $0 - s.dollars }
            out.append(.spent(s))
        }
        /// What the sound that isn't billed yet will cost.
        private var owed: Double { Double(unbilled.person) / Self.minute * limits.minute.person + Double(unbilled.ai) / Self.minute * limits.minute.ai }
        private var broke: Bool { left.map { $0 <= owed } ?? false }

        private mutating func end(_ why: Why) {
            if isOver { return }
            isOver = true
            // No bill will come for the last bit. An answer still on its way reads about as much as the one before it did.
            let begun = ready && (active != nil || expected != nil) ? max(bill, limits.answer) : 0
            let owes = owed + begun
            if owes > 0 { count(Spent(tokens: max(1, unbilled.person / 2400 + unbilled.ai / 1200), dollars: owes)) }
            out.append(.end(why))
        }
        /// Ends once the AI has finished what it is saying.
        private mutating func windDown(_ why: Why, _ now: Double) { if ending == nil { ending = (why, now); want = nil } }

        private mutating func silence() { out.append(.quiet); if let active { muted = active.id } }
        private mutating func cancel() { if active != nil { out.append(.send(.cancel)) } }
        private mutating func refuse(_ calls: [Cloud.Call], _ why: String) { for c in calls { out.append(.send(.result(call: c.id, text: why))) } }

        /// Stop: nothing more is done or said until the person says something new.
        mutating func hold() -> [Do] { holdBack(); return decided() }
        private mutating func holdBack() {
            seq += 1
            held = seq
            want = nil
            expected = nil
            silence()
            cancel()
            refuse(queue + (parked?.calls ?? []), Self.heldBack)
            queue = []; parked = nil
        }

        /// The person talks over the AI, by the sound of the microphone. The server hears it a moment later.
        mutating func interrupted() -> [Do] {
            over = true
            silence()
            cancel()
            return decided()
        }

        /// Sound from the microphone that goes to the server.
        mutating func sound(_ pcm: [Int16]) -> [Do] {
            guard listens, !pcm.isEmpty else { return [] }
            if speaking { unbilled.person += pcm.count }
            return [.send(.sound(pcm))]
        }

        mutating func event(_ e: Event, now: Double) -> [Do] {
            seq += 1
            switch e {
            case .nothing: break
            case .ready: ready = true; last = now
            case .over(let why): end(why)
            case .spent(let s): count(s)
            case .alreadyAnswering:
                if want == nil { want = false }
                if active == nil { active = ("", now) }
            case .began(let id):
                expected = nil
                began.append((id, seq))
                if began.count > 30 { began.removeFirst() }
                active = (id, now)
                before = aloud; aloud = ""
                over = false
                // Nobody wants this one: it was stopped, it answers LordMouse's own echo, or the person is speaking again already.
                let no = unwanted || heldStill || ending != nil || speaking
                unwanted = false
                if no { silence(); cancel() }
            case .words(let w): aloud += w
            case .sound(let reply, let item, let pcm):
                unbilled.ai += pcm.count
                if (!muted.isEmpty && reply == muted) || heldStill || isOver { break }
                last = now
                out.append(.play(item: item, pcm: pcm))
            case .personStarts(let item):
                speaking = true
                last = now
                expected = nil
                // An answer that begins from here on is called off anyway, as long as they speak.
                unwanted = false
                said.append(Piece(item: item, at: seq, over: over))
                over = false
                if said.count > 20 { said.removeFirst() }
                silence()
            case .personStops: speaking = false; last = now; expected = now
            case .heard(let item, let text): heard(item, text.trimmingCharacters(in: .whitespacesAndNewlines), now)
            case .ended(let reply, let calls, let how, let spent): ended(reply, calls, how, spent, now)
            }
            flush(now)
            return decided()
        }

        private mutating func heard(_ item: String, _ text: String, _ now: Double) {
            let piece = said.first { $0.item == item }, at = piece?.at ?? seq
            last = now
            // A cough, or a door. It isn't something new to do, so a stop before it still holds.
            if text.isEmpty { said.removeAll { $0.item == item }; unpark(false, now); return }
            let stops = Talk.interrupts(text)
            if !stops, piece?.over == true, Talk.isEcho(text, of: before + " " + aloud) {
                // Its own voice, let through because it was louder than expected. It asks for nothing.
                out.append(.echo)
                said.removeAll { $0.item == item }
                unpark(false, now)
                silence()
                cancel()
                // Its answer may not have begun yet, whether or not the one before is over.
                unwanted = expected != nil
                expected = nil
                return
            }
            if Talk.route(.idle, text, speaking: "", own: false, sure: 1) == .end { silence(); cancel(); end(.asked); return }
            // "No" answers what LordMouse is doing or asking. With neither, it answers the AI, and the talk goes on.
            if stops || (Talk.holdsBack(text) && (running != nil || !queue.isEmpty || parked != nil)) {
                out.append(.holdBack)
                holdBack()
                return
            }
            words = text
            steps = 0
            misses = 0
            if let h = held, at > h { held = nil; stale = at }
            unpark(true, now)
        }

        /// What was said since the stop is known now: the steps that came for it may go ahead, or not.
        private mutating func unpark(_ go: Bool, _ now: Double) {
            guard let p = parked else { return }
            parked = nil
            if go { take(p.calls, p.at, now) } else { refuse(p.calls, Self.heldBack) }
        }

        private mutating func ended(_ reply: String, _ calls: [Cloud.Call], _ how: How, _ spent: Spent, _ now: Double) {
            if active == nil || active!.id == reply || active!.id.isEmpty { active = nil; unbilled = (0, 0) }
            if spent.dollars > 0 { bill = spent.dollars }
            count(spent)
            let at = began.first { $0.id == reply }?.at ?? 0
            switch how {
            case .whole:
                failures = 0
                if (reply == muted && !reply.isEmpty) || ending != nil { refuse(calls, Self.heldBack) } else { take(calls, at, now) }
            case .cut: refuse(calls, "Not done: the user spoke before this was decided.")
            case .failed(let why):
                refuse(calls, "Not done: the answer broke off.")
                failures += 1
                if let why { end(why) } else if failures >= 3 { end(.company) }
            }
            if broke, !isOver { windDown(.cap, now) }
        }

        /// The steps of one answer that began at `at`.
        private mutating func take(_ calls: [Cloud.Call], _ at: Int, _ now: Double) {
            if calls.isEmpty { return }
            if let held {
                // An answer to something the person said since the stop waits until that is written down: it may be "stop" again.
                if let s = said.last, s.at > held, at > s.at, parked == nil { parked = (calls, at, now) } else { refuse(calls, Self.heldBack) }
                return
            }
            if at < stale { refuse(calls, Self.heldBack); return }
            var acts: [Cloud.Call] = []
            for c in calls {
                switch c.name {
                case "stop":
                    out.append(.send(.result(call: c.id, text: "Stopped. Do nothing more until the user asks for something new.")))
                    refuse(acts, Self.heldBack)
                    out.append(.holdBack)
                    holdBack()
                    return
                case "end_conversation":
                    refuse(acts, Self.heldBack)
                    if running != nil { out.append(.holdBack) }
                    windDown(.asked, now)
                    return
                default: acts.append(c)
                }
            }
            if running != nil {
                refuse(acts, asking ? "Not done: LordMouse is asking the user something on the screen. Only their press on \(Live.buttons) answers it. Wait for the result."
                                    : "Not done: the step before is still going on. Wait for its result.")
                return
            }
            if steps >= limits.steps {
                refuse(acts, "Not done: that is all the steps allowed for one request. Tell the user what is done and what is left, and ask whether to go on.")
                // Once. After that only the person can start it again.
                if steps == limits.steps { steps += 1; want = true }
                return
            }
            if misses >= Self.misses {
                refuse(acts, "Not done: the last steps all came to nothing. Tell the user what is in the way, and ask what they want to do.")
                if misses == Self.misses { misses += 1; want = true }
                return
            }
            queue += acts
            next()
        }

        private mutating func next() {
            guard running == nil, !queue.isEmpty else { return }
            let call = queue.removeFirst()
            steps += 1
            running = call
            out.append(.step(call, words: words))
        }

        /// LordMouse asks the person something on the screen.
        mutating func asks(now: Double) -> [Do] {
            if running == nil || heldStill || ending != nil { return [] }
            asking = true
            last = now
            // Without its words: they can come from a page, and this is the one place where LordMouse itself speaks to the AI.
            out.append(.send(.tell("LordMouse is asking the user on the screen whether the step you called for may go ahead. Tell them in one short sentence what that step is, and to press \(Live.buttons) on the screen. A spoken yes doesn't count.")))
            want = true
            flush(now)
            return decided()
        }

        /// The person went to another window to talk about.
        mutating func moved() -> [Do] {
            for old in looks { out.append(.send(.forget(old))) }
            looks = []
            out.append(.send(.tell("The user picked another window. Numbers from before are no good any more: call look before the next step there.")))
            return decided()
        }

        /// A step is over.
        mutating func stepped(_ s: Stepped, now: Double) -> [Do] {
            guard let call = running else { return [] }
            running = nil
            asking = false
            last = now
            if s.missed { misses += 1 } else if s.outcome != nil { misses = 0 }
            out.append(.send(.result(call: call.id, text: s.text)))
            if let text = s.screen {
                for old in looks { out.append(.send(.forget(old))) }
                made += 1
                looks = ["look_\(made)"]
                out.append(.send(.screen(item: looks[0], text: text, pictures: s.pictures)))
            }
            // The rest was decided from a look that is old now.
            refuse(queue, "Not done: decide again from the new look.")
            queue = []
            if s.halted { holdBack() } else if !heldStill, ending == nil { want = false }
            flush(now)
            return decided()
        }

        /// Asks for an answer when one is wanted and nothing else is going on.
        private mutating func flush(_ now: Double) {
            guard let talk = want, active == nil, !speaking, expected == nil, !heldStill, ending == nil, !isOver else { return }
            if broke { windDown(.cap, now); return }
            want = nil
            active = ("", now)
            out.append(.send(.reply(talk: talk)))
        }

        /// Many times a second. `sounding`: the AI's voice is still being heard.
        mutating func tick(sounding: Bool, now: Double) -> [Do] {
            if isOver { return [] }
            // A step counts as somebody being there, but not for ever, and a question nobody answers doesn't: the microphone is on.
            stepping = running != nil && !asking ? stepping ?? now : nil
            if sounding || active != nil || stepping.map({ now - $0 < Self.step }) == true { last = now }
            if let e = ending {
                if (!sounding && active == nil) || now - e.since > 10 { end(e.why) }
                return decided()
            }
            // Things that were waited for and never came.
            if let e = expected, now - e > 4 { expected = nil }
            if let a = active, now - a.since > (a.id.isEmpty ? 15 : 120) { active = nil }
            if let p = parked, now - p.since > 5 { unpark(false, now) }
            if now - started > limits.total { windDown(.long, now); return decided() }
            if now - last > limits.quiet, !speaking { end(.quiet); return decided() }
            if broke { windDown(.cap, now); return decided() }
            flush(now)
            return decided()
        }

        /// Something from outside ends it: the button, the lock screen, a lost connection.
        mutating func over(_ why: Why) -> [Do] { end(why); return decided() }
    }
}
