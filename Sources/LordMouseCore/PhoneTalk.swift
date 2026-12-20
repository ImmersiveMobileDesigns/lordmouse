import Foundation

/// What a paired phone is told, and what it may answer. The connection is `Relay`, and the app does the rest.
extension Engine.Question {
    /// About who may use LordMouse, or what a link wants: answered on this Mac only. A phone only learns that something is asked.
    public var hereOnly: Bool { visitor != nil || isPhone || isLink }

    /// A phone scanned the code. The digits stand in a box of their own, to compare with the phone's.
    public static func phone(name: String, check: String) -> Self {
        var q = Self(Said("Let “\(name)” control this Mac"), app: "LordMouse", frame: .zero, detail: check, risky: false)
        q.isPhone = true; q.needsButton = true      // a word that LordMouse only hears could come from anybody in the room
        return q
    }

    /// The longest exact words, and the longest question, that a phone is shown.
    static let mostDetail = 4000, mostAction = 1500
    /// Nobody can say yes from afar to words they weren't shown.
    public var shownWholeOnPhone: Bool { (detail ?? "").unicodeScalars.count <= Self.mostDetail && onPhone.unicodeScalars.count <= Self.mostAction }

    /// The question as the phone page and the iPhone app take it. Both have shown it this way since the first version, so what is asked
    /// comes last: the app puts its question mark after it. `agent` and `request`: whose task it is, when an AI agent asked for it.
    public func forPhone(id: Int, agent: String? = nil, request: String = "") -> [String: Any] {
        var words: [String] = []
        if let agent { words.append(String(localized: "\(agent) asked: \(PhoneTalk.cut(request, 300)).", comment: "On the person’s phone, before a question: which AI agent asked LordMouse for what.")) }
        if risky, !isOwn { words.append(String(localized: "This may be hard to undo.", comment: "On the person’s phone, before the question.")) }
        else if risky, let note { words.append(note) }
        var q: [String: Any] = ["id": id, "text": (words + [PhoneTalk.cut(onPhone, Self.mostAction)]).joined(separator: " ")]
        if let detail { q["detail"] = PhoneTalk.cut(detail, Self.mostDetail) }
        return q
    }
}

public enum PhoneTalk {
    /// On one line: no Return may hide in what a phone asks for.
    public static func oneLine(_ s: String) -> String {
        String(String.UnicodeScalarView(s.unicodeScalars.map { s in
            [.control, .lineSeparator, .paragraphSeparator].contains(s.properties.generalCategory) ? " " : s
        })).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Shortened, and it shows.
    public static func cut(_ s: String, _ most: Int) -> String {
        s.unicodeScalars.count <= most ? s : String(String.UnicodeScalarView(s.unicodeScalars.prefix(most - 1))) + "…"
    }
    /// The first question's number. It goes on from the time LordMouse was opened, so a yes to a question from before that never lands on
    /// a new one. A number and no text, because the iPhone app reads only numbers.
    public static func firstQuestion(_ now: Date = Date()) -> Int { Int(now.timeIntervalSince1970 * 1000) }

    /// What the phone offers to ask again: the person's workflows, then what they asked last themselves. Short ones on one line.
    public static func chips(flows: [String], past: [History.Entry], phones: [String] = Relay.phones.map(\.name)) -> [String] {
        var out: [String] = []
        for c in flows + past.askedByPerson(phones: phones).filter(\.repeatable).map(\.request) {
            let c = c.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !c.isEmpty, c.count <= 80, c == oneLine(c), !out.contains(where: { $0.caseInsensitiveCompare(c) == .orderedSame }) else { continue }
            out.append(c)
            if out.count == 6 { break }
        }
        return out
    }
}

/// The phones that asked to be let in, the oldest first. They wait until the person can see the question, but not for ever.
public struct PhoneLine: Sendable {
    static let patience: TimeInterval = 10 * 60
    private var asked: [(phone: Relay.Phone, at: Date)] = []
    public init() {}
    public var first: Relay.Phone? { asked.first?.phone }
    public mutating func add(_ p: Relay.Phone, now: Date = Date()) { asked.removeAll { $0.phone.id == p.id }; asked.append((p, now)) }
    public mutating func next() -> Relay.Phone? { asked.isEmpty ? nil : asked.removeFirst().phone }
    public mutating func clear() { asked = [] }
    /// Takes out the ones that waited too long.
    public mutating func tired(now: Date = Date()) -> [Relay.Phone] {
        let old = asked.filter { now.timeIntervalSince($0.at) > Self.patience }.map(\.phone)
        asked.removeAll { a in old.contains { $0.id == a.phone.id } }
        return old
    }
}
