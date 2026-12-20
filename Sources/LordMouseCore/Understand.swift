import Foundation

/// Understands requests in the languages LordMouse speaks besides English. The words are in `Words.swift`, one list per language.
/// Plain rules, like the English ones in `Language`: no model, so it is instant and always does the same thing.
///
/// A list holds patterns like "mach {x} auf" or "{x} öffnen". They match the whole request, so an ordinary sentence that
/// only holds such a word isn't taken for a command.
/// In a pattern: `(a|b)` is one of these, `[a]` may be there or not, `{x}` is what it's about, `{f}` a text box,
/// `{n}` a number, `{s}` a website LordMouse can search. A space is optional in Japanese, Korean and Chinese.
extension Words {
    /// What a request asks for.
    enum Say: String, CaseIterable {
        case expect
        case forgetAll, rememberHere, remember, watch, recall
        case showNumbers, hideNumbers, number
        case clearDrawing, circle, arrow
        case scrollTop, scrollBottom, scrollDown, scrollUp
        case undoThat, undo, redo, copy, paste, cut, selectAll, screenshot
        case doubleClick, rightClick
        case searchSite, search
        /// `start` is both "open the app" and "turn it on", which is one word in Korean, Chinese and Hindi.
        case start, turnOn, turnOff
        case open, press, type, set
        /// Something for the AI. It only shows where one step ends and the next begins.
        case other
    }

    struct Found {
        let say: Say, words: Words
        var x = "", f = "", n = "", s = ""
        /// `x` and `f` with everything between them, for when the text box turns out not to be one:
        /// "schreib ich bin in Berlin" has no box called Berlin.
        var whole = ""
    }

    // MARK: which languages

    /// The languages the person uses besides English: the ones in System Settings, the one LordMouse shows, and the one it listens in.
    static var codes: [String] { ownCodes ?? ([Preferences.listenLanguage] + Bundle.main.preferredLocalizations + Locale.preferredLanguages) }
    static var own: [Words] {
        var out: [Words] = []
        for c in codes { if let w = all.first(where: { c.lowercased().hasPrefix($0.code) }), !out.contains(where: { $0.code == w.code }) { out.append(w) } }
        return out
    }
    /// For tests.
    @TaskLocal static var ownCodes: [String]?

    /// The person's own languages first, then the others.
    static var ordered: [Words] { let mine = own; return mine + all.filter { w in !mine.contains { $0.code == w.code } } }

    // MARK: understanding one step

    static func find(_ request: String) -> Found? {
        let mine = Set(own.map(\.code)), t = Folded(Language.clean(request)).text
        for w in ordered {
            // In a language the person doesn't use, one plain word ("coupe", "copie") or an English-looking start is more likely a name.
            if !mine.contains(w.code), w.latin, !t.contains(" ") || w.looksEnglish(t) { continue }
            if let f = w.find(request) { return f }
        }
        return nil
    }

    /// "Lance Armstrong" and "tape measure" are English; "lance la Calculatrice" and "tape sur OK" are not.
    private func looksEnglish(_ t: String) -> Bool {
        guard let w = shy.first(where: { t.hasPrefix($0 + " ") }) else { return false }
        let next = t.dropFirst(w.count + 1).split { " '".contains($0) }.first.map(String.init) ?? ""
        return !["le", "la", "les", "l", "un", "une", "mon", "ma", "sur", "dans", "o", "os", "um", "uma", "para", "em", "de", "het", "een", "mijn", "naar"].contains(next)
    }

