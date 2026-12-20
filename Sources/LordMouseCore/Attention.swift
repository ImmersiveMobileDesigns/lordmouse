import Foundation

/// Who has been talking to whom in a conversation, and when it is over by itself. The microphone stays on for as long as something is for
/// LordMouse, and not for as long as anybody talks: a television or colleagues could keep it on all day.
public struct Attention: Sendable {
    /// How long a conversation goes on with nothing for LordMouse, while a question of its own waits, and while a task waits as they told it to.
    static let quietFor: TimeInterval = 60, answerFor: TimeInterval = 120, pausedFor: TimeInterval = 300
    /// This much longer at most when somebody is just saying something: it may be for LordMouse.
    static let finishSaying: TimeInterval = 30
    /// How long "Was that for me?" waits for the answer.
    public static let toAnswer: TimeInterval = 15
    /// Phrases in a row that weren't for LordMouse, before it stops listening.
    static let most = 3
    /// How long after people were heard talking to each other a yes may be theirs, and how long they may be quiet and still be in the same talk.
    static let peopleFor: TimeInterval = 10, sameTalk: TimeInterval = 45
    /// How long after a stop what is said may be the rest of it, and how long words belong to the same breath: "stop, stop, stop" is one stop.
    static let cutFor: TimeInterval = 30, oneBreath: TimeInterval = 0.7

    /// When something was last for LordMouse, or LordMouse last did or said something.
    public private(set) var heeded: Date
    /// Until when they can answer what it asked out loud.
    private var asking: Date?
    private var strays = 0, due: Date?, people: (at: Date, phrases: Int)?
    /// When a task was last told to stop.
    public private(set) var stoppedAt = Date.distantPast
    private var cut = false
    /// When somebody said a yes that may have been for somebody else.
    private var yesAt = Date.distantPast
    public init(_ now: Date = Date()) { heeded = now }

    /// Something was for LordMouse. `surely`: said with its name, with the shortcut held, or with the button.
    public mutating func heed(surely: Bool = false, _ now: Date = Date()) { heeded = now; due = nil; asking = nil; if surely { strays = 0; people = nil; yesAt = .distantPast } }
    /// LordMouse is talking itself, which is part of the conversation.
    public mutating func goesOn(_ now: Date = Date()) { heeded = now }
    /// What it heard may not have been for it, but it took a while to find out: there is still a moment to say it again.
    public mutating func stay(_ now: Date = Date()) { heeded = max(heeded, now.addingTimeInterval(20 - Self.quietFor)) }
    /// A request or a change of plan was taken: whatever was counted before that says nothing any more.
    public mutating func took() { strays = 0; due = nil; cut = false }
    public mutating func peopleSpoke(_ now: Date = Date()) { people = (now, among(now, 1) ? people!.phrases + 1 : 1) }
    /// Whether people were heard talking to each other just now, and whether they are in the middle of it. One phrase alone may be a request that was misheard.
    public func peopleAbout(_ now: Date = Date()) -> Bool { people.map { now.timeIntervalSince($0.at) < Self.peopleFor } ?? false }
    public func among(_ now: Date = Date(), _ phrases: Int = 2) -> Bool { people.map { $0.phrases >= phrases && now.timeIntervalSince($0.at) < Self.sameTalk } ?? false }

    /// A phrase that wasn't for LordMouse, or may not have been. After a few it goes, once there was time to see why. `asks`: and to answer.
    public mutating func stray(asks: Bool, _ now: Date = Date()) {
        strays += 1
        if strays >= Self.most, due == nil { due = now.addingTimeInterval(asks ? 12 : 4) }
    }

    /// It asks once more, and listens for as long as that takes.
    public mutating func asksAgain(_ now: Date = Date()) { if due != nil { due = now.addingTimeInterval(12) } }
    /// It is asking "Was that for me?" out loud, or waits for its turn to. The time to answer begins after that, and nothing ends before it is over.
    /// `heeded` stays: that it asked is no reason to take what comes next for a request.
    public mutating func asksAloud(_ now: Date = Date()) { asking = now.addingTimeInterval(Self.toAnswer); if due != nil { due = asking } }
    public mutating func saidYes(_ now: Date = Date()) { yesAt = now }
    public func yesBefore(_ now: Date = Date()) -> Bool { now.timeIntervalSince(yesAt) < Self.peopleFor }

    public mutating func stopped(_ now: Date = Date()) { stoppedAt = now; cut = true }
    /// Whether a task was told to stop a moment ago and nothing was begun since: what is said then may be the rest of that sentence.
    public func justCut(ending: Bool, _ now: Date = Date()) -> Bool { cut && (ending || now.timeIntervalSince(stoppedAt) < Self.cutFor) }
    /// Whether words that began at `from` still belong to the last stop.
    public func sameBreath(_ from: Date) -> Bool { from <= stoppedAt.addingTimeInterval(Self.oneBreath) }

    public enum State: Sendable { case waiting, answering, paused(since: Date), busy }
    public enum End: Sendable, Equatable { case nobody, notForMe, stillPaused }
    /// Whether the conversation is over, and why. `hearing`: somebody is just saying something.
    public func over(_ state: State, hearing: Bool, _ now: Date = Date()) -> End? {
        func past(_ at: Date) -> Bool { now > at && (!hearing || now.timeIntervalSince(at) > Self.finishSaying) }
        switch state {
        case .busy: return nil
        // A task can work for an hour before it is told to wait.
        case .paused(let since): return past(max(heeded, since).addingTimeInterval(Self.pausedFor)) ? .stillPaused : nil
        case .waiting, .answering:
            if let due, past(due) { return .notForMe }
            if let asking, now < asking { return nil }
            var long = Self.quietFor
            if case .answering = state { long = Self.answerFor }
            return past(heeded.addingTimeInterval(long)) ? .nobody : nil
        }
    }
}
