import Foundation

/// Names that are said a little differently than an app is called: only a part of it, with a small typo, or as speech
/// recognition misheard it. Plain rules, on this Mac.
extension Finder_ {
    /// What `resolve` finds, or else the one app the name is close to: "Word" is Microsoft Word 2024, "claculator" is Calculator.
    /// `heard`: the words were spoken in English, so the app may also only sound like that.
    public static func closest(_ said: String, apps: [String: URL], heard: Bool = false) -> Target? {
        resolve(said, apps: apps) ?? partly(said, apps: apps) ?? misspelled(said, apps: apps) ?? (heard ? Names.like(said, apps: apps) : nil)
    }

    /// The name said, without "the", or the whole one it is short for.
    private static func called(_ said: String) -> String {
        var n = Language.norm(said)
        for p in ["the ", "my ", "a "] where n.hasPrefix(p) { n.removeFirst(p.count); break }
        return aliases[n] ?? Words.english[Words.plain(said)] ?? n
    }
    /// CoreServices holds dozens of helpers nobody opens by a part of their name.
    static func own(_ apps: [String: URL]) -> [String: URL] { apps.filter { !$0.value.path.hasPrefix("/System/Library/CoreServices/") } }

    /// "Photoshop" is Adobe Photoshop 2025: the shortest name that begins or ends with the words said, as whole words.
    static func partly(_ said: String, apps: [String: URL]) -> Target? {
        let n = called(said)
        guard n.count >= 3 else { return nil }
        // The year or version at the end says nothing about which app it is. Of two years, the newer one.
        func bare(_ s: String) -> String { s.replacingOccurrences(of: #"(?: \d+)+$"#, with: "", options: .regularExpression) }
        let hits = own(apps).filter { a in a.key.hasPrefix(n + " ") || a.key.hasPrefix("microsoft " + n + " ") || bare(a.key).hasSuffix(" " + n) }
            .sorted { (bare($0.key).count, $1.key) < (bare($1.key).count, $0.key) }
        guard let first = hits.first else { return nil }
        // Two other apps that fit as well: neither.
        if hits.contains(where: { bare($0.key).count == bare(first.key).count && bare($0.key) != bare(first.key) && $0.value != first.value }) { return nil }
        return .app(first.value)
    }

    /// A small typo, and only when one app is clearly the closest. A website's name is no typo of an app's.
    static func misspelled(_ said: String, apps: [String: URL]) -> Target? {
        func whole(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }
        let n = whole(called(said)), most = n.count >= 9 ? 2 : 1
        guard n.count >= 5 else { return nil }
        var best: (URL, Int)?, tie = false
        for (name, url) in own(apps) {
            let k = whole(name)
            guard abs(k.count - n.count) <= most else { continue }
            let d = Names.distance(n, k)
            if d > most { continue }
            if let b = best, b.0 == url { best = (url, min(d, b.1)); if d < b.1 { tie = false } }
            else if d < best?.1 ?? .max { best = (url, d); tie = false } else if d == best?.1 { tie = true }
        }
        guard let best, !tie, !sites.keys.contains(where: { apps[$0] != best.0 && Names.distance(n, whole($0)) <= best.1 }) else { return nil }
        return .app(best.0)
    }
}

/// How names sound. English only.
public enum Names {
    /// How many letters to add, remove, change or swap with the next one to turn one word into the other.
    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var d = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in 0...a.count { d[i][0] = i }
        for j in 0...b.count { d[0][j] = j }
        for i in 1...a.count {
            for j in 1...b.count {
                d[i][j] = min(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1) }
            }
        }
        return d[a.count][b.count]
    }

    /// Roughly how a name sounds: its consonants, with those that are easily taken for each other made the same.
    /// "Claude", "cloud" and "clawed" are all "klt".
    static func sound(_ name: String) -> String {
        let c = Array(name.lowercased().filter { $0.isASCII && $0.isLetter })
        var out = "", i = 0
        while i < c.count {
            let next: Character = i + 1 < c.count ? c[i + 1] : " "
            let (s, used): (String, Int) = switch (c[i], next) {
            case ("p", "h"): ("f", 2)
            case ("g", "h"): ("", 2)
            case ("c", "h"): ("c", 2)
            case ("s", "h"): ("s", 2)
            case ("t", "h"): ("t", 2)
            case ("c", "k"): ("k", 2)
            case ("c", "e"), ("c", "i"), ("c", "y"): ("s", 1)
            case ("c", _), ("q", _), ("g", _), ("k", _): ("k", 1)
            case ("x", _): ("ks", 1)
            case ("s", _), ("z", _): ("s", 1)
            // "Clawed" and "tower": after a vowel it is part of the vowel.
            case ("w", _) where i > 0 && "aeiou".contains(c[i - 1]): ("", 1)
            case ("f", _), ("v", _), ("w", _): ("f", 1)
            case ("d", _), ("t", _): ("t", 1)
            case ("b", _), ("p", _): ("p", 1)
            case ("j", _): ("c", 1)
            case ("l", _), ("m", _), ("n", _), ("r", _): (String(c[i]), 1)
            // A vowel only counts at the start.
            default: (i == 0 ? "a" : "", 1)
            }
            if !s.isEmpty, !out.hasSuffix(s) { out += s }
            i += used
        }
        return out
    }