    func find(_ request: String) -> Found? {
        let t = Folded(Language.clean(request)), asks = Folded(request).text.trimmingCharacters(in: .whitespaces).hasSuffix("?")
        guard mayBe(t.text), let p = Self.compiled[code] else { return nil }
        var from = 0, to = t.length, asked = false
        // "Kannst du bitte … öffnen", "…を開いてください": the polite words around it.
        while let r = p.please?.match(t, from, to), r.end > from, r.end < to { from = r.end; asked = true }
        while let r = p.thanks?.match(t, from, to), r.start < to, r.start > from { to = r.start; asked = true }
        // "Machst du das Licht an?" may be a question, "Kannst du …?" is a request.
        if asks, !asked { return nil }
        // "Schreib danke": here the polite word is what to type.
        for end in to < t.length ? [to, t.length] : [to] {
            for (say, one) in p.say {
                guard let m = one.match(t, from, end) else { continue }
                // "Warte auf „Gesendet“" looks for that word. "Warte auf Sam" is for the AI.
                if say == .expect {
                    guard let q = Language.quoted(request), !q.isEmpty else { continue }
                    return Found(say: say, words: self, x: q, whole: q)
                }
                let out = Found(say: say, words: self, x: m.group("x"), f: m.group("f"), n: m.group("n"), s: m.group("s"), whole: m.whole)
                return refuses(out, verbLast: !m.endsWithX) || wonders(out, t.text) ? nil : out
            }
        }
        return nil
    }

    /// "Safari nicht öffnen", "सफ़ारी मत खोलो": told not to.
    private func refuses(_ f: Found, verbLast: Bool) -> Bool {
        guard spaced, !f.x.isEmpty else { return false }
        let w = RiskWords.spell(f.x).split(separator: " ").map(String.init), no = Set(not.map(RiskWords.spell))
        switch f.say {
        case .type, .search, .searchSite: return verbLast && w.last.map(no.contains) == true
        case .remember, .rememberHere, .watch, .recall: return false
        default: return w.contains(where: no.contains)
        }
    }

    /// "नोट्स कैसे खोलें" asks how to open Notes, and "いつもSafariで開いて" is a wish for every time. Neither is a name to look for.
    /// Only where the verb comes last: elsewhere such a request doesn't begin with the verb.
    private func wonders(_ f: Found, _ said: String) -> Bool {
        guard verbLast || !spaced, [.open, .start, .press, .turnOn, .turnOff, .set].contains(f.say), let p = Self.compiled[code] else { return false }
        let x = Folded(f.whole), t = Folded(said)
        return p.how?.match(t, 0, t.length) != nil || p.always?.match(x, 0, x.length)?.start == 0
    }

    /// A quick look at the letters: Japanese words never match a German request.
    private func mayBe(_ t: String) -> Bool {
        var kana = false, han = false, hangul = false, hindi = false
        for u in t.unicodeScalars {
            switch u.value {
            case 0x3040...0x30FF: kana = true
            case 0x3400...0x9FFF: han = true
            case 0xAC00...0xD7A3: hangul = true
            case 0x900...0x97F: hindi = true
            default: break
            }
        }
        switch code {
        case "ja": return kana || (han && !hangul)
        case "zh": return han && !kana && !hangul
        case "ko": return hangul
        case "hi": return hindi
        default: return t.contains { $0.isASCII && $0.isLetter }
        }
    }

    // MARK: several steps

    /// "Öffne Notizen und drücke auf Neue Notiz" -> two steps, or nil when it is one.
    static func steps(_ request: String) -> [String]? {
        let t = Folded(request).text
        for w in ordered where w.mayBe(t) { if let s = w.split(request) { return s } }
        return nil
    }
    /// Something to remember, or to watch for, is kept whole, whatever words it holds.
    static func keepsWhole(_ request: String) -> Bool { find(request).map { [.remember, .rememberHere, .watch, .recall].contains($0.say) } ?? false }

