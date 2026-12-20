import AppKit
import Vision

/// Reads the words in a picture of a window with Apple's text recognition, on this Mac: for games, drawings, remote desktops
/// and other apps that don't name what is in their window. It gets its pictures from `Eyes`, keeps none, and sends nothing.
/// A word it read is only a place on screen with a guess at what is written there, so a click on one asks first.
public enum Sight {
    struct Word: Equatable, Sendable {
        var text: String
        /// Other ways it may be read.
        var others: [String] = []
        /// False when it may well say something else.
        var sure = true
        /// Where it is on screen, in points.
        var frame: CGRect
        /// The longer text it is only a part of.
        var whole: String?
        var script = Script.latin
    }

    // MARK: languages

    /// Text recognition reads one kind of writing well at a time: the one of the first language it is given.
    enum Script: CaseIterable, Sendable {
        case latin, hindi, korean, japanese, han, cyrillic, greek, arabic, hebrew, thai, other

        /// `own`: the person's languages, which come first. `there`: what this version of macOS reads.
        func languages(_ own: [String], _ there: Set<String> = Sight.supported) -> [String] {
            let own = own.map(Sight.base), more = there.filter { Script.of($0) == self }.sorted().map { (Sight.base($0), $0) }
            func order(_ all: [(String, String)]) -> [String] {
                let mine = own.compactMap { o in all.first { $0.0 == o }?.1 }
                return mine + all.map(\.1).filter { !mine.contains($0) }
            }
            switch self {
            case .latin:
                let all = order([("en", "en-US"), ("de", "de-DE"), ("fr", "fr-FR"), ("es", "es-ES"), ("it", "it-IT"), ("pt", "pt-BR"), ("nl", "nl-NL")]), known = Set(all.map(Sight.base))
                // Polish, Turkish, Vietnamese and so on, for those who use them. Last, as macOS is surer of its reading that way.
                return all + more.filter { own.contains($0.0) && !known.contains($0.0) }.map(\.1)
            case .hindi: return ["hi-IN", "en-US"]
            case .korean: return ["ko-KR", "en-US"]
            // Kana are lost when Chinese comes first, and some Chinese signs when Japanese does.
            case .japanese: return ["ja-JP", "zh-Hans", "zh-Hant", "en-US"]
            case .han: return order([("zh", "zh-Hans"), ("ja", "ja-JP")]) + ["zh-Hant", "en-US"]
            default: return order(more) + ["en-US"]
            }
        }
        /// Older versions of macOS read fewer languages.
        var works: Bool { works(Sight.supported) }
        func works(_ there: Set<String>) -> Bool { self != .other && there.contains { Script.of($0) == self } }

        /// The kinds of writing in a text, in the order they come.
        static func inside(_ s: String) -> [Script] {
            var out: [Script] = []
            for u in s.unicodeScalars {
                if let one = Script.of(u), !out.contains(one) { out.append(one) }
            }
            return out
        }
    }

    static let supported: Set<String> = {
        let r = VNRecognizeTextRequest()
        r.recognitionLevel = .accurate
        return Set((try? r.supportedRecognitionLanguages()) ?? [])
    }()

    /// What to try, one after another: the writing of the request, then that of the person's languages. "New Game दबाओ" is about
    /// an English name, so Latin is always among them.
    static func scripts(for request: String) -> [Script] {
        var out: [Script] = []
        let said = Script.inside(request)
        // Kana say that the signs beside them are Japanese too.
        for s in said.filter({ $0 == .japanese }) + said.filter({ $0 != .latin }) + said + Words.codes.map({ Script.of($0) }) + [.latin] where !out.contains(s) { out.append(s) }
        // For somebody who uses Japanese and no Chinese the two are the same reading.
        if out.contains(.japanese), Script.han.languages(Words.codes).first == "ja-JP" { out.removeAll { $0 == .han } }
        return out.filter(\.works)
    }

    // MARK: reading

    struct Failed: Telling { var said: Said { Said("macOS couldn't read the words in the picture. Try again in a moment.") } }

    /// One at a time: macOS fails when several start before its models are ready.
    static let queue = DispatchQueue(label: "app.lordmouse.sight", qos: .userInitiated)

