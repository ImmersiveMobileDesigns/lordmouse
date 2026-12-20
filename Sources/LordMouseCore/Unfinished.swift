import Foundation

/// The task that is running, kept beside History so it can be gone on with when LordMouse closed or the Mac went off in the middle of it,
/// or when it failed, waits for an answer or was stopped. Nothing goes on by itself: only when the person asks for it, for a week.
/// Nothing is kept of a task in a private window, of one with a password in it, or when History is off.
public struct Unfinished: Codable, Equatable, Sendable {
    /// `cut`: LordMouse closed in the middle of it.
    public enum End: String, Codable, Sendable { case cut, failed, waiting, stopped }
    public var request: String, app: String, steps: [String], at = Date(), end = End.cut
    /// Who it was told to, see `Preferences.toldTo`. Empty: no AI, or it isn't known.
    public var ai = ""
    /// Plain steps that weren't done yet, which need no AI.
    public var rest: [String] = []
    /// What the person said since they asked for it, and what came of it last.
    public var since: [String] = [], last = ""
    /// The person said no to its last step.
    public var refused = false
    /// Their earlier words that this goes on from, and whether it was only being shown.
    public var said = "", guide = false
    /// The AI's plan with what is still open, the files it made, and the page it was at.
    var plan: [Agent.Part] = [], files: [String] = [], page: String?
    /// The step that was begun and not yet done, and those from an earlier time of which nobody knows. None of them is done again without asking.
    var doing: Once?, unsure: [Once] = []