    /// Splits only where both sides are something to do, so "Salz und Pfeffer" stays whole in every language.
    private func split(_ request: String) -> [String]? {
        guard let p = Self.compiled[code] else { return nil }
        let t = Folded(request)
        // "스크린샷 찍는 방법 알려줘": how to do one thing.
        if verbLast, p.how?.match(t, 0, t.length) != nil { return nil }
        for m in p.joins.all(t) where m.start > 0 && m.end < t.length {
            let left = t.original(0, m.start), right = t.original(m.end, t.length)
            let found = find(left)
            guard found != nil || Language.english(left) != nil else { continue }
            // Only a space: "नीचे स्क्रॉल करो" is one step, though "नीचे" would do by itself.
            // "कॉपी बटन दबाओ" and "저장 버튼 눌러줘" name a button.
            if t.original(m.start, m.end).allSatisfy(\.isWhitespace) {
                if alone.contains(where: { Self.plain($0) == Self.plain(left) }) { continue }
                if let f = found, let next = right.split(separator: " ").first, find(left + " " + next)?.say == f.say { continue }
            }
            // Words to be typed may hold "and": they stay whole, unless it says "then" or the verb has already come.
            if !verbLast, let f = found, [.type, .search, .searchSite, .set].contains(f.say), p.then?.match(t, m.start, m.end) == nil { return nil }
            if let more = split(right) { return [Language.clean(left)] + more }
            if find(right) != nil || Language.english(right) != nil || asks(right) { return [Language.clean(left), Language.clean(right)] }
        }
        return nil
    }
    private func asks(_ s: String) -> Bool { let t = Folded(s); return Self.compiled[code]?.asks?.match(t, 0, t.length) != nil }

    // MARK: names

    /// The ways to read a name in a request: as said, without "the" and "button", and as a digit.
    func names(_ said: String) -> [String] {
        let p = Self.compiled[code]
        var out = [Language.unquote(said)]
        func add(_ s: String) { let s = Language.unquote(s); if !s.isEmpty, !out.contains(s) { out.append(s) } }
        for _ in 0..<3 {
            let t = Folded(out.last!)
            var from = 0, to = t.length
            if let r = p?.lead?.match(t, 0, to), r.end < to { from = r.end }
            if let r = p?.things?.match(t, from, to), r.start > from { to = r.start }
            if from > 0 || to < t.length { add(t.original(from, to)) } else { break }
        }
        if let d = Int(Folded(out.last!).text).map(String.init) ?? digits[RiskWords.spell(out.last!)] { add(d) }
        return out
    }
    /// The name without "the", "app", "button" and so on around it.
    func name(_ said: String) -> String {
        let n = names(said).filter { Int($0) == nil }, short = n.last ?? Language.unquote(said)
        // "Einen neuen Tab" is "neuen Tab": without the last word nothing is left to look for.
        guard n.count > 1, Self.whichOne.contains(Self.plain(short)) else { return short }
        let t = Folded(n[0])
        guard let r = Self.compiled[code]?.lead?.match(t, 0, t.length), r.end < t.length else { return n[0] }
        let rest = t.original(r.end, t.length)
        return rest.count > short.count ? rest : n[0]
    }

    /// The names a request may mean, in any language: "die Notizen-App" is Notizen.
    static func bare(_ said: String) -> [String] {
        let t = Folded(said).text
        return ordered.filter { $0.mayBe(t) }.flatMap { $0.names(said).dropFirst() }
    }

    /// "7" for "sieben".
    static func digit(_ said: String) -> String? {
        let n = RiskWords.spell(said)
        if let d = Int(Folded(said).text.trimmingCharacters(in: .whitespaces)) { return String(d) }
        for w in ordered { if let d = w.digits[n] { return d } }
        return nil
    }