    /// The words in a picture, or in one part of it. `part` is in screen points.
    static func read(_ look: Eyes.Look, _ script: Script, part: CGRect? = nil) async throws -> [Word] {
        let once = Once<[Word]>(), languages = script.languages(Words.codes).filter(supported.contains)
        // The first reading by a new version of LordMouse can take most of a minute, and can't be interrupted. Stop doesn't wait for it.
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { k in
                once.begin(k)
                queue.async { if !once.isOver { once.end(Result { try words(look, script, languages, part) }) } }
            }
        } onCancel: { once.end(.failure(CancellationError())) }
    }

    /// Answers once, whoever comes first.
    private final class Once<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var waiting: CheckedContinuation<T, any Error>?, result: Result<T, any Error>?
        var isOver: Bool { lock.withLock { result != nil } }
        func begin(_ k: CheckedContinuation<T, any Error>) {
            if let r = lock.withLock({ () -> Result<T, any Error>? in if result == nil { waiting = k }; return result }) { k.resume(with: r) }
        }
        func end(_ r: Result<T, any Error>) {
            let k = lock.withLock { () -> CheckedContinuation<T, any Error>? in if result != nil { return nil }; result = r; defer { waiting = nil }; return waiting }
            k?.resume(with: r)
        }
    }

    private static func words(_ look: Eyes.Look, _ script: Script, _ languages: [String], _ part: CGRect?) throws -> [Word] {
        let image = look.image, whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard look.frame.width > 0, look.frame.height > 0 else { return [] }
        let sx = whole.width / look.frame.width, sy = whole.height / look.frame.height
        var area = whole
        if let p = part { area = CGRect(x: (p.minX - look.frame.minX) * sx, y: (p.minY - look.frame.minY) * sy, width: p.width * sx, height: p.height * sy).integral.intersection(whole) }
        guard !area.isNull, area.width >= 8, area.height >= 8 else { return [] }
        var found: [(word: Word, cut: Bool)] = []
        for piece in parts(area) {
            guard let cut = image.cropping(to: piece) else { continue }
            for w in try lines(cut, script, languages) {
                let r = w.frame.offsetBy(dx: piece.minX, dy: piece.minY)
                // Where a part ends but the picture goes on, a word may be cut in two.
                let edge = (r.minX - piece.minX < 6 && piece.minX > area.minX) || (piece.maxX - r.maxX < 6 && piece.maxX < area.maxX)
                    || (r.minY - piece.minY < 4 && piece.minY > area.minY) || (piece.maxY - r.maxY < 4 && piece.maxY < area.maxY)
                var w = w
                w.frame = CGRect(x: look.frame.minX + r.minX / sx, y: look.frame.minY + r.minY / sy, width: r.width / sx, height: r.height / sy)
                found.append((w, edge))
            }
        }
        // The parts overlap, so what lies there is read twice. The one that isn't cut off counts.
        var out: [Word] = []
        for f in found.sorted(by: { !$0.cut && $1.cut }) where !out.contains(where: { covers($0.frame, f.word.frame) > 0.5 }) { out.append(f.word) }
        return inOrder(out)
    }

    /// Small text gets lost in a big picture, so it is read in parts. They overlap by more than most words are long.
    static func parts(_ a: CGRect) -> [CGRect] {
        func starts(_ from: CGFloat, _ length: CGFloat, _ most: CGFloat, _ overlap: CGFloat) -> [CGFloat] {
            if length <= most { return [from] }
            let n = Int(((length - overlap) / (most - overlap)).rounded(.up))
            return (0..<n).map { (from + (length - most) * CGFloat($0) / CGFloat(n - 1)).rounded(.down) }
        }
        let w = min(a.width, 1600), h = min(a.height, 1000)
        return starts(a.minY, a.height, 1000, 120).flatMap { y in starts(a.minX, a.width, 1600, 240).map { x in CGRect(x: x, y: y, width: w, height: h) } }
    }

    /// How much of the smaller one the two share.
    private static func covers(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let both = a.intersection(b)
        return both.isNull ? 0 : both.width * both.height / max(1, min(a.width * a.height, b.width * b.height))
    }

    /// Line by line, as a person reads.
    private static func inOrder(_ words: [Word]) -> [Word] {
        words.sorted { let a = ($0.frame.midY / 12).rounded(), b = ($1.frame.midY / 12).rounded(); return a == b ? $0.frame.minX < $1.frame.minX : a < b }
    }

    /// What is written in one part, with places in its own pixels from the top left.
    private static func lines(_ picture: CGImage, _ script: Script, _ languages: [String]) throws -> [Word] {
        func recognized(_ image: CGImage) throws -> [VNRecognizedTextObservation] {
            let r = VNRecognizeTextRequest()
            r.recognitionLevel = .accurate
            r.usesLanguageCorrection = false          // names on buttons aren't sentences
            r.recognitionLanguages = languages
            do { try VNImageRequestHandler(cgImage: image).perform([r]) }
            catch {
                Thread.sleep(forTimeInterval: 0.5)
                do { try VNImageRequestHandler(cgImage: image).perform([r]) } catch { throw Failed() }
            }
            return r.results ?? []
        }
        func upsideDown(_ o: VNRecognizedTextObservation) -> Bool { o.topLeft.x > o.topRight.x }
        var image = picture, found = try recognized(image)
        // About 3 in 100 pictures are taken for upside down, and then nearly every word in them is lost. Text that is clearly upright settles it.
        if found.count(where: upsideDown) * 2 > found.count, let p = upright(picture, script) {
            let before = found.count
            image = p; found = try recognized(p)
            // The two lines are in there too. Fewer words than before: the text really is upside down, and this only made something up.
            if found.count(where: { !upsideDown($0) }) < before + 2 { return [] }
        }
        let ink = Ink(image), w = image.width, h = image.height, above = CGFloat(h - picture.height) / 2, inside = CGRect(x: 0, y: above, width: CGFloat(picture.width), height: CGFloat(picture.height))
        var out: [Word] = []
        for o in found where !upsideDown(o) {
            let ways = o.topCandidates(3)
            guard let best = ways.first else { continue }
            let b = VNImageRectForNormalizedRect(o.boundingBox, w, h), box = CGRect(x: b.minX, y: CGFloat(h) - b.maxY, width: b.width, height: b.height)
            if !inside.contains(CGPoint(x: box.midX, y: box.midY)) { continue }
            let pieces = split(best, box, ink, width: CGFloat(w), script), sure = best.confidence >= 0.5
            for (text, frame) in pieces where text.contains(where: { $0.isLetter || $0.isNumber }) {
                let others = pieces.count > 1 ? [] : ways.dropFirst().map { plainLetters($0.string, script) }.filter { $0 != text }
                out.append(Word(text: text, others: others, sure: sure && Script.inside(text).allSatisfy(\.hasRules), frame: frame.offsetBy(dx: 0, dy: -above), script: script))
            }
        }
        return out
    }

    /// The picture with a line of large text above and below it.
    private static func upright(_ picture: CGImage, _ script: Script) -> CGImage? {
        let text = switch script {
        case .latin, .other: "The quick brown fox jumps over the lazy dog, page 12"
        case .hindi: "यह वाक्य सीधा लिखा है और बाएँ से दाएँ पढ़ा जाता है"
        case .korean: "이 문장은 바로 서 있으며 왼쪽에서 오른쪽으로 읽습니다"
        case .han, .japanese: "これは正しい向きの文章です。左から右へ読みます"
        case .cyrillic: "Этот текст написан прямо и читается слева направо"
        case .greek: "Αυτό το κείμενο είναι όρθιο και διαβάζεται κανονικά"
        case .arabic: "هذا النص مكتوب بشكل صحيح ويقرأ من اليمين إلى اليسار"
        case .hebrew: "הטקסט הזה כתוב ישר ונקרא מימין לשמאל"
        case .thai: "ข้อความนี้เขียนตั้งตรงและอ่านจากซ้ายไปขวา"
        }
        let edge = 120, w = max(picture.width, 1200), h = picture.height + 2 * edge
        guard let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.draw(picture, in: CGRect(x: 0, y: edge, width: picture.width, height: picture.height))
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 44), .foregroundColor: NSColor.black]))
        for y in [h - 85, 35] { c.textPosition = CGPoint(x: 30, y: y); CTLineDraw(line, c) }
        return c.makeImage()
    }

    /// Buttons side by side come back as one line: "New Game Load Game Quit". It is split where nothing is drawn for longer than between two words.
    private static func split(_ t: VNRecognizedText, _ box: CGRect, _ ink: Ink?, width: CGFloat, _ script: Script) -> [(String, CGRect)] {
        let s = t.string, gaps = ink?.gaps(box) ?? []
        if gaps.isEmpty { return [(plainLetters(s, script), box)] }
        func place(_ i: String.Index) -> CGRect? {
            guard !s[i].isWhitespace, let b = try? t.boundingBox(for: i..<s.index(after: i))?.boundingBox, b.width > 0 else { return nil }
            return CGRect(x: b.minX * width, y: 0, width: b.width * width, height: 1)
        }
        // Between which two characters it may be split, and where that is.
        var cuts: [(at: String.Index, x: CGFloat)] = [], last: CGRect?
        let joined = isJoined(s)
        if Script.inside(s).contains(where: \.rightToLeft) { return backwards(s, box, gaps, place).map { (plainLetters($0.0, script), $0.1) } }
        for i in s.indices {
            guard let p = place(i) else { continue }
            if i > s.startIndex, let l = last, joined || s[s.index(before: i)].isWhitespace { cuts.append((i, joined ? p.minX : (l.maxX + p.minX) / 2)) }
            last = p
        }
        var out: [(String, CGRect)] = [], from = s.startIndex, x = box.minX
        for g in gaps {
            func away(_ c: CGFloat) -> CGFloat { max(g.lowerBound - c, c - g.upperBound, 0) }
            guard let c = cuts.filter({ $0.at > from }).min(by: { away($0.x) < away($1.x) }), away(c.x) <= box.height else { continue }
            out.append((String(s[from..<c.at]), CGRect(x: x, y: box.minY, width: g.lowerBound - x, height: box.height)))
            from = c.at; x = g.upperBound
        }
        out.append((String(s[from...]), CGRect(x: x, y: box.minY, width: box.maxX - x, height: box.height)))
        return out.map { (plainLetters($0.0, script), $0.1) }
    }
    /// The same for Arabic and Hebrew. The first word of the text is the one furthest to the right, and a number or an English name in it still
    /// runs to the right, so every word goes where it was seen.
    static func backwards(_ s: String, _ box: CGRect, _ gaps: [ClosedRange<CGFloat>], _ place: (String.Index) -> CGRect?) -> [(String, CGRect)] {
        let edges = [box.minX] + gaps.flatMap { [$0.lowerBound, $0.upperBound] } + [box.maxX]
        var parts = stride(from: 0, to: edges.count, by: 2).map { (text: "", x: edges[$0], end: edges[$0 + 1]) }
        for w in s.split(whereSeparator: \.isWhitespace) {
            let seen = w.indices.compactMap(place)
            // One word without a place, and none of them can be trusted.
            guard let a = seen.map(\.minX).min(), let b = seen.map(\.maxX).max() else { return [(s, box)] }
            func away(_ i: Int) -> CGFloat { abs((parts[i].x + parts[i].end) / 2 - (a + b) / 2) - (parts[i].end - parts[i].x) / 2 }
            let i = parts.indices.min { away($0) < away($1) }!
            parts[i].text += (parts[i].text.isEmpty ? "" : " ") + w
        }
        return parts.reversed().filter { !$0.text.isEmpty }.map { ($0.text, CGRect(x: $0.x, y: box.minY, width: $0.end - $0.x, height: box.height)) }
    }
    /// Written without spaces between words: Thai as well.
    private static func isJoined(_ s: String) -> Bool { RiskWords.isJoined(s) || Script.inside(s).contains(.thai) }

    /// How light or dark each pixel is.
    struct Ink {
        let width: Int, height: Int, pixels: [UInt8]
        init?(_ image: CGImage, width: Int? = nil, height: Int? = nil) {
            let w = width ?? image.width, h = height ?? image.height
            var p = [UInt8](repeating: 0, count: w * h)
            let ok = p.withUnsafeMutableBytes { b -> Bool in
                guard let c = CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
                c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
                return true
            }
            guard ok else { return nil }
            self.width = w; self.height = h; pixels = p
        }
        /// Stretches inside a line where nothing is drawn, wider than a space. The edge of a button is a straight line, so it counts as nothing.
        func gaps(_ box: CGRect) -> [ClosedRange<CGFloat>] {
            let top = max(0, Int(box.minY + box.height * 0.1)), end = min(height, Int(box.maxY - box.height * 0.1)), left = max(0, Int(box.minX)), right = min(width, Int(box.maxX))
            guard top < end, left < right else { return [] }
            var out: [ClosedRange<CGFloat>] = [], since: Int?, drawn = false
            for x in left..<right {
                var low = UInt8.max, high = UInt8.min
                for y in top..<end { let v = pixels[y * width + x]; low = min(low, v); high = max(high, v) }
                if high - low <= 16 { if drawn, since == nil { since = x } }
                else { if let s = since, CGFloat(x - s) > box.height * 0.6 { out.append(CGFloat(s)...CGFloat(x)) }; since = nil; drawn = true }
            }
            return out
        }
        /// Whether more changed than a blinking cursor.
        func differs(from o: Ink) -> Bool {
            if width != o.width || height != o.height { return true }
            var n = 0
            for i in pixels.indices where abs(Int(pixels[i]) - Int(o.pixels[i])) > 24 { n += 1; if n > 40 { return true } }
            return false
        }
    }

    /// Reading Latin text sometimes gives Cyrillic or Greek letters that look the same. "Рау" would get past the rules for "Pay".
    /// Only in a word made of nothing else: "Рай" is Russian, and stays. Where Russian or Greek is what is read, they are what they look like.
    static func plainLetters(_ s: String, _ script: Script = .latin) -> String {
        let t = s.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        if script == .cyrillic || script == .greek { return t }
        return t.split(separator: " ", omittingEmptySubsequences: false).map { w in
            w.allSatisfy { c in alike[c] != nil || c.unicodeScalars.allSatisfy { Script.of($0) ?? .latin == .latin } } ? latinLetters(String(w)) : String(w)
        }.joined(separator: " ")
    }
    /// Every look-alike as the Latin letter. For the rules, which get this reading as well.
    static func latinLetters(_ s: String) -> String { String(s.map { alike[$0] ?? $0 }) }
    private static let alike: [Character: Character] = Dictionary(zip("АВЕЅІЈКМНОРСТУХаеѕіјорсухԁԛԝһΑΒΕΖΗΙΚΜΝΟΡΤΥΧαικνορυχ", "ABESIJKMHOPCTYXaesijopcyxdqwhABEZHIKMNOPTYXaikvopux"), uniquingKeysWith: { a, _ in a })

    // MARK: finding a word

    /// Everything that is written exactly as the request names it: whole texts first, then other ways to read one, then a part of one.
    static func find(_ request: String, in words: [Word]) -> [Word] {
        func hits(_ ways: [Word]) -> [Word] {
            var known = Set<String>(), names: [Control] = []
            for w in ways { let p = Words.plain(w.text); if !p.isEmpty, known.insert(p).inserted { names.append(Control(role: "Word", label: w.text)) } }
            guard let c = Language.exact(request, in: names).map({ Words.plain($0.label) }) else { return [] }
            return ways.filter { Words.plain($0.text) == c }
        }
        if case let h = hits(words), !h.isEmpty { return h }
        let others = words.flatMap { w in w.others.map { o in Word(text: o, others: [w.text] + w.others.filter { $0 != o }, sure: false, frame: w.frame, whole: w.whole, script: w.script) } }
        if case let h = hits(others), !h.isEmpty { return h }
        return hits(words.flatMap { pieces(of: $0, in: request) })
    }

    /// The parts of a text that the request has in it: "Load Game" in "New Game Load Game".
    private static func pieces(of w: Word, in request: String) -> [Word] {
        let joined = isJoined(w.text), said = joined ? Words.plain(request) : " " + Words.plain(request) + " ", s = w.text
        var ends: [(Range<String.Index>)] = []
        if joined { for i in s.indices { ends.append(i..<s.index(after: i)) } }
        else { s.enumerateSubstrings(in: s.startIndex..., options: .byWords) { _, r, _, _ in ends.append(r) } }
        guard ends.count > 1, ends.count <= 200 else { return [] }
        // Arabic and Hebrew start at the right. With numbers or English names among them, where a word lies can't be told from the text.
        let back = Script.inside(s).contains(where: \.rightToLeft)
        if back, s.contains(where: \.isNumber) || Script.inside(s).contains(where: { !$0.rightToLeft }) { return [] }
        let all = width(s)
        var out: [Word] = []
        for i in ends.indices { for j in i..<min(ends.count, i + (joined ? 20 : 6)) where j - i + 1 < ends.count && (!joined || j > i) {
            let r = ends[i].lowerBound..<ends[j].upperBound, p = Words.plain(String(s[r]))
            guard !p.isEmpty, said.contains(joined ? p : " " + p + " ") else { if joined { break } else { continue } }
            // Letters differ in width, so its place in the text is measured with a common font.
            let x = width(String(s[..<r.lowerBound])) / all, part = width(String(s[r])) / all
            out.append(Word(text: String(s[r]), sure: w.sure, frame: CGRect(x: w.frame.minX + w.frame.width * (back ? max(0, 1 - x - part) : x), y: w.frame.minY, width: w.frame.width * part, height: w.frame.height), whole: s, script: w.script))
        } }
        return out
    }
    private static func width(_ s: String) -> CGFloat {
        max(0.01, CTLineGetTypographicBounds(CTLineCreateWithAttributedString(NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: 14)])), nil, nil, nil))
    }

    /// Several readings of one picture as one list. Where two say something else about the same place, the surer one counts.
    static func merged(_ readings: [[Word]]) -> [Word] {
        var out: [Word] = []
        for w in readings.joined() {
            if let i = out.firstIndex(where: { covers($0.frame, w.frame) > 0.5 }) { if w.sure, !out[i].sure { out[i] = w } } else { out.append(w) }
        }
        return inOrder(out)
    }

    // MARK: as things to press

    static func control(_ w: Word, window: CGRect) -> Control {
        var c = Control(role: "Word", label: Screen.tidy(w.text), frame: w.frame)
        c.seen = .init(text: w.text, others: w.others, sure: w.sure, whole: w.whole, script: w.script, window: window)
        return c
    }

    /// Whether the app names next to nothing in its window: a game, a drawing, a remote desktop, a page that is one big canvas.
    /// Measured by how much of the window has something with a name in it.
    static func isBlank(_ controls: [Control], window: CGRect) -> Bool {
        let named = controls.filter { $0.visible && !$0.isMenu && !$0.frame.isEmpty && !$0.label.isEmpty && !$0.label.hasPrefix(Screen.noName) && $0.label != Screen.redButton }
        guard window.width > 1, window.height > 1 else { return named.isEmpty }
        let n = 12, w = window.width / CGFloat(n), h = window.height / CGFloat(n)
        var full = Set<Int>()
        for c in named {
            let r = c.frame.intersection(window)
            // One name for nearly the whole window says nothing about what is in it, unless it is a box to write in.
            if r.isNull || r.isEmpty || (!c.isField && r.width * r.height > window.width * window.height * 0.5) { continue }
            for y in Int((r.minY - window.minY) / h)...min(n - 1, Int((r.maxY - window.minY) / h)) { for x in Int((r.minX - window.minX) / w)...min(n - 1, Int((r.maxX - window.minX) / w)) { full.insert(y * n + x) } }
        }
        return Double(full.count) < Double(n * n) * 0.25
    }

    /// Everything readable in the window that isn't on something the app names, for an AI to pick from.
    static func words(_ look: Eyes.Look, for request: String, besides named: [Control]) async -> [Control] {
        var all: [[Word]] = []
        for s in scripts(for: request) { if let w = try? await read(look, s) { all.append(w) } }
        let area = look.frame.width * look.frame.height * 0.35
        let taken = named.filter { $0.visible && !$0.isMenu && !$0.frame.isEmpty && $0.frame.width * $0.frame.height < area }.map(\.frame)
        return Screen.nameOnce(merged(all).filter { w in !taken.contains { $0.contains(CGPoint(x: w.frame.midX, y: w.frame.midY)) } }.map { control($0, window: look.frame) })
    }

    // MARK: getting ready

    /// macOS prepares its models the first time a new version of LordMouse reads something, which takes up to a minute.
    /// Done ahead of time while the person has pictures turned on, so their first request doesn't wait for it.
    public static func getReady() {
        Task.detached(priority: .utility) {
            guard let p = blank() else { return }
            for s in scripts(for: "") { _ = try? await read(p, s) }
        }
    }
    /// Reads a picture from a file, for `lordmouse-cli --picture`. The places are in the picture's own pixels divided by `scale`.
    public static func tryOut(_ picture: CGImage, scale: CGFloat, for request: String) async throws -> (read: [Control], found: [Control]) {
        let look = Eyes.Look(image: picture, frame: CGRect(x: 0, y: 0, width: CGFloat(picture.width) / scale, height: CGFloat(picture.height) / scale))
        var all: [[Word]] = []
        for s in scripts(for: request) {
            all.append(try await read(look, s))
            if case let hits = find(request, in: all.last!), !hits.isEmpty { return (merged(all).map { control($0, window: look.frame) }, hits.map { control($0, window: look.frame) }) }
        }
        return (merged(all).map { control($0, window: look.frame) }, [])
    }
    /// A small picture with a word in it. Not of the screen.
    private static func blank() -> Eyes.Look? {
        guard let c = CGContext(data: nil, width: 200, height: 60, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: 200, height: 60))
        c.textPosition = CGPoint(x: 20, y: 20)
        CTLineDraw(CTLineCreateWithAttributedString(NSAttributedString(string: "LordMouse", attributes: [.font: NSFont.systemFont(ofSize: 24)])), c)
        return c.makeImage().map { Eyes.Look(image: $0, frame: CGRect(x: 0, y: 0, width: 200, height: 60)) }
    }
}

