import Foundation

/// Which languages can be read in a picture, and which one is missing. What macOS can read grows with its versions, so it is asked.
extension Sight.Script {
    /// The kind of writing of a language, like "de" or "zh-Hant-TW".
    static func of(_ code: String) -> Sight.Script {
        let c = code.lowercased()
        if c.contains("latn") { return .latin }
        if c.contains("cyrl") { return .cyrillic }
        return switch Sight.base(c) {
        case "zh", "yue": .han
        case "ja": .japanese
        case "ko": .korean
        case "hi", "mr", "ne", "sa", "kok": .hindi
        case "ru", "uk", "bg", "be", "mk", "kk", "ky", "mn", "tg", "sr": .cyrillic
        case "el": .greek
        case "ar", "ars", "fa", "ur", "ps", "ckb": .arabic
        case "he", "yi": .hebrew
        case "th": .thai
        case "bn", "as", "pa", "gu", "or", "ta", "te", "kn", "ml", "si", "lo", "km", "my", "ka", "hy", "am": .other
        default: .latin
        }
    }
    static func of(_ u: Unicode.Scalar) -> Sight.Script? {
        switch u.value {
        case 0x900...0x97F: .hindi
        case 0x3040...0x30FF, 0xFF66...0xFF9F: .japanese
        case 0x3400...0x9FFF, 0x20000...0x3FFFF: .han
        case 0x1100...0x11FF, 0x3130...0x318F, 0xAC00...0xD7A3: .korean
        case _ where !u.properties.isAlphabetic: nil
        case ..<0x370, 0x1D00...0x1EFF, 0x2C60...0x2C7F, 0xA720...0xA7FF, 0xFB00...0xFB06, 0xFF21...0xFF5A: .latin
        case 0x370...0x3FF, 0x1F00...0x1FFF: .greek
        case 0x400...0x52F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: .cyrillic
        case 0x590...0x5FF, 0xFB1D...0xFB4F: .hebrew
        case 0x600...0x6FF, 0x750...0x77F, 0x870...0x8FF, 0xFB50...0xFDFF, 0xFE70...0xFEFF: .arabic
        case 0xE00...0xE7F: .thai
        default: .other
        }
    }
    /// Whether the rules know the words for paying and deleting in it. Where they don't, a word that was read never counts as sure.
    var hasRules: Bool { [.latin, .hindi, .korean, .japanese, .han].contains(self) }
    var rightToLeft: Bool { self == .arabic || self == .hebrew }
}

extension Sight {
    /// "de" of "de-DE". Norwegian has two names for the same.
    static func base(_ code: String) -> String {
        let b = code.lowercased().prefix { $0 != "-" && $0 != "_" }
        return b == "no" ? "nb" : b == "iw" ? "he" : String(b)
    }

    /// The language a request needs and this macOS can't read, or nil. `own`: the person's languages.
    static func missing(_ request: String, own: [String], among there: Set<String>) -> String? {
        for s in Script.inside(request) where s != .latin && !s.works(there) {
            // The person's own language with these letters, or the one most often written with them.
            if let c = own.first(where: { Script.of($0) == s }) { return base(c) }
            if let c = example(s, request) { return c }
        }
        // Letters with accents need their own language: another one reads "Törlés" as "Torles".
        let accents = request.unicodeScalars.contains { !$0.isASCII && Script.of($0) == .latin }
        guard accents, let mine = own.first(where: { Script.of($0) == .latin }).map(base), mine != "en", !there.contains(where: { base($0) == mine }) else { return nil }
        return mine
    }
    private static func example(_ s: Script, _ text: String) -> String? {
        switch s {
        case .latin: nil
        case .hindi: "hi"
        case .korean: "ko"
        case .japanese: "ja"
        case .han: "zh"
        case .cyrillic: "ru"
        case .greek: "el"
        case .arabic: "ar"
        case .hebrew: "he"
        case .thai: "th"
        case .other: text.unicodeScalars.lazy.compactMap { u in others.first { $0.0.contains(u.value) }?.1 }.first
        }
    }
    private static let others: [(ClosedRange<UInt32>, String)] = [(0x530...0x58F, "hy"), (0x980...0x9FF, "bn"), (0xA00...0xA7F, "pa"), (0xA80...0xAFF, "gu"), (0xB00...0xB7F, "or"), (0xB80...0xBFF, "ta"), (0xC00...0xC7F, "te"),
        (0xC80...0xCFF, "kn"), (0xD00...0xD7F, "ml"), (0xD80...0xDFF, "si"), (0xE80...0xEFF, "lo"), (0x1000...0x109F, "my"), (0x10A0...0x10FF, "ka"), (0x1200...0x137F, "am"), (0x1780...0x17FF, "km")]

    /// Why a word asked for may not have been found.
    static func cantRead(_ request: String) -> Said? {
        missing(request, own: Words.codes, among: supported).map { c in Said("This version of macOS can't read \(name(c, in: shown)) in pictures.") }
    }

    /// The language LordMouse shows, so the name of another one fits the sentence it is in.
    private static var shown: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }
    static func name(_ code: String, in locale: Locale) -> String { locale.localizedString(forIdentifier: code) ?? code }

    /// For Settings: the languages this macOS can read in a picture, by name and in order.
    public static var languages: [String] { names(supported, in: shown) }
    static func names(_ codes: Set<String>, in locale: Locale) -> [String] {
        // English in one country reads the same as in another. Chinese is written in two ways.
        let all = codes.map { name(["zh", "yue"].contains(base($0)) ? $0 : base($0), in: locale) }
        return Set(all).sorted { $0.compare($1, locale: locale) == .orderedAscending }
    }
}
