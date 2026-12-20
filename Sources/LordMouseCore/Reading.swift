import Foundation

/// How long a result stays on screen when the panel goes by itself, as after a request made by name from across the room.
public enum Reading {
    /// That something is done takes a look, and an answer takes reading. A question waits for its answer.
    public static func time(_ outcomes: [Outcome], waiting: Bool, offer: Bool) -> TimeInterval {
        if waiting { return 120 }
        if outcomes.contains(where: \.wasStopped) { return 8 }
        let letters = outcomes.reduce(0) { n, o in if case .worked = o { n } else { n + o.message.count } }
        let read = letters == 0 ? 6 : min(180, 10 + 0.07 * Double(letters))
        return offer || outcomes.last?.onlyShown == true ? max(40, read) : read
    }
}
