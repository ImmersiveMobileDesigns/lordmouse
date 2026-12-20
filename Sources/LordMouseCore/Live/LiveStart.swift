import Foundation

/// What live voice goes by when it starts, and what LordMouse says when it can't or when it is over.
extension Live {
    /// The person turned it on, for the company it goes to now.
    public static var allowed: Bool { Preferences.live && Preferences.liveAgreed == provider.rawValue }
    public static func allow(_ on: Bool) { Preferences.live = on; Preferences.liveAgreed = on ? provider.rawValue : "" }

    /// The chosen AI and voice, or the first of each.
    public static var model: String { models.first { $0.id == Preferences.liveModel }?.id ?? models[0].id }
    public static var voice: String { voices.first { $0.id == Preferences.liveVoice }?.id ?? voices[0].id }

    /// It sees pictures of the window: the person lets it, and macOS does.
    public static var sees: Bool { Preferences.livePictures && Eyes.allowed }

    /// A conversation as the person has it in Settings.
    public static func plan() -> Plan {
        var p = Plan(setup: Setup(model: model, voice: voice, language: language(Preferences.listenLanguage), rules: rules, tools: tools(pictures: sees)), key: Keys.get(provider))
        p.limits.steps = max(1, Preferences.maxSteps)
        return p
    }

    /// "de-DE" as "de", which is how the service writes a language down. Empty when none was picked, or when it has no such short name: then it finds out itself.
    static func language(_ picked: String) -> String { picked.isEmpty ? "" : Locale(identifier: picked).language.languageCode.flatMap { OwnKey.code($0.identifier) } ?? "" }

    /// Why it can't start, as far as Settings know.
    public static func trouble() -> Said? {
        if Preferences.guide { return Said("Live voice does things for you, and Guide Mode only shows them. Turn off Guide Mode in the menu first.") }
        if !Keys.has(provider) { return Said("Live voice needs your own \(provider.short) key. Add it in Settings > General.") }
        return Spend.overCap() == nil ? nil : Said("You’ve reached your spending limit for this month. Change it in Settings > AI, then start live voice.")
    }

    /// What the person is told once it is over. Nothing when they ended it themselves.
    public static func over(_ why: Why) -> Outcome? {
        let who = provider.short
        switch why {
        case .asked: return nil
        case .quiet: return .answer(Said("Nobody spoke for a while, so live voice has ended."))
        case .long: return .answer(Said("Live voice ends by itself after half an hour. Start it again if you need more."))
        case .locked: return .answer(Said("The Mac was locked, so live voice has ended."))
        case .cap: return .failed("You’ve reached your spending limit for this month, so live voice has ended. Change it in Settings > AI.")
        case .lost: return .failed("The connection to \(who) was lost, so live voice has ended.")
        case .offline: return .failed("LordMouse couldn’t reach \(who). Check the internet connection and try again.")
        case .key: return .failed("\(who) didn’t accept the key. Check it in Settings > General.")
        case .credit: return .failed("Your \(who) account has no credit left. Add some on its website, then try again.")
        case .limit: return .failed("\(who) says your account or key has reached its limit for this month. Raise the limit on its website, then try again.")
        case .turnedAway: return .failed("\(who) turned this down: the key has reached a limit, or the account has no credit left. Wait a minute and try again. If that doesn’t help, check your account on its website.")
        case .busy: return .failed("\(who) says this key has used its allowance for now. Wait a minute and try again.")
        case .model: return .failed("This key can’t use that voice AI. Choose the other one in Settings > General, or check your \(who) account.")
        case .country: return .failed("\(who) doesn’t offer this in the country you’re in.")
        case .barred: return .failed("\(who) doesn’t let this key use live voice. Its account may have no access to it, or the country you’re in isn’t served. Check your account on its website.")
        case .company: return .failed("Something went wrong at \(who), so live voice has ended. Try again in a moment.")
        case .microphone: return .failed("The microphone isn’t working, so live voice has ended.")
        case .speaker: return .failed("No speakers or headphones are working, so live voice has ended.")
        }
    }

    /// For history: how long it was, and never what was said.
    public static func title(minutes: Int) -> Said { minutes <= 1 ? Said("Live voice, 1 minute") : Said("Live voice, \(minutes) minutes") }

    /// About how much it has cost, rounded up to a cent: "$0.03".
    public static func about(_ s: Spent) -> String? { s.dollars > 0 ? Spend.money((s.dollars * 100).rounded(.up) / 100) : nil }

    /// Whether the next step waits at first, because the person is using the Mac. `used`: how long ago they last did since the
    /// step before. `before`: why that step was waiting when it ended. `same`: they have said nothing new since, which would be a go-ahead.
    public enum Rest: Sendable { case no, touch, asked }
    public static func waits(used: TimeInterval?, before: Rest, same: Bool, touch: Policy.Touch) -> Rest {
        if before == .asked, same { return .asked }
        let now = used.map { $0 < 1.5 } ?? false, stay = touch == .stay && same && (used != nil || before == .touch)
        return touch != .ignore && (now || stay) ? .touch : .no
    }
}
