import Foundation

/// While a task runs that was asked for out loud, nobody should have to say the whole phrase to stop it: a plain "stop", or "stop, LordMouse",
/// is enough, also in the middle of other talk. Stopping one by mistake does little harm, and one that goes on after "stop" is the worst of all.
extension Wake {
    /// How long after a stop somebody can say what to do instead without the name, and how long after a request a "stop" counts before the
    /// task it asked for has begun.
    static let insteadFor: TimeInterval = 3, justAsked: TimeInterval = 3

    /// The words of one phrase as they come in.
    struct Minding {
        private var breaths = Talk.Breaths(), looked = "", wasQuiet = false
        /// A stop in it has counted. One phrase is one stop.
        private(set) var stopped = false
        /// `quiet`: they have stopped talking for a moment. True once, when they tell it to stop.
        mutating func hears(_ all: String, quiet: Bool) -> Bool {
            defer { looked = all; wasQuiet = quiet }
            guard !stopped, !all.isEmpty, all != looked || (quiet && !wasQuiet) else { return false }
            let words = Wake.called(all, busy: true) ?? all
            if Talk.saysStop(words) || breaths.stops(all, quiet: quiet) { stopped = true; return true }
            if quiet { breaths.breath(all) }
            return false
        }
    }

    /// What is asked for right after a stop: in the phrase that began within a moment of it (`said`), or in one breath with it, "Stop! Open
    /// Calculator." Only a plain request is for LordMouse then, and not what they say to somebody else.
    static func instead(_ said: String, afterStop: Bool, english: Bool = true) -> String? {
        let past = Talk.pastTheStop(said)
        guard let more = past ?? (afterStop ? said : nil) else { return nil }
        if past == nil, Talk.holdsBack(more) || Talk.halts(more) || Talk.stopInside(more) != nil { return nil }
        if Talk.holdsBack(more) || Meant.complains(more) || Meant.leftOfAStop(more) { return nil }
        return Meant.byWords(more, english: english) >= .likely && Meant.orders(more) ? trimmed(more) : nil
    }
}
