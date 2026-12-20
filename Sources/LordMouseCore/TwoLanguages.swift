import Foundation
import NaturalLanguage

/// Two languages at once, for people who mix them: each has a recogniser of its own, on this Mac, and the one that makes the most sense of a
/// phrase counts. Off until the person picks a second language. Apple has no recogniser that finds out the language by itself.
enum TwoLanguages {
    /// What one of them made of a phrase. `sure`: on average, 0 when it doesn't tell. `least`: of the word it was least sure of.
    struct Heard: Equatable, Sendable { var text: String, sure: Float, least: Float, language: String }

    /// The better of the two. In doubt it is the first language, the one they picked to listen in: the two don't measure alike, so the other
    /// has to be clearly ahead.
    static func better(_ first: Heard, _ other: Heard) -> Heard {
        let a = Language.norm(first.text), b = Language.norm(other.text)
        if b.isEmpty { return first }
        if a.isEmpty { return other }
        // Words written down in the wrong language are hardly words of that language.
        let fits = (likely(first, or: other.language), likely(other, or: first.language))
        guard first.sure > 0, other.sure > 0 else { return fits.1 > fits.0 + 0.3 ? other : first }
        return other.sure + 0.2 * fits.1 > first.sure + 0.2 * fits.0 + 0.08 ? other : first
    }
    /// How much the words look like the language they were written down in, 0 to 1. A single word says little about that.
    private static func likely(_ h: Heard, or: String) -> Float {
        guard h.language != or, h.text.split(separator: " ").count > 1 || Words.plain(h.text).count > 3 else { return 0.5 }
        return Float(share(of: h.language, in: h.text, or: or))
    }
    static func share(of language: String, in text: String, or: String) -> Double {
        let r = NLLanguageRecognizer()
        r.languageConstraints = [NLLanguage(language), NLLanguage(or)]
        r.processString(text)
        return r.languageHypotheses(withMaximum: 2)[NLLanguage(language)] ?? 0
    }

    static func code(_ id: String) -> String { Locale(identifier: id).language.languageCode?.identifier ?? "" }
    /// The second language when a text to read out is in that one, so it gets a voice that can say it.
    static func toRead(_ text: String, usual: String, other: String = Preferences.otherLanguage) -> String? {
        let second = code(other)
        return second.isEmpty || second == usual ? nil : share(of: second, in: text, or: usual) > 0.8 ? second : nil
    }
}

extension Preferences {
    /// Another language to listen for beside the one in `listenLanguage`. Empty: none.
    public static var otherLanguage: String { get { UserDefaults.standard.string(forKey: "voice.language2") ?? "" } set { UserDefaults.standard.set(newValue, forKey: "voice.language2") } }
}

extension Voice {
    /// Only the recogniser of macOS 26 is quick enough to run twice.
    public static var canHearTwo: Bool { if #available(macOS 26, *) { !older } else { false } }
    static func otherLocale(than first: Locale) async -> Locale? {
        #if DEBUG
        // To try it with two kinds of one language, on a Mac that has the files of no other.
        if let id = ProcessInfo.processInfo.environment["LORDMOUSE_SECONDSPEECH"] { return Locale(identifier: id) }
        #endif
        let id = Preferences.otherLanguage
        guard #available(macOS 26, *), !older, !id.isEmpty, TwoLanguages.code(id) != first.language.languageCode?.identifier else { return nil }
        return await Listener26.supported(Locale(identifier: id))
    }
    /// Apple's speech files for the second language. Nil when none is picked, or it is the same as the first.
    public static func otherFiles() async -> Files? {
        guard #available(macOS 26, *), let first = await locale(), let l = await otherLocale(than: first) else { return nil }
        return await Listener26.onThisMac(l) ? .here : .canGet
    }
    /// Only called from the button in Settings.
    public static func installOther() async throws {
        guard #available(macOS 26, *), let first = await locale(), let l = await otherLocale(than: first) else { throw Problem.language }
        try await Listener26.install(l) { _ in }
    }
}
