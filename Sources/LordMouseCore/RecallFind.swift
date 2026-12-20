import Foundation

/// Finding words in what was seen. The rows are locked, so they are opened one after the other and looked at here.
enum RecallFind {
    /// The words to look for, each the beginning of a word, and "quoted" ones as they stand.
    static func terms(_ query: String) -> [String] {
        // macOS turns "these" into “these” as they are typed, and every language has its own.
        query.components(separatedBy: CharacterSet(charactersIn: "\"“”„‟«»「」『』＂")).enumerated().flatMap { i, part -> [String] in
            let p = fold(part)
            if i % 2 == 1 { return p.isEmpty ? [] : [p] }
            return p.split(separator: " ").map(String.init).filter { w in w.count > 1 || isJoined(w) || w.contains(where: \.isNumber) }
        }
    }

    /// Lower case, no accents, one space between words.
    static func fold(_ s: String) -> String {
        var out = String.UnicodeScalarView(), space = true
        func add(_ u: Unicode.Scalar) { out.append(u); space = false }
        func gap() { if !space { out.append(" "); space = true } }
        if s.utf8.allSatisfy({ $0 < 128 }) {
            var b = [UInt8](); b.reserveCapacity(s.utf8.count)
            for c in s.utf8 {
                switch c {
                case 48...57, 97...122: b.append(c)
                case 65...90: b.append(c + 32)
                default: if let l = b.last, l != 32 { b.append(32) }
                }
            }
            if b.last == 32 { b.removeLast() }
            return String(decoding: b, as: UTF8.self)
        }
        let bare = String(String.UnicodeScalarView(s.decomposedStringWithCanonicalMapping.unicodeScalars.filter { !isAccent($0.value) })).precomposedStringWithCanonicalMapping.lowercased()
        for u in bare.unicodeScalars {
            switch u.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter, .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark: add(u)
            default: gap()
            }
        }
        if space, !out.isEmpty { out.removeLast() }
        return String(out)
    }
    /// Accents, and the vowel marks of Arabic and Hebrew, which are written or left out as one likes.
    private static func isAccent(_ v: UInt32) -> Bool {
        (0x300...0x36F).contains(v) || (0x591...0x5C7).contains(v) || v == 0x640 || (0x64B...0x65F).contains(v) || v == 0x670
    }

    /// Whether it is in a script written without spaces between words: Chinese, Japanese and Korean, Thai, Lao, Khmer and Burmese.
    static func isJoined(_ s: String) -> Bool {
        RiskWords.isJoined(s) || s.unicodeScalars.contains { (0xE00...0xEFF).contains($0.value) || (0x1000...0x109F).contains($0.value) || (0x1780...0x17FF).contains($0.value) }
    }

    /// Whether all of the terms are in what was seen.
    static func has(_ e: Seen, _ terms: [String]) -> Bool {
        if terms.isEmpty { return true }
        let hay = Array(" \(fold(e.text)) \(fold(e.title)) ".utf8)
        return hay.withUnsafeBufferPointer { h in
            terms.allSatisfy { t in
                let n = Array((isJoined(t) ? t : " " + t).utf8)
                return memmem(h.baseAddress!, h.count, n, n.count) != nil
            }
        }
    }

    /// Where the terms are in a text, in the order they stand there.
    static func ranges(_ terms: [String], in text: String) -> [Range<String.Index>] {
        guard !terms.isEmpty else { return [] }
        var chars: [Character] = [" "], at: [String.Index] = [text.startIndex]
        for i in text.indices {
            let c = text[i], f = c.isASCII ? (c.isLetter || c.isNumber ? c.lowercased() : "") : fold(String(c))
            if f.isEmpty { if chars.last != " " { chars.append(" "); at.append(i) } } else { for x in f { chars.append(x); at.append(i) } }
        }
        var out: [Range<String.Index>] = []
        for t in terms {
            let joined = isJoined(t), term = Array(joined ? t : " " + t)
            var i = 0
            while i + term.count <= chars.count {
                guard chars[i] == term[0], chars[i..<(i + term.count)].elementsEqual(term) else { i += 1; continue }
                // To the end of the word, where words have one.
                var end = i + term.count
                if !joined { while end < chars.count, chars[end] != " " { end += 1 } }
                out.append(at[joined ? i : i + 1]..<text.index(after: at[end - 1]))
                i = end
            }
        }
        out.sort { ($0.lowerBound, $0.upperBound) < ($1.lowerBound, $1.upperBound) }
        // "sol" and "solar" are both in "solar".
        return out.reduce(into: []) { a, r in if let l = a.last, r.lowerBound < l.upperBound { a[a.count - 1] = l.lowerBound..<max(l.upperBound, r.upperBound) } else { a.append(r) } }
    }

    /// The words around the first thing that was found, on one line, with what was found in «these».
    static func excerpt(_ text: String, _ terms: [String], most: Int = 200) -> String {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " "), found = ranges(terms, in: line)
        var from = line.startIndex
        if let f = found.first?.lowerBound {
            from = line.index(f, offsetBy: -40, limitedBy: line.startIndex) ?? line.startIndex
            // Not from the middle of a word.
            if from > line.startIndex, let s = line[from..<f].firstIndex(of: " ") { from = line.index(after: s) }
        }
        let to = line.index(from, offsetBy: most, limitedBy: line.endIndex) ?? line.endIndex
        var out = from > line.startIndex ? "… " : "", i = from
        for r in found where r.lowerBound >= from && r.upperBound <= to { out += line[i..<r.lowerBound] + "«" + line[r] + "»"; i = r.upperBound }
        return out + line[i..<to] + (to < line.endIndex ? "…" : "")
    }
}
