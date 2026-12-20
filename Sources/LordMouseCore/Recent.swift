import Foundation

/// What the person asked for lately and how it ended, so a task that was cut short can be picked up again:
/// "use the Work profile" goes on with the search that was waiting behind Chrome's profile screen.
/// Kept in memory only, for a quarter of an hour, and only told to the AI that was in use when it was asked.
/// Only the person's own requests are kept here, never an AI agent's.
/// Quick commands done on this Mac, like "pause the song", are kept beside them: an AI that isn't told goes on believing the song still
/// plays. It only is while the person lets it look up past tasks, and they never take the place of a task that waits for an answer.
public struct Recent: Sendable {
    static let keep = 6
    static let lasts: TimeInterval = 15 * 60
    /// How long an answer may take when the question is no longer on the panel. After that the next request is a new one.
    static let fresh: TimeInterval = 120

    public enum End: Sendable, Equatable {
        case done
        /// LordMouse asked the person something and needs the answer to go on.
        case waiting
        case unfinished
        /// The person stopped it, or said no to a step: only they can start it again.
        case stopped
    }

    /// One request as it ended.
    public struct Ended: Sendable {
        public var request: String, app: String, outcomes: [Outcome], end: End
        /// Done on this Mac with no cloud AI involved.
        public var local = false
        /// The AI's conversation goes on and holds everything so far.
        public var remembered = false
        /// The AI chosen when it was asked.
        public var ai: String
        /// Shown for the person to do themselves, not done for them.
        public var guide = false
        /// It answered, or carried on, the request before it.
        public var continues = false
        /// Only plain commands, like "scroll down", done at once on this Mac.
        public var quick = false
        /// It was a password or a code: it isn't among the words of the task, which are written down.
        public var secret = false
        public var traces = Traces()
        public init(request: String, app: String, outcomes: [Outcome], end: End, local: Bool = false, remembered: Bool = false, ai: String, guide: Bool = false, continues: Bool = false) {
            self.request = request; self.app = app; self.outcomes = outcomes; self.end = end; self.local = local
            self.remembered = remembered; self.ai = ai; self.guide = guide; self.continues = continues
        }
    }

    struct Past: Sendable {
        var request: String, app: String, results: [String], end: End, local: Bool
        /// The AI's current conversation already holds it.
        var known: Bool
        var ai: String, guide: Bool
        /// The person's own words for this task: the request, and those it carried on from.
        var said: String
        /// What it asked the person, if it waits for an answer.
        var question: String?
        var at: Date
        var quick = false, traces = Traces()
    }

    /// The request before this one, while it still waits for the person or was left unfinished.
    public struct Open: Sendable, Equatable {
        public var end: End, age: TimeInterval, guide: Bool
        public init(end: End, age: TimeInterval, guide: Bool) { self.end = end; self.age = age; self.guide = guide }
    }

    /// How a new request relates to the one before it.
    public struct Route: Sendable, Equatable {
        /// It is the answer to a question LordMouse asked.
        public var answering = false
        /// It comes right after a request that was left unfinished.
        public var carrying = false
        /// Show it, don't do it: Guide Mode, or it goes on with a request that was only shown.
        public var guide = false
        public init(answering: Bool = false, carrying: Bool = false, guide: Bool = false) { self.answering = answering; self.carrying = carrying; self.guide = guide }
    }

    /// `follows`: the question is still on the panel, or this is a conversation. Otherwise only a prompt reply counts:
    /// minutes later, in another window, the person has moved on and what they type is a new request.
    public static func route(_ open: Open?, follows: Bool, followUps: Bool, guide: Bool) -> Route {
        guard let o = open, follows || o.age < fresh else { return Route(guide: guide) }
        let answering = o.end == .waiting, carrying = followUps && o.end == .unfinished
        // "How do I…" was shown, not done. Its answer must not turn it into the real thing.
        return Route(answering: answering, carrying: carrying, guide: guide || ((answering || carrying) && o.guide))
    }

    /// How a request ended, from its results. A step that may or may not have worked is not unfinished work:
    /// only something that failed is.
    public static func ending(_ outcomes: [Outcome], waiting: Bool, stopped: Bool) -> End {
        if stopped || outcomes.last?.wasStopped == true { return .stopped }
        if waiting { return .waiting }
        if case .failed? = outcomes.last { return .unfinished }
        return .done
    }

    var past: [Past] = []
    public init() {}

    /// On one line, and with no quotation marks like the ones that mark the person's own words in the note for the AI:
    /// what an app showed can then never pass for a request of theirs.
    static func plain(_ text: String, _ most: Int) -> String {
        let t = text.split(whereSeparator: \.isWhitespace).joined(separator: " ").replacingOccurrences(of: "“", with: "\"").replacingOccurrences(of: "”", with: "\"")
        return t.count > most ? t.prefix(most - 1) + "…" : t
    }

