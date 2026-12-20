import Foundation

/// Whether a new request may start. One at a time: two at once would press over each other, share one Stop button,
/// and answer each other's questions.
public struct Turn: Equatable, Sendable {
    /// Where a new request comes from.
    public enum From: Sendable, CaseIterable {
        /// The person, here at the Mac: typed, spoken, the menu, Run Again, a workflow, an offered next step.
        case person
        /// The person, or something they set up, from outside the panel: Siri, Shortcuts, a link, their phone.
        case outside
        /// Nobody's hand: an AI agent, or a schedule.
        case background
    }
    /// A task is running.
    public var working = false
    /// A question waits for the person's answer.
    public var asking = false
    /// The person is talking to LordMouse.
    public var listening = false
    /// The person is typing to LordMouse, or was just asked something.
    public var typing = false

    public init(working: Bool = false, asking: Bool = false, listening: Bool = false, typing: Bool = false) {
        self.working = working; self.asking = asking; self.listening = listening; self.typing = typing
    }

    public func allows(_ from: From) -> Bool {
        if working || asking { return false }
        switch from {
        case .person: return true
        case .outside: return !listening
        case .background: return !listening && !typing
        }
    }
}

/// What belongs to one request and to no other: who asked, and whether it only shows. It travels with the task itself,
/// so a question always knows which request it comes from, whatever else has been asked since.
public struct Run: Sendable, Identifiable {
    public let id = UUID()
    /// The connection of the AI agent that asked.
    public var agent: Int?
    /// Which agent that is: `Visitor.id`. Kept here because the connection can be gone before the request ends.
    public var agentID: String?
    /// The phone it came from.
    public var phone: String?
    /// A lordmouse:// link ran it without the person seeing its words first.
    public var unchecked: Bool
    /// It started by itself, on a schedule.
    public var scheduled: Bool
    /// It asked only to be shown: "how do I…", or an agent's guide.
    public var shows: Bool
    /// The step running now presses nothing: Guide Mode, or `shows`. Read once when it starts: turning Guide Mode on partway
    /// must not wave through the questions of a request that really presses things.
    public var guide = false
    /// Its app stays behind the one the person is using. See `Behind`.
    public var behind = false

    public init(agent: Int? = nil, agentID: String? = nil, phone: String? = nil, unchecked: Bool = false, scheduled: Bool = false, shows: Bool = false) {
        self.agent = agent; self.agentID = agentID; self.phone = phone; self.unchecked = unchecked; self.scheduled = scheduled; self.shows = shows
    }

    /// The request is the person's own words: typed, spoken, from their phone, Siri or a link they approved.
    /// Not when another AI wrote it, or a link ran it unseen.
    public var fromPerson: Bool { agent == nil && !unchecked }
    /// The person asked for it here, at the Mac: not from a phone, and it didn't start by itself.
    public var atTheMac: Bool { fromPerson && phone == nil && !scheduled }

    /// How long a question waits before it counts as no. Someone on their phone may have to take it out first.
    public var minutesToAnswer: Int { phone == nil ? 1 : 2 }

    /// The request this code is running for. Outside any request: one from the person, that really does things.
    @TaskLocal public static var current = Run()
}
