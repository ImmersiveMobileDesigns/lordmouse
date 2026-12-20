import CoreGraphics
import Foundation

extension Live {
    /// Who hears the person. Another company is another file like `OpenAIVoice`, and another line here.
    public static let provider = Cloud.Provider.openAI
    static let company: any Company = OpenAIVoice()

    /// The AIs to choose from, and the voices, by their ids. The first of each is the one it starts with.
    public static let models = [(id: "gpt-realtime-2.1-mini", name: "GPT Realtime 2.1 mini"), (id: "gpt-realtime-2.1", name: "GPT Realtime 2.1")]
    public static let voices = ["marin", "cedar", "coral", "sage", "ash", "verse"].map { (id: $0, name: $0.capitalized) }

    /// What it is doing now, for the sign on the screen.
    public enum Mood: Sendable { case connecting, listening, hearing, thinking, talking }

    /// From the conversation to the app.
    public enum News: Sendable {
        case mood(Mood)
        /// A step to do. It is answered with `Conversation.stepped`.
        case step(Cloud.Call, words: String)
        /// The person said stop.
        case holdBack
        /// What the conversation has cost so far.
        case cost(Spent)
        /// It is over: the microphone is off and the line is closed.
        case ended(Why)
    }

    /// Everything a conversation needs. The parts that reach outside are handed in, so a test can put its own there.
    public struct Plan {
        var setup: Setup, key: String
        public var limits = Limits()
        /// A test's own server, and its pretend microphone and speakers. Only `pretend` sets them, and release builds have none.
        fileprivate var to: URL?, room: (() -> any Room)?
        /// Writes down what was spent, and says how many dollars are left this month, if there is a limit.
        var book: @Sendable (Spent) -> Void = { Spend.record($0) }, left: @Sendable () -> Double? = { Spend.left }
        var locked: @Sendable () -> Bool = { Live.locked }

        init(setup: Setup, key: String) {
            self.setup = setup; self.key = key
            limits.minute = Live.company.minute(setup.model); limits.answer = Live.company.answer(setup.model)
        }
        #if DEBUG
        mutating func pretend(_ port: UInt16, _ room: @escaping () -> any Room) { to = URL(string: "ws://127.0.0.1:\(port)/v1/realtime?model=\(setup.model)")!; self.room = room }
        public mutating func pretend(on port: UInt16, in room: PretendRoom) { pretend(port) { room }; locked = { false } }
        #endif
    }

    static var locked: Bool { Power.screenLocked }

    /// A conversation under way: the connection, the microphone, the speakers and the rules, on a queue of their own.
    public final class Conversation: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.lordmouse.live", qos: .userInitiated)
        private let plan: Plan, say: @Sendable (News) -> Void
        private var session: Session, room: any Room, mouth: Mouth, gate = Gate()
        private var socket: Socket!, timer: DispatchSourceTimer?
        private let began = Live.clock()
        private var connected = false, listening = false, closed = false, over = false
        private var mood = Mood.connecting, checked = 0.0, spent = Spent()
        private var raw: [Int16] = []
        /// The microphone's sound of the last moment, kept while LordMouse talks: the person's first word is in it when they talk over it.
        private var before: [Int16] = []
        /// The person is talking over it: their sound goes out until this moment at least.
        private var through: Double?

        private static let keeps = rate * 32 / 100
        /// How long after LordMouse stops talking the room may still echo.
        private static let tail = 0.25
        /// How long it tries to get through.
        private static let patience = 20.0
        /// Pieces of sound that may wait for a slow line: about ten seconds of them.
        private static let backlog = 500

        /// Starts it. `news` comes from another thread, in order, and `ended` is the last of it.
        public init(_ plan: Plan, news: @escaping @Sendable (News) -> Void) {
            self.plan = plan; say = news
            room = plan.room?() ?? ThisMac()
            session = Session(plan.limits, now: began); session.left = plan.left()
            mouth = Mouth(room, now: began)
            socket = Socket(plan.to ?? Live.company.address(plan.setup.model), header: Live.company.header(plan.key)) { [weak self] w in self?.queue.async { self?.heard(w) } }
            queue.async { [self] in
                socket.open()
                let t = DispatchSource.makeTimerSource(queue: queue)
                t.schedule(deadline: .now(), repeating: .milliseconds(10), leeway: .milliseconds(2))
                // It keeps the conversation alive until it is over, whoever has forgotten it.
                t.setEventHandler { self.turn() }
                timer = t
                t.resume()
            }
        }