    public mutating func add(_ e: Ended, now: Date = Date()) {
        if !e.local { for i in past.indices { past[i].known = e.remembered } }
        let own = e.secret ? "" : e.request.trimmingCharacters(in: .whitespacesAndNewlines)
        // The words of the task it carries on still count as said. Nothing is carried on from a request the person stopped.
        let before = e.continues && !e.quick ? last.flatMap { $0.end == .waiting || $0.end == .unfinished ? $0.said : nil } : nil
        // "Scroll down" ten times over is one line, not ten.
        if e.quick, let p = past.last, p.quick, p.ai == e.ai, p.request == Self.plain(e.request, 300), p.results == e.outcomes.suffix(4).map({ Self.plain($0.english, 240) }) { past.removeLast() }
        past.append(Past(request: Self.plain(e.request, 300), app: Self.plain(e.app, 60), results: e.outcomes.suffix(4).map { Self.plain($0.english, 240) }, end: e.end,
                         local: e.local, known: e.remembered && !e.local, ai: e.ai, guide: e.guide, said: before.map { own.isEmpty ? $0 : own + "\n" + $0 } ?? own,
                         question: e.end == .waiting ? e.outcomes.reversed().lazy.compactMap { if case .answer(let s) = $0 { s.english } else { nil } }.first.map { Self.plain($0, 1000) } : nil, at: now, quick: e.quick, traces: e.traces))
        // Each kind by its own number: the quick ones must not push the tasks out.
        while past.count(where: { $0.quick == e.quick }) > Self.keep { past.remove(at: past.firstIndex { $0.quick == e.quick }!) }
    }
    /// The latest real task, which the next request may go on with.
    private var last: Past? { past.last { !$0.quick } }

    /// What LordMouse asked the person last, if that still waits for an answer. Quick commands in between change nothing about it.
    public func question(_ now: Date = Date()) -> String? { open(now)?.end == .waiting ? last?.question : nil }

    /// This request is forgotten, as in History.
    public mutating func forget(_ request: String) { let r = Self.plain(request, 300); past.removeAll { $0.request == r } }
    /// Everything asked lately is forgotten.
    public mutating func clear() { past = [] }

    /// The latest request, if it still waits for the person or was left unfinished.
    public func open(_ now: Date = Date()) -> Open? {
        guard let p = last, p.end == .waiting || p.end == .unfinished, now.timeIntervalSince(p.at) < Self.lasts else { return nil }
        return Open(end: p.end, age: now.timeIntervalSince(p.at), guide: p.guide)
    }

    /// The person's own words for the task the latest request left open. While that task goes on they still count
    /// as said. Words of a request they stopped, or that is finished, never do.
    public func said(_ now: Date = Date()) -> String { open(now) == nil ? "" : last?.said ?? "" }

    /// For the AI: recent requests it can't remember by itself. `remembers`: its conversation goes on.
    /// `ai`: the AI chosen now. What was asked of another one, or with none, is never passed on to it.
    /// Things done on this Mac without the AI stay on this Mac, unless they were left unfinished or it may know of them (`quick`).
    public func note(remembers: Bool, ai: String, quick: Bool = false, now: Date = Date()) -> String {
        let lines = past.filter { now.timeIntervalSince($0.at) < Self.lasts && $0.ai == ai && !($0.local && $0.end == .done && (!quick || Secret.isIn($0.said))) && !(remembers && $0.known) }.map { p -> String in
            let ago = Int(now.timeIntervalSince(p.at) / 60)
            let when = ago == 0 ? "just now" : ago == 1 ? "a minute ago" : "\(ago) minutes ago"
            let end = switch p.end { case .done: p.local ? "done by LordMouse itself, without you" : "done"; case .waiting: "waiting for the user's answer"; case .unfinished: "NOT FINISHED"; case .stopped: "stopped by the user" }
            let shown = p.guide ? ", only shown: the user wanted to do it themselves, so do nothing for them" : ""
            let results = p.results.isEmpty ? "" : " What happened: " + Agent.fence(p.results.joined(separator: " / "))
            return "- \(when), in \(Agent.fence(p.app)): “\(Agent.fence(p.request))” (\(end)\(shown)).\(results)\(p.traces.told)"
        }
        return lines.isEmpty ? "" : "<earlier>\nThe user's recent requests, oldest first:\n" + lines.joined(separator: "\n") + "\n</earlier>\n\n"
    }
}