    public init(request: String, app: String, steps: [String] = [], ai: String = "", end: End = .cut, at: Date = Date()) { self.request = request; self.app = app; self.steps = steps; self.ai = ai; self.end = end; self.at = at }
    /// One of a version that knew less, or more: what is there counts.
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ none: T) -> T { (try? c.decode(T.self, forKey: k)) ?? none }
        request = try c.decode(String.self, forKey: .request); app = try c.decode(String.self, forKey: .app)
        steps = try c.decode([String].self, forKey: .steps); at = try c.decode(Date.self, forKey: .at)
        end = get(.end, .cut); ai = get(.ai, ""); rest = get(.rest, []); since = get(.since, []); last = get(.last, ""); refused = get(.refused, false)
        said = get(.said, ""); guide = get(.guide, false); plan = get(.plan, []); files = get(.files, []); page = try? c.decode(String.self, forKey: .page)
        doing = try? c.decode(Once.self, forKey: .doing); unsure = get(.unsure, [])
    }
    /// The same task when it is gone on with: a step that was only begun is one of which nobody knows.
    public var cutAgain: Unfinished { var u = self; u.unsure = mayHaveHappened; u.doing = nil; return u }
    var mayHaveHappened: [Once] { Array((unsure.filter { $0 != doing } + [doing].compactMap { $0 }).suffix(5)) }
    public mutating func now(_ p: Agent.Progress) { plan = p.plan; files = p.files; page = p.page ?? page; doing = p.doing; unsure = p.unsure }

    /// A week, or less when History is kept for less.
    static var lasts: TimeInterval { TimeInterval(min(7, max(1, History.keepDays))) * 24 * 3600 }
    func isFresh(_ now: Date = Date()) -> Bool { !request.isEmpty && now.timeIntervalSince(at) < Self.lasts }
    /// Without what must not be on a disk. Nil when what was asked has it: that is no reason to forget the task, but it isn't written down.
    var sifted: Unfinished? {
        // A plain step is done just as it stands, so one that would have to be shortened can't be kept either.
        if ([request, said] + since + rest).contains(where: Secret.isIn) || rest.contains(where: { Secret.bare($0) != $0 }) { return nil }
        var u = self
        u.request = Secret.bare(request); u.said = Secret.bare(said); u.since = since.map(Secret.bare); u.last = Secret.sifted(last)
        u.steps = steps.suffix(200).map(Secret.sifted); u.page = page.map(Secret.sifted)
        u.plan = plan.map { .init(text: Secret.sifted($0.text), done: $0.done) }; u.files = files.suffix(10).filter { !Secret.isIn($0) }
        return u
    }
    /// Short enough for a menu.
    public var title: String { let t = request.split(whereSeparator: \.isWhitespace).joined(separator: " "); return t.count > 60 ? t.prefix(59) + "…" : t }

    /// The one that runs now is written with each step, so it is there whatever ends LordMouse.
    public func keep() { if History.keepDays > 0 { keep(in: .real) } }
    func keep(in place: Kept) { if let u = sifted { place.write(u) } else { place.forget() } }
    public static func forget() { Kept.real.forget() }

    /// Why the AI chosen now can't be given this. What was asked of one AI is never passed on to another. Plain steps are told to none.
    public func refusal(now ai: String) -> Said? {
        if !rest.isEmpty || self.ai.isEmpty || self.ai == ai { return nil }
        return Said("“\(self.title)” was begun with another AI, and I don’t pass on to this one what you asked of that one. Choose that AI in Settings again, or ask for it anew.")
    }
    /// The plain steps that weren't done, from the first that didn't work.
    public static func left(of steps: [String], after done: [Outcome]) -> [String] {
        let ok = done.prefix { if case .failed = $0 { false } else { true } }.count
        return Array(steps.dropFirst(ok))
    }
    /// Whether the plain steps that are left go on in a window that was open already.
    public var needsItsWindow: Bool { rest.first.map { if case .open? = Language.instant($0) { false } else { true } } ?? false }

    /// For the AI that goes on with it. The last step may have been done or not, so what can't be done twice is asked about.
    public var note: String {
        func list(_ all: [String]) -> String { all.suffix(40).map { "- " + Agent.fence(String($0.prefix(200))) }.joined(separator: "\n") }
        let when = at.formatted(date: .abbreviated, time: .shortened), place = Agent.fence(app)
        var s = switch end {
        case .cut: "LordMouse closed in the middle of this task, \(when), in \(place). These steps were begun, and the last one may not have happened:"
        case .failed: "This task wasn't finished, \(when), in \(place). These steps were done or tried:"
        case .waiting: "This task waited for an answer, \(when), in \(place). These steps were done:"
        case .stopped: "The user stopped this task, \(when), in \(place), and now wants it done after all. These steps were begun, and the last one may not have happened:"
        }
        s += "\n" + (steps.isEmpty ? "- none" : list(steps))
        // The plan is told by the agent, which goes on with it.
        if !mayHaveHappened.isEmpty { s += "\nNobody knows whether this happened: \(Agent.fence(mayHaveHappened.map(\.step.english).joined(separator: "; "))). Look for signs of it first. LordMouse asks the user before anything like it is done again." }
        if let page { s += "\nThe page it was at: \(Agent.fence(page))" }
        if !files.isEmpty { s += "\nFiles it made or saved: \(Agent.fence(files.joined(separator: ", ")))" }
        if !since.isEmpty { s += "\nWhat the user said about it since:\n" + list(since) }
        if !last.isEmpty { s += "\nHow it ended: " + Agent.fence(String(last.prefix(400))) }
        if refused { s += "\nThe user said no to its last step. Don't take that step again as it was: ask them what they want instead." }
        return "<earlier>\n\(s)\nAn address that ends in “…” was shortened. Things may have changed since. Look first, and go on from what is really there. Don't do again what is done. If you can't tell whether something was sent, bought, booked, posted or deleted, ask the user before doing it.\n</earlier>\n\n"
    }
}

extension Preferences {
    /// Who tasks are told to: the AI, and its address where the person changed that, as another address is someone else.
    public static var toldTo: String { let p = provider, a = address(p); return a == p.defaultURL ? p.rawValue : p.rawValue + "@" + a }
}