    /// "Befehl Umschalt T" -> "cmd+shift+t", or nil when it isn't keys.
    func keyNames(_ said: String) -> String? {
        let t = Folded(said).text
        var rest = Substring(t), out: [String] = []
        let known = Self.compiled[code]?.keyNames ?? []
        func boundary(_ r: Substring) -> Bool { !spaced || r.first.map { !$0.isLetter && !$0.isNumber } ?? true }
        while true {
            rest = rest.drop { " +-・,".contains($0) }
            if rest.isEmpty { break }
            if let k = known.first(where: { rest.hasPrefix($0.said) && boundary(rest.dropFirst($0.said.count)) }) {
                if !k.key.isEmpty { out.append(k.key) }        // "Taste", "und": nothing to press
                rest = rest.dropFirst(k.said.count)
            } else if let c = rest.first, c.isASCII, boundary(rest.dropFirst()) || !(rest.dropFirst().first?.isASCII ?? false) {
                out.append(String(c)); rest = rest.dropFirst()
            } else { return nil }
        }
        let modifiers = out.contains { ["cmd", "ctrl", "opt", "shift"].contains($0) }
        // A bare "7" means a button named 7, not the 7 key.
        return (modifiers ? out.count > 1 : out.count == 1 && out[0].count > 1) ? out.joined(separator: "+") : nil
    }

    // MARK: sentences

    /// Whether one of a list's patterns stands in the text, in any language.
    static func any(_ list: (Compiled) -> Pattern?, in said: String) -> Bool {
        let t = Folded(said)
        return ordered.contains { w in w.mayBe(t.text) && compiled[w.code].flatMap(list)?.match(t, 0, t.length) != nil }
    }

