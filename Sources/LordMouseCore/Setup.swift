import Foundation

/// The steps of the Setup window, in order.
public enum SetupStep: Int, CaseIterable, Sendable {
    case tryIt, permissions, ai, voice

    /// Where Setup opens: at the start the first time, later at the permission that's missing, or at the AI once all is well.
    /// `seen`: the person finished Setup before, or put it off.
    public static func first(seen: Bool, canControl: Bool) -> SetupStep { !seen ? .tryIt : canControl ? .ai : .permissions }
    /// Whether Setup opens by itself when LordMouse starts. Once the person closed it, it waits in the menu instead.
    public static func opensItself(done: Bool, putOff: Bool, canControl: Bool) -> Bool { !putOff && (!done || !canControl) }
    /// What Setup does when LordMouse starts: the step to open at, or nil when it stays in the menu.
    /// `open`: the step it was open at when LordMouse quit. macOS may ask for that itself, like after the microphone is allowed, so Setup goes on there.
    public static func atStart(open: SetupStep?, done: Bool, putOff: Bool, canControl: Bool) -> SetupStep? {
        open ?? (opensItself(done: done, putOff: putOff, canControl: canControl) ? first(seen: done || putOff, canControl: canControl) : nil)
    }
    public var next: SetupStep? { SetupStep(rawValue: rawValue + 1) }
    public var previous: SetupStep? { SetupStep(rawValue: rawValue - 1) }

    /// What follows Permissions. With Apple Intelligence ready and no other AI in use there's nothing to decide,
    /// so the AI step is skipped. Its tab stays for anyone who wants another one.
    public static func afterPermissions(onDevice: Bool, using ai: Cloud.Provider) -> SetupStep { onDevice && ai == .onDevice ? .voice : .ai }
    /// Where Back goes: past an AI step the person never saw.
    public func back(skippedAI: Bool) -> SetupStep? { self == .voice && skippedAI ? .permissions : previous }
}

/// What the first step of Setup makes of the words typed there. LordMouse may not control anything yet, so it only opens things.
public enum FirstTry: Equatable {
    case open(Finder_.Target)
    /// The person told LordMouse to stay out of it.
    case refused(Said)
    /// A fine request, but it needs a permission or an AI first.
    case later

    public static func understand(_ typed: String, apps: [String: URL]) -> FirstTry {
        let steps = Language.steps(typed)
        guard steps.count == 1, case .open(let what)? = Language.instant(steps[0]), let t = Finder_.closest(what, apps: apps) else { return .later }
        return Policy.refusal(t).map { .refused($0) } ?? .open(t)
    }
}

/// The AI being set up in the Setup window. Nothing here is saved until it works and the person goes on.
public struct SetupChoice: Equatable, Sendable {
    public var provider: Cloud.Provider
    public var model: String, address: String
    public var hasKey: Bool
    /// The provider answered with this key and address, now or when it was set up before.
    public var works: Bool

    public init(provider: Cloud.Provider, model: String, address: String, hasKey: Bool, works: Bool) {
        self.provider = provider; self.model = model; self.address = address; self.hasKey = hasKey; self.works = works
    }

    /// What's saved for this AI. One with a saved key, or already in use, was set up before and needs no new check.
    public init(saved p: Cloud.Provider) {
        let key = p.needsKey && Keys.has(p)
        // Claude Code or Codex can have been removed since.
        let used = p == Preferences.provider && !NewMac.aiIsUnchecked && (!p.runsProgram || Preferences.problem() == nil)
        self.init(provider: p, model: Preferences.model(p), address: Preferences.address(p), hasKey: key, works: key || used && !p.needsKey)
    }

    /// The AI Setup starts with: the one that was chosen, also when it has a problem, because this is where that gets solved.
    /// Where none ever was, that is what this Mac can do by itself: Apple Intelligence, or exact words only while that isn't ready.
    public static func start(_ used: SetupChoice) -> Cloud.Provider { used.provider }

    /// Whether LordMouse can use it as it is. On this Mac it always can: without Apple Intelligence it follows exact words.
    public var ready: Bool {
        if provider == .onDevice { return true }
        let blank = { (s: String) in s.trimmingCharacters(in: .whitespaces).isEmpty }
        return works && (hasKey || !provider.needsKey) && !blank(model) && !blank(address)
    }
}