extension Control {
    /// How a word in a picture was read, and where the window was then.
    struct Seen: Sendable {
        var text: String, others: [String] = [], sure = true
        var whole: String?
        var script = Sight.Script.latin
        var window = CGRect.zero
    }
    /// Every way this word may be read, and the text it is part of, for the rules: "Save" may be the end of "Don't Save".
    /// Nil for what the app names itself.
    var readings: [Control]? {
        seen.map { s in
            let ways = [s.text] + s.others + [s.whole].compactMap { $0 }
            // "Рау" in a Russian window may be "Pay" after all.
            return (ways + ways.map(Sight.latinLetters).filter { !ways.contains($0) }).map { Control(role: "Button", label: $0) }
        }
    }
}

// MARK: - clicking a word

extension Sight {
    enum Now { case same(Control), other(Control), gone }

    /// The same spot, read once more: a question may have waited for minutes, and a game goes on meanwhile.
    static func again(_ c: Control, in look: Eyes.Look) async -> Now {
        guard let seen = c.seen, abs(seen.window.width - look.frame.width) < 2, abs(seen.window.height - look.frame.height) < 2 else { return .gone }
        // The window may have been moved.
        let at = c.frame.offsetBy(dx: look.frame.minX - seen.window.minX, dy: look.frame.minY - seen.window.minY), name = Words.plain(seen.text)
        func still(_ words: [Word]) -> Word? {
            words.flatMap { w in [w] + (seen.whole == nil ? [] : pieces(of: w, in: seen.text)) }
                .first { w in at.insetBy(dx: -8, dy: -8).contains(CGPoint(x: w.frame.midX, y: w.frame.midY)) && ([w.text] + w.others).contains { Words.plain($0) == name } }
        }
        func same(_ w: Word) -> Now {
            var now = c
            now.seen?.window = look.frame
            return .same(now.moved(to: w.frame))
        }
        let close = at.insetBy(dx: -6, dy: -8)
        if let w = (try? await read(look, seen.script, part: close)).flatMap(still) { return same(w) }
        // Not on its own, so with all that is beside it: a longer name that stands there now has to be read whole.
        let row = CGRect(x: look.frame.minX, y: at.minY - 16, width: look.frame.width, height: at.height + 32)
        guard let words = try? await read(look, seen.script, part: row) else { return .gone }
        if let w = still(words) { return same(w) }
        return words.first { $0.frame.intersects(at.insetBy(dx: 2, dy: 2)) }.map { .other(control($0, window: look.frame)) } ?? .gone
    }