    /// How far a name is from what was heard. Nil when they don't sound the same.
    static func close(_ heard: String, _ name: String) -> Int? {
        let h = squash(heard), n = squash(name)
        if h == n { return 0 }
        // The first sound is the one heard best: "glad" is not "Claude", though a "g" further on may well be a "k".
        func first(_ s: String) -> Character? { s.first.map { $0 == "c" || $0 == "q" ? "k" : $0 == "z" ? "s" : $0 } }
        if first(h) != first(n), !(h.hasPrefix("ph") && n.hasPrefix("f")), !(n.hasPrefix("ph") && h.hasPrefix("f")) { return nil }
        // Two consonants fit too many names, and words that share their consonants and little else are different words.
        let a = sound(h), d = Apps.distance(h, n)
        return a.count >= 3 && a == sound(n) && d * 2 <= max(h.count, n.count) ? d : nil
    }

    /// The one app or website that sounds like what was heard: "the cloud" is Claude. Nil when two fit equally well. An app the person
    /// keeps LordMouse out of is never guessed at.
    static func like(_ heard: String, apps: [String: URL]) -> Finder_.Target? {
        var n = Language.norm(heard)
        for p in ["the ", "my ", "a "] where n.hasPrefix(p) { n.removeFirst(p.count); break }
        var near: [(d: Int, name: String, to: Finder_.Target)] = Finder_.own(apps).filter { Policy.refusal(.app($0.value)) == nil }.compactMap { a in close(n, a.key).map { ($0, a.key, .app(a.value)) } }
        near += Finder_.sites.compactMap { s in close(n, s.key).flatMap { d in URL(string: s.value).map { (d, s.key, .web($0)) } } }
        near.sort { ($0.d, $0.name) < ($1.d, $1.name) }
        guard let first = near.first else { return nil }
        // An app is in the list by each of its names, and as a website too.
        return near.contains { $0.d == first.d && $0.to != first.to && $0.name != first.name } ? nil : near.first { $0.name == first.name && $0.to.isApp }?.to ?? first.to
    }

    static func squash(_ s: String) -> String { Language.norm(s).replacingOccurrences(of: " ", with: "") }

    /// Whether two spellings differ only in their vowels: "Marella" and "Mirella", but not "Carla" and "Carol", who are two people.
    private static func onlyVowelsDiffer(_ a: String, _ b: String) -> Bool {
        func shape(_ s: String) -> String { s.reduce(into: "") { out, c in let c: Character = "aeiouy".contains(c) ? "-" : c; if out.last != c { out.append(c) } } }
        // The last letter often tells two people apart: "Maria" and "Mario".
        return shape(a) == shape(b) && Apps.distance(a, b) <= 2 && a.last == b.last
    }

    /// Puts the person's own names right in what was heard: "reply to Mirella" when it was written "Marella", or "chat via" for
    /// "ChatVia". Ordinary words are left alone: only one the recogniser took for a name, with a capital, is changed for its sound.
    public static func mend(_ text: String) -> String {
        let own = Preferences.expectedNames
        return mend(text, own: own) { n in own.contains { squash($0) == squash(n) } || Finder_.resolve(n, apps: Apps.now().names) != nil }
    }
    static func mend(_ text: String, own: [String], known: (String) -> Bool = { _ in false }) -> String {
        let text = apartAgain(text, known: known)
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init), changed = false
        for name in own.map({ $0.trimmingCharacters(in: .whitespaces) }) where squash(name).count >= 3 {
            let whole = name.split(whereSeparator: \.isWhitespace).count
            for size in (1...(whole + 1)).reversed() {
                var i = 0
                while i + size <= words.count {
                    defer { i += 1 }
                    let part = words[i..<(i + size)].joined(separator: " ")
                    guard let from = part.firstIndex(where: { $0.isLetter || $0.isNumber }), let to = part.lastIndex(where: { $0.isLetter || $0.isNumber }) else { continue }
                    var core = String(part[from...to]), tail = String(part[part.index(after: to)...])
                    let lead = String(part[..<from])
                    // The recogniser writes a name with a capital. So does the first word of a sentence, which says nothing.
                    let named = i > 0 && core.split(separator: " ").allSatisfy { $0.first?.isUppercase == true }
                    if let s = ["'s", "’s"].first(where: core.hasSuffix) { tail = String(core.suffix(s.count)) + tail; core = String(core.dropLast(s.count)) }
                    if core.isEmpty || core == name { continue }
                    // Words are only joined, or taken apart, when that spells the name exactly.
                    let a = squash(core), b = squash(name)
                    if a == b || (named && size == whole && onlyVowelsDiffer(a, b)) { words.replaceSubrange(i..<(i + size), with: [lead + name + tail]); changed = true }
                }
            }
        }
        return changed ? words.joined(separator: " ") : text
    }

    /// "OpenClaude" is "Open Claude" written as one word, unless there is an app of that name, like OpenOffice.
    public static func apartAgain(_ said: String, known: (String) -> Bool = { Finder_.resolve($0, apps: Apps.now().names) != nil }) -> String {
        let word = said.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "[.!?]+$", with: "", options: .regularExpression)
        for verb in ["Open", "Close"] where word.hasPrefix(verb) {
            let name = word.dropFirst(verb.count)
            if !name.contains(" "), name.first?.isUppercase == true, !known(word) { return verb + " " + name }
        }
        return said
    }

    /// What speech recognition is told to expect besides what is on screen: the names of the open apps.
    public static func openApps(_ names: [String]) -> [String] {
        var seen = Set<String>()
        // A long title is no name to say.
        return names.filter { n in !n.isEmpty && n.count <= 40 && n.split(separator: " ").count <= 4 && seen.insert(Language.norm(n)).inserted }
    }
}
private extension Finder_.Target { var isApp: Bool { if case .app = self { true } else { false } } }