        // From the app.
        public func stepped(_ s: Stepped) { queue.async { [self] in go(session.stepped(s, now: Live.clock())) } }
        /// LordMouse asks the person something on the screen.
        public func asks() { queue.async { [self] in go(session.asks(now: Live.clock())) } }
        /// The person pressed Stop.
        public func hold() { queue.async { [self] in go(session.hold()) } }
        /// They picked another window.
        public func moved() { queue.async { [self] in go(session.moved()) } }
        public func end(_ why: Why) { queue.async { [self] in go(session.over(why)) } }
        /// Ends it before the app closes: the microphone is off and the cost is written down once this is back.
        public func endNow(_ why: Why) { queue.sync { go(session.over(why)) } }

        private func send(_ a: Ask) { socket.send(Live.company.write(a, plan.setup)) }

        /// Does what the rules decided.
        private func go(_ todo: [Do]) {
            var end: Why?
            for d in todo where !over {
                switch d {
                case .send(let a): send(a)
                case .play(let item, let pcm): mouth.say(item, pcm)
                case .quiet: if let cut = mouth.quiet() { send(.heard(item: cut.item, ms: cut.ms)) }
                case .step(let call, let words): say(.step(call, words: words))
                case .holdBack: say(.holdBack)
                case .echo: gate.wasEcho()
                case .spent(let s): plan.book(s); spent = spent + s; say(.cost(spent))
                case .end(let why): end = why
                }
            }
            guard let end, !over else { return }
            over = true
            timer?.cancel(); timer = nil
            room.close()
            socket.close()
            say(.ended(end))
        }

        private func heard(_ w: Socket.Word) {
            if over { return }
            switch w {
            case .open: connected = true; send(.setup)
            case .text(let t): for e in Live.company.read(t, plan.setup) { go(session.event(e, now: Live.clock())) }
            case .closed(let t): go(session.over(connected ? .lost : t.map(Live.company.refused) ?? .offline))
            }
        }

        /// A hundred times a second.
        private func turn() {
            if over { return }
            let now = Live.clock()
            do {
                // The microphone opens only once the other side is ready, and is closed for good before the goodbye.
                if session.listens, !listening, !closed { listening = true; try room.open() }
                else if !session.listens, listening, !closed { closed = true; room.deaf() }
                if !listening, now - began > Self.patience { go(session.over(connected ? .company : .offline)); return }
                if socket.behind > Self.backlog { go(session.over(.lost)); return }
                if listening, !closed { hear(try room.take(), now) }
                if over { return }
                try mouth.goOn(now)
            } catch { go(session.over(error)); return }
            if now - checked > 1 {
                checked = now
                session.left = plan.left()
                if plan.locked() { go(session.over(.locked)); return }
            }
            let sounding = mouth.busy
            go(session.tick(sounding: sounding, now: now))
            if over { return }
            let is_: Mood = !listening ? .connecting : sounding ? .talking : session.hearing ? .hearing : session.thinking ? .thinking : .listening
            if is_ != mood { mood = is_; say(.mood(is_)) }
        }

        /// What the microphone heard goes to the company, except LordMouse's own voice.
        private func hear(_ pcm: [Int16], _ now: Double) {
            raw += pcm
            let whole = raw.count / Gate.frame * Gate.frame
            if whole == 0 { return }
            var out: [Int16] = []
            for at in stride(from: 0, to: whole, by: Gate.frame) {
                let f = raw[at..<at + Gate.frame]
                let sounding = mouth.busy || mouth.since(now).map { $0 < Self.tail } == true
                if sounding, through.map({ now > $0 }) ?? true {
                    // LordMouse is talking: this stays on the Mac unless it is the person, talking over it.
                    before += f
                    if before.count > Self.keeps { before.removeFirst(before.count - Self.keeps) }
                    guard gate.person(Live.loud(f), over: mouth.level) else { continue }
                    go(session.interrupted())
                    if over { return }
                    through = now + Self.tail + 0.15
                    out += before; before = []
                } else {
                    if !sounding { gate.rest(); through = nil }
                    before = []
                    out += f
                }
            }
            raw.removeFirst(whole)
            if !out.isEmpty { go(session.sound(out)) }
        }
    }
}