    /// What the app itself calls the thing at a point. Then that name counts, not the word in the picture. Not a box to write in,
    /// and not something that holds most of the window: its name says nothing about this spot.
    static func named(_ there: Control?, window: CGRect) -> Control? {
        guard let there, !there.isField, let c = Agent.nameAt(there) == there.label ? there : there.ref.flatMap({ Screen.namedAncestor(of: $0) }), !c.isField, c.role != "WebArea",
              !c.label.isEmpty, c.frame.width * c.frame.height < window.width * window.height * 0.35 else { return nil }
        return c
    }

    /// Clicks a word that was read in a picture. Throws `Renamed` when something else stands there now, so the rules start again with that.
    /// `there` and `tap`: tests put their own here.
    static func click(_ word: Control, how: String, pid: pid_t, there: (CGPoint, pid_t) -> (front: Control?, own: Control?) = { (Screen.control(at: $0), Screen.control(at: $0, in: $1)) },
                      tap: (CGPoint, Hands.Button, Int) async -> Void = { await Hands.tap(at: $0, button: $1, count: $2) }) async throws -> Outcome {
        try await Behind.inFront(pid, Step.click(word.named, right: how == "right", count: how == "double" ? 2 : 1), word.frame, keeps: how == "right") { try await clicking(word, how: how, pid: pid, there: there, tap: tap) }
    }
    private static func clicking(_ word: Control, how: String, pid: pid_t, there: (CGPoint, pid_t) -> (front: Control?, own: Control?), tap: (CGPoint, Hands.Button, Int) async -> Void) async throws -> Outcome {
        try? await Task.sleep(for: .milliseconds(120))
        guard let look = await Eyes.look(pid) else { return .failed(Policy.refusal(pid) ?? Eyes.withheld(pid) ?? Said("I couldn't take a picture of that window.")) }
        let c: Control
        switch await again(word, in: look) {
        case .same(let now): c = now
        case .other(let now): throw Hands.Renamed(now: now)
        case .gone: return Task.isCancelled ? .stopped : .failed("\(word.named) isn't on screen any more.")
        }
        let p = CGPoint(x: c.frame.midX, y: c.frame.midY), (front, own) = there(p, pid)
        if let owner = front?.ref.flatMap(Screen.owner(of:)), owner != pid, NSRunningApplication(processIdentifier: owner)?.activationPolicy == .regular {
            return .failed("Another app's window is in front of \(c.named), so I didn't click.")
        }
        if own?.secure == true { return .failed("That's a password field. Please type it yourself.") }
        if let n = named(own, window: look.frame), Words.plain(n.label) != Words.plain(c.label) { throw Hands.Renamed(now: n) }

        // The app doesn't say what changed either, so two pictures are compared.
        let still = await Still.now(pid, after: look)
        if Task.isCancelled { return .stopped }
        let mark = Screen.fingerprint(pid), button = how == "right" ? Hands.Button.right : .left, count = how == "double" ? 2 : 1
        await tap(p, button, count)
        if await came(pid, mark, still) { return Hands.clicked(Said(name: c.named), button, count) }
        return still.moves ? .nothingChanged("I clicked \(c.named). This window moves by itself, so I can't tell whether that did anything.")
                           : .nothingChanged("I clicked \(c.named), but I didn't see anything change.")
    }