    /// Whether a name is one of a list's, in any language.
    static func named(_ label: String, _ list: KeyPath<Words, [String]>) -> Bool { sets[list]?.contains(plain(label)) ?? false }
    /// `Policy.declinesConsent` in every language. The button is called exactly this ("cookies" may be in between: "Alle Cookies
    /// ablehnen"), and the yes beside it is in the same language.
    static func declinesConsent(_ label: String, choices: [String], words: String) -> Bool {
        let extra: Set<String> = ["cookie", "cookies", "optional", "additional", "nonessential", "non", "essential", "unnecessary"]
        // "Reject all #2" is the second button called that.
        func bare(_ s: String) -> String { plain(RiskWords.spell(s.replacingOccurrences(of: #" #\d+$"#, with: "", options: .regularExpression)).split(separator: " ").filter { !extra.contains(String($0)) }.joined(separator: " ")) }
        func sure(_ s: String) -> Bool { onlyConsent.contains(bare(s)) || near(cookies, RiskWords.spell(s)) }
        let no = bare(label), text = RiskWords.spell(words)
        func box(_ refuses: Bool, _ agrees: (String) -> Bool, _ about: [String]) -> Bool {
            guard refuses else { return false }
            let yes = choices.filter { agrees(bare($0)) }
            if yes.isEmpty { return false }
            let sures = (sure(label) ? 1 : 0) + (yes.contains(where: sure) ? 1 : 0), cookies = near(cookies, text)
            if sures == 2, cookies { return true }
            // Everything short of that could be an answer to somebody.
            if choices.contains(where: { maybe.contains(plain($0)) }) || near(somebody, text) || words.lowercased().range(of: clock, options: .regularExpression) != nil { return false }
            return sures == 2 ? near(about, text) : cookies && (sures == 1 || saysItUses(text))
        }
        return box(englishRefuse.contains(no), { y in englishAgree.contains { (y + " ").hasPrefix($0 + " ") } }, englishConsent)
            || all.contains { w in box(w.has(no, \.refuse), { w.has($0, \.agree) }, w.consent) }
    }
    /// Whether one of these stands in a text, as `RiskWords.spell` spells it: a whole word, or anywhere in Japanese, Korean and Chinese.
    /// A page with a few words of those keeps its accents, so both spellings are looked for.
    private static func near(_ list: some Collection<String>, _ text: String) -> Bool {
        let t = " " + text + " ", joined = RiskWords.isJoined(text)
        return list.contains { w in
            let s = RiskWords.spell(w)
            return RiskWords.isJoined(s) ? t.contains(s) : t.contains(" " + s + " ") || joined && (w == "cookie" ? t.contains(w) : t.contains(" " + Language.norm(w) + " "))
        }
    }
    /// "We use cookies", "usamos cookies", "Cookieを使用します": the two within a few words of each other.
    private static func saysItUses(_ text: String) -> Bool {
        func places(_ list: some Collection<String>) -> [Int] {
            list.flatMap { w -> [Int] in
                let s = RiskWords.spell(w)
                return text.ranges(of: s).filter { r in
                    RiskWords.isJoined(s) || (s == "cookie" && RiskWords.isJoined(text)) || ((r.lowerBound == text.startIndex || text[text.index(before: r.lowerBound)] == " ") && (r.upperBound == text.endIndex || text[r.upperBound] == " "))
                }.map { text.distance(from: text.startIndex, to: $0.lowerBound) }
            }
        }
        let used = places(uses)
        return !used.isEmpty && places(cookies).contains { c in used.contains { abs($0 - c) <= 70 } }
    }
    /// Whether a name has one of a list's words in it: a whole word, or anywhere in Japanese, Korean and Chinese.
    static func holds(_ label: String, _ list: KeyPath<Words, [String]>) -> Bool {
        guard let s = sets[list] else { return false }
        let l = RiskWords.spell(label), joined = RiskWords.isJoined(l)
        return s.contains { w in
            // "Cerca" is Search in Italian. "Cerca de ti", in Spanish, is "near you".
            if w == "cerca" { return l == w || (l.hasPrefix("cerca ") && !l.hasPrefix("cerca de")) }
            return joined ? l.contains(w) : !RiskWords.isJoined(w) && (" " + l + " ").contains(" " + w + " ")
        }
    }
    nonisolated(unsafe) private static let sets: [KeyPath<Words, [String]>: Set<String>] = {
        let lists: [KeyPath<Words, [String]>] = [\.wayOut, \.more, \.refuse, \.agree, \.consent, \.none, \.searchBox, \.addressBar]
        return Dictionary(uniqueKeysWithValues: lists.map { k in (k, Set(all.flatMap { $0[keyPath: k] }.map(plain))) })
    }()

    /// The phrases of one language's lists, as `plain` spells them.
    func has(_ phrase: String, _ list: KeyPath<Words, [String]>) -> Bool { Self.phrases[code]?[list]?.contains(phrase) ?? false }
    nonisolated(unsafe) private static let phrases: [String: [KeyPath<Words, [String]>: Set<String>]] = Dictionary(uniqueKeysWithValues: all.map { w in
        let lists: [KeyPath<Words, [String]>] = [\.refuse, \.agree, \.yes, \.no, \.stop, \.pause, \.resume, \.end, \.quiet, \.noise, \.alone]
        return (w.code, Dictionary(uniqueKeysWithValues: lists.map { k in (k, Set(w[keyPath: k].map(plain))) }))
    })

    /// "Stopp bitte" without the "bitte".
    func withoutPolite(_ said: String) -> String {
        let t = Folded(said)
        guard mayBe(t.text), let p = Self.compiled[code] else { return said }
        var from = 0, to = t.length
        while let r = p.please?.match(t, from, to), r.end > from, r.end < to { from = r.end }
        while let r = p.thanks?.match(t, from, to), r.start < to, r.start > from { to = r.start }
        return t.original(from, to)
    }

    /// The English name of a website LordMouse can search: "谷歌" is Google.
    static func site(_ said: String) -> String? { let n = plain(said); return sites.first { plain($0.key) == n }?.value }

    /// Folders, apps and websites by the names other languages have for them, to the English ones in `Finder_`.
    static let english: [String: String] = Dictionary((all.flatMap { Array($0.folders) } + Array(sites) + Array(apps) + Array(webNames)).map { (plain($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })

    /// "apple punkt com" -> "apple.com". Only when what comes out has no spaces, so "Punkt" in a sentence stays a word.
    static func dots(_ said: String) -> String {
        for w in all {
            for d in w.dot {
                let one = said.replacingOccurrences(of: #"\s*"# + d + #"\s*(?=[a-z0-9])"#, with: ".", options: .regularExpression)
                if one != said, one.range(of: #"^[a-z0-9.-]+$"#, options: .regularExpression) != nil, w.latin ? said.contains(" " + d + " ") : true { return one }
            }
        }
        return said
    }

    /// One spelling to compare phrases in: without accents and, in Japanese, Korean and Chinese, without spaces.
    static func plain(_ s: String) -> String {
        let n = RiskWords.spell(s)
        return RiskWords.isJoined(n) ? n.replacingOccurrences(of: " ", with: "") : n
    }
}

// MARK: - the patterns, ready to use

extension Words {
    /// The same letters in one spelling, with the way back to what was written: accents, capitals, "ß", wide letters, and the two ways of writing Hindi.
    struct Folded {
        let text: String, length: Int
        private let source: [Character]
        private let from: [Int]        // for every UTF-16 unit of `text`, which character it came from

        init(_ s: String) {
            source = Array(s)
            var t = "", map: [Int] = []
            for (i, c) in source.enumerated() { let f = Self.fold(c); t += f; map += Array(repeating: i, count: f.utf16.count) }
            text = t; from = map; length = map.count
        }
        func original(_ a: Int, _ b: Int) -> String { a < b ? String(source[from[a]...from[b - 1]]) : "" }

        static func fold(_ c: Character) -> String {
            switch c {
            case "’", "‘", "ʼ", "`": return "'"
            case "。", "।": return "."
            case "、": return ","
            case "\u{AD}", "¿", "¡": return ""
            default: break
            }
            if c.isASCII { return c.lowercased() }
            if let d = c.wholeNumberValue, c.unicodeScalars.count == 1, c.unicodeScalars.first!.properties.numericType == .decimal { return String(d) }   // "७", "７"
            let s = String(c).precomposedStringWithCompatibilityMapping.lowercased()
            if RiskWords.isJoined(s) { return s }
            var out = String.UnicodeScalarView()
            for u in s.decomposedStringWithCanonicalMapping.unicodeScalars {
                if (0x300...0x36F).contains(u.value) || u.value == 0x93C || u.value == 0x200C || u.value == 0x200D { continue }
                if u.value == 0xDF { out.append("s"); out.append("s"); continue }
                out.append(u.value == 0x901 ? "\u{902}" : u)
            }
            return String(out)
        }
    }

    struct Match {
        let start: Int, end: Int
        fileprivate let result: NSTextCheckingResult, text: Folded
        func group(_ n: String) -> String {
            let r = result.range(withName: n)
            return r.location == NSNotFound ? "" : Language.unquote(text.original(r.location, r.location + r.length))
        }
        private var spans: [NSRange] { ["x", "f"].map { result.range(withName: $0) }.filter { $0.location != NSNotFound } }
        var whole: String {
            let r = spans
            guard let a = r.map(\.location).min(), let b = r.map({ $0.location + $0.length }).max() else { return "" }
            return Language.unquote(text.original(a, b))
        }
        var endsWithX: Bool { let r = result.range(withName: "x"); return r.location != NSNotFound && r.location + r.length >= end }
    }

    struct Pattern {
        let re: NSRegularExpression
        init(_ p: String) { re = try! NSRegularExpression(pattern: p) }
        func match(_ t: Folded, _ from: Int, _ to: Int) -> Match? {
            guard to > from, let m = re.firstMatch(in: t.text, range: NSRange(location: from, length: to - from)) else { return nil }
            return Match(start: m.range.location, end: m.range.location + m.range.length, result: m, text: t)
        }
        func all(_ t: Folded) -> [Match] {
            re.matches(in: t.text, range: NSRange(location: 0, length: t.length)).map { Match(start: $0.range.location, end: $0.range.location + $0.range.length, result: $0, text: t) }
        }
    }

    struct Compiled {
        var say: [(Say, Pattern)] = []
        var please, thanks, then, asks, how, always, mine, off, lead, things: Pattern?
        var joins = Pattern("(?!)")
        var keyNames: [(said: String, key: String)] = []
    }

    /// Made once per language, the first time it's needed.
    private static let compiled: [String: Compiled] = Dictionary(uniqueKeysWithValues: all.map { ($0.code, $0.compile()) })

    /// "[die |das ]{x} öffnen" as a regular expression, in the folded spelling.
    func expression(_ p: String) -> String {
        var s = p.map { Folded.fold($0) }.joined()
        s = s.replacingOccurrences(of: #"\((?!\?)"#, with: "(?:", options: .regularExpression)
            .replacingOccurrences(of: "[", with: "(?:").replacingOccurrences(of: "]", with: ")?")
            .replacingOccurrences(of: " ", with: spaced ? #"\s+"# : #"\s*"#)
        let number = "[0-9]{1,2}|" + digits.keys.sorted { $0.count > $1.count }.joined(separator: "|")
        let site = Words.sites.keys.map(RiskWords.spell).sorted { $0.count > $1.count }.joined(separator: "|")
        for (k, v) in ["{x}": "(?<x>.+?)", "{f}": "(?<f>.+?)", "{n}": "(?<n>\(number))", "{s}": "(?<s>\(site))"] { s = s.replacingOccurrences(of: k, with: v) }
        return s
    }

    private func compile() -> Compiled {
        var c = Compiled()
        func one(_ list: [String], _ before: String = "", _ after: String = "") -> Pattern? {
            list.isEmpty ? nil : Pattern(before + "(?:" + list.map(expression).joined(separator: "|") + ")" + after)
        }
        for s in Say.allCases { for p in say[s] ?? [] { c.say.append((s, Pattern("^(?:" + expression(p) + ")[ .!]*$"))) } }
        let edge = spaced ? #"(?=[\s,.!?]|$)[\s,]*"# : #"[\s,]*"#
        c.please = one(please, "^", edge)
        c.thanks = one(thanks, spaced ? #"[\s,]+"# : #"[\s,]*"#, #"[\s.!?]*$"#)
        c.lead = one(lead, "^", spaced ? #"(?:\s+|(?<='))"# : #"\s*"#)
        c.things = one(things, spaced ? #"[\s-]+"# : #"\s*"#, "$")
        // Whole words where there are spaces between them.
        let a = spaced ? #"(?<![\p{L}\p{M}\p{N}])"# : "", b = spaced ? #"(?![\p{L}\p{M}\p{N}])"# : ""
        c.asks = one(asks, a, b); c.how = one(how, a, b); c.always = one(always, a, b); c.mine = one(mine, a, b); c.off = one(off, a, b); c.then = one(then, a, b)
        let link = (then + and).map(expression).sorted { $0.count > $1.count }.joined(separator: "|")
        c.joins = Pattern(joins ?? #"\s*[,.;]\s*(?:(?:\#(link))\s+)*|\s+(?:(?:\#(link))\s+)+"#)
        c.keyNames = keys.map { (Folded($0.key).text, $0.value) }.sorted { $0.0.count > $1.0.count }
        return c
    }

    /// The person's words for 0 to 10, as digits.
    var digits: [String: String] { Self.digitWords[code]! }
    private static let digitWords: [String: [String: String]] = Dictionary(uniqueKeysWithValues: all.map { w in
        (w.code, Dictionary(w.numbers.enumerated().flatMap { i, n in n.split(separator: "|").map { (RiskWords.spell(String($0)), String(i)) } }, uniquingKeysWith: { a, _ in a }))
    })
    var latin: Bool { !["ja", "ko", "zh", "hi"].contains(code) }
}
