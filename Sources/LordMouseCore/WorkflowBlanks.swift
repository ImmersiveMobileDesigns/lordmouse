import Foundation

/// Blanks in a workflow's requests: "search for {client}" asks for the client each time, and "{city=Berlin}" is Berlin unless told otherwise.
extension Workflow {
    public struct Blank: Equatable, Identifiable, Sendable {
        public let name: String
        /// What it is when nobody says.
        public let usual: String?
        public var id: String { Workflow.key(name) }
        /// A blank can be a question itself: "{Which client?}".
        public var isQuestion: Bool { name.last.map { "?？".contains($0) } ?? false }
    }

    /// One spelling for a blank's name: "Client" and "client" are the same one.
    static func key(_ name: String) -> String { let k = Words.plain(name); return k.isEmpty ? name : k }

    // No quotes or colon in a name, so {"a": 1} stays the text it is.
    private static let pattern = try! NSRegularExpression(pattern: #"[{｛]([^{}｛｝=＝:"“”\n]{1,60})(?:[=＝]([^{}｛｝\n]{0,300}))?[}｝]"#)

    private static func found(in step: String) -> [(range: Range<String.Index>, blank: Blank)] {
        pattern.matches(in: step, range: NSRange(step.startIndex..., in: step)).compactMap { m in
            guard let all = Range(m.range, in: step), let n = Range(m.range(at: 1), in: step) else { return nil }
            let name = step[n].trimmingCharacters(in: .whitespaces), usual = Range(m.range(at: 2), in: step).map { tidy(String(step[$0])) } ?? ""
            guard name.contains(where: \.isLetter) else { return nil }
            return (all, Blank(name: name, usual: usual.isEmpty ? nil : usual))
        }
    }

    /// Every blank once, in the order they come. The usual answer may stand at any of its places.
    public var blanks: [Blank] {
        var out: [Blank] = []
        for b in steps.flatMap({ Self.found(in: $0).map(\.blank) }) {
            if let i = out.firstIndex(where: { $0.id == b.id }) { if out[i].usual == nil, b.usual != nil { out[i] = Blank(name: out[i].name, usual: b.usual) } } else { out.append(b) }
        }
        return out
    }

    /// The requests with their blanks filled. What is put in is never looked through for more blanks.
    func filled(_ values: [String: String]) -> [String] {
        let usual = Dictionary(blanks.compactMap { b in b.usual.map { (b.id, $0) } }, uniquingKeysWith: { a, _ in a })
        return steps.map { step in
            var out = "", from = step.startIndex
            for (r, b) in Self.found(in: step) {
                out += step[from..<r.lowerBound] + (values[b.id] ?? usual[b.id] ?? String(step[r]))
                from = r.upperBound
            }
            return out + step[from...]
        }
    }

    /// On one line, with nothing invisible in it. The two joiners stay: Hindi and emoji need them.
    static func tidy(_ s: String, limit: Int = 1000) -> String {
        let kept = s.unicodeScalars.compactMap { u -> Unicode.Scalar? in
            if u.properties.isWhitespace || [.lineSeparator, .paragraphSeparator].contains(u.properties.generalCategory) { return " " }
            if u.value == 0x200C || u.value == 0x200D { return u }
            return [.control, .format, .privateUse, .unassigned, .surrogate].contains(u.properties.generalCategory) ? nil : u
        }
        return String(String(String.UnicodeScalarView(kept)).split(separator: " ").joined(separator: " ").prefix(limit))
    }
}

extension Workflows {
    /// A workflow with what goes in its blanks.
    public struct Call: Equatable, Sendable {
        public let workflow: Workflow
        public private(set) var values: [String: String] = [:]
        public init(_ w: Workflow) { workflow = w }

        /// Blanks nobody filled, and that have no usual answer.
        public var missing: [Workflow.Blank] { workflow.blanks.filter { $0.usual == nil && values[$0.id] == nil } }
        public var steps: [String] { workflow.filled(values) }
        /// What was put in, to keep whole when a request is taken apart.
        public var whole: [String] { workflow.blanks.compactMap { values[$0.id] ?? $0.usual } }