    /// How a window looked before a click or a drag, for an app that doesn't say itself what came of it.
    struct Still: Sendable {
        let before: Ink?
        /// It changed while nobody did anything, like a game or a clock, or no two pictures could be taken. Then a picture proves nothing.
        let moves: Bool

        private static func ink(_ l: Eyes.Look) -> Ink? { Ink(l.image, width: max(1, Int(l.frame.width)), height: max(1, Int(l.frame.height))) }
        /// `watching`: how long to look whether it moves by itself, in seconds. `after`: the first picture, when there is one already.
        static func now(_ pid: pid_t, after first: Eyes.Look, watching: Double = 0) async -> Still {
            let first = ink(first), end = Date().addingTimeInterval(watching)
            while true {
                let next = await Eyes.look(pid).flatMap(ink)
                let moves = first.flatMap { f in next.map { $0.differs(from: f) } } ?? true
                if moves || Date() >= end || Task.isCancelled { return Still(before: next, moves: moves) }
                try? await Task.sleep(for: .milliseconds(150))
            }
        }
        func changed(_ pid: pid_t) async -> Bool {
            guard !moves, let before, let now = await Eyes.look(pid).flatMap(Self.ink) else { return false }
            return now.differs(from: before)
        }
    }

    /// Before a click or a drag by position, where the app names next to nothing. Nil when no picture may be taken. It watches for longer than
    /// a second, so that a clock in the window counts as moving by itself.
    static func still(_ pid: pid_t) async -> Still? {
        guard let first = await Eyes.look(pid) else { return nil }
        return await Still.now(pid, after: first, watching: 1.1)
    }

    /// Whether anything came of a click or a drag: the app says so, or else the pictures show it. `mark`: its fingerprint from before.
    static func came(_ pid: pid_t, _ mark: Int, _ still: Still) async -> Bool {
        let app = NSRunningApplication(processIdentifier: pid), end = Date().addingTimeInterval(1.5)
        repeat {
            if app?.isTerminated == true || Screen.fingerprint(pid) != mark { return true }
            if await still.changed(pid) { return true }
            try? await Task.sleep(for: .milliseconds(100))
        } while Date() < end && !Task.isCancelled
        return false
    }

    /// Under a question about a word that was read in a picture.
    static func detail(_ c: Control) -> Said? {
        guard let s = c.seen else { return nil }
        let why = Behind.ringShowsWord
        return s.whole.map { w in Said("It's part of “\(w)”.").then(why) } ?? why
    }
}

extension Control {
    /// The same thing at another place.
    func moved(to f: CGRect) -> Control {
        var c = Control(ref: ref, role: role, label: label, value: value, frame: f, secure: secure, enabled: enabled, visible: visible)
        c.seen = seen
        return c
    }
}