        /// "client: Acme", a line for each one that was given.
        public var given: String { workflow.blanks.compactMap { b in values[b.id].map { "\(b.name): \($0)" } }.joined(separator: "\n") }
        /// Kept in History. `called` understands it again.
        public var request: String {
            let v = workflow.blanks.compactMap { b in values[b.id].map { "\(b.name): \($0)" } }
            return "Workflow: " + workflow.name + (v.isEmpty ? "" : " with " + v.joined(separator: ", "))
        }

        /// The answer to the question about the first one missing.
        public func answered(_ said: String) -> Call { missing.first.map { filling($0.name, said) } ?? self }
        /// One by its name. A name the workflow doesn't have changes nothing.
        public func filling(_ name: String, _ value: String) -> Call {
            var c = self
            let v = Workflow.tidy(Language.unquote(value)), k = Workflow.key(name)
            if !v.isEmpty, workflow.blanks.contains(where: { $0.id == k }) { c.values[k] = v }
            return c
        }

        /// From words after the name: "Acme", "client Acme and month March", "client=Acme, month=March", "Acme, March".
        public func filling(_ said: String) -> Call {
            let blanks = workflow.blanks, s = said.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !blanks.isEmpty, !s.isEmpty else { return self }
            var c = self
            let names = blanks.map(\.name).sorted { $0.count > $1.count }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
            let and = "and|und|y|et|e|en|और|と|및|그리고|和", is_ = #"\s*(?:[=＝:：]|は|是|은|는)\s*|\s+is\s+"#
            // At the start, after a comma or an "and", or with "=" or ":" behind it. Elsewhere the word is only a word: "take a note to Sam".
            let re = try! NSRegularExpression(pattern: #"(?:(?:^|\s*[,;、，]\s*(?:(?:\#(and))\s+)?|\s+(?:\#(and))\s+)(\#(names))(?:\#(is_)|\s+(?!of\b))|\s+(\#(names))\s*[=＝:：]\s*)"#, options: .caseInsensitive)
            let hits = re.matches(in: s, range: NSRange(s.startIndex..., in: s)).filter { blanks.count > 1 || $0.range.location == 0 }
            let loose = hits.first.flatMap { Range($0.range, in: s) }.map { String(s[..<$0.lowerBound]) } ?? s
            for (i, m) in hits.enumerated() {
                guard let n = Range(m.range(at: 1), in: s) ?? Range(m.range(at: 2), in: s), let r = Range(m.range, in: s) else { continue }
                let end = i + 1 < hits.count ? Range(hits[i + 1].range, in: s)!.lowerBound : s.endIndex
                c = c.filling(String(s[n]), String(s[r.upperBound..<end]))
            }
            let rest = loose.trimmingCharacters(in: .whitespaces)
            if rest.isEmpty { return c }
            let open = blanks.filter { c.values[$0.id] == nil }, must = open.filter { $0.usual == nil }
            guard let first = must.first ?? open.first else { return c }
            // "Acme, March": as many as there are blanks, so they go in order.
            let parts = Language.split(rest, #"\s*[,;、，]\s*(?:(?:\#(and))\s+)?|\s+(?:\#(and))\s+"#).filter { !$0.isEmpty }
            let into = parts.count == open.count ? open : parts.count == must.count ? must : []
            if open.count > 1, !into.isEmpty { for (b, v) in zip(into, parts) { c = c.filling(b.name, v) } } else { c = c.filling(first.name, rest) }
            return c
        }
    }

    /// The workflow a request names, with what it says for the blanks: "run client report for Acme", "Client report: Acme",
    /// "Starte Kundenbericht für Acme", "Acmeで顧客レポートを起動して".
    public static func called(_ request: String) -> Call? { called(request, among: all) }
    static func called(_ request: String, among all: [Workflow]) -> Call? {
        let mark = "Workflow: ", r = request.hasPrefix(mark) ? String(request.dropFirst(mark.count)) : request
        if let w = named(r, among: all) { return Call(w) }
        let said = Language.clean(r)
        for w in all.filter({ !$0.blanks.isEmpty }).sorted(by: { $0.name.count > $1.name.count }) {
            if let (before, after) = around(w.name, in: said), !after.isEmpty {
                let run = Language.norm(before), asks = !run.isEmpty
                if !asks || runs.contains(run + " ") {
                    // Without "run" in front it takes a word like "for": "Search" is also how "search results" begins.
                    let joins = #"^\s*(?:(?:workflow|routine|shortcut)\b)?\s*(?:[:：,]|(?:"# + (asks ? "on|in|to|" : "") + with + #")\b\s*:?)\s*(.+)$"#
                    if let g = Language.groups(after, joins) { return Call(w).filling(g[0]) }
                    if asks, after.first?.isWhitespace == true { return Call(w).filling(after) }
                }
            }
            // The other languages, where the name may also come last.
            guard let f = Words.find(r), f.say == .start, let (before, after) = around(w.name, in: f.x) else { continue }
            if before.isEmpty, !after.isEmpty {
                return Call(w).filling(after.replacingOccurrences(of: #"^\s*(?:[:：,、，]|(?:"# + with + #")\b|用|给|为|关于)\s*"#, with: "", options: [.regularExpression, .caseInsensitive]))
            }
            if after.isEmpty, !before.isEmpty {
                return Call(w).filling(before.replacingOccurrences(of: #"\s*(?:[:：,、，]|を使って|についての|について|用の|で|の|에 대한|(?:을|를) 위한|으로|로|용|의|के लिए|के साथ|से|के|की|का|的)\s*$"#, with: "", options: .regularExpression))
            }
        }
        return nil
    }
    static let with = "with|for|using|about|für|mit|über|para|con|sobre|pour|avec|sur|per|voor|met|over|com"

    /// What stands before and after a name, when it stands there as whole words.
    private static func around(_ name: String, in said: String) -> (String, String)? {
        guard let r = said.range(of: name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) else { return nil }
        func ends(_ a: Character?, _ b: Character?) -> Bool {
            guard let a, let b else { return true }
            return RiskWords.isJoined(String(a) + String(b)) || !(a.isLetter || a.isNumber) || !(b.isLetter || b.isNumber)
        }
        guard ends(said[..<r.lowerBound].last, said[r].first), ends(said[r].last, said[r.upperBound...].first) else { return nil }
        return (said[..<r.lowerBound].trimmingCharacters(in: .whitespaces), String(said[r.upperBound...]))
    }
}

// MARK: - giving one to somebody else

extension Workflows {
    /// A workflow as a file: its name and its requests. Not the schedule, and not when it last ran.
    private struct Shared: Codable { var lordmouse = "workflow", version = 1, name: String, steps: [String] }

    public struct Unreadable: LocalizedError, Telling { public let said: Said }

    public static func file(_ w: Workflow) throws -> Data {
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try e.encode(Shared(name: w.name, steps: w.steps))
    }
    /// From a file somebody made. Nothing is saved or run here: the person reads it first.
    public static func opened(_ data: Data) throws -> Workflow {
        guard data.count <= 200_000, let s = try? JSONDecoder().decode(Shared.self, from: data), s.lordmouse == "workflow" else { throw Unreadable(said: Said("That file isn't a LordMouse workflow.")) }
        guard s.version == 1 else { throw Unreadable(said: Said("That workflow was made with a newer LordMouse. Update LordMouse to open it.")) }
        let name = Workflow.tidy(s.name, limit: 80), steps = s.steps.map { Workflow.tidy($0) }.filter { !$0.isEmpty }
        guard !name.isEmpty, !steps.isEmpty else { throw Unreadable(said: Said("That workflow is empty.")) }
        guard steps.count <= 100 else { throw Unreadable(said: Said("That workflow is too long. A workflow file can hold 100 requests.")) }
        return Workflow(name: name, steps: steps)
    }
    /// "Client report 2" when there is a "Client report" already: with one name for two, only the first would ever run.
    public static func free(_ name: String) -> String { free(name, among: all) }
    static func free(_ name: String, among all: [Workflow]) -> String {
        let taken = Set(all.map { Language.norm($0.name) })
        return taken.contains(Language.norm(name)) ? (2...).lazy.map { "\(name) \($0)" }.first { !taken.contains(Language.norm($0)) }! : name
    }
}
