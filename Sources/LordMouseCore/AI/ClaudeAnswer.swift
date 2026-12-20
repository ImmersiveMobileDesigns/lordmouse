import Foundation

/// Reading Claude's answers when Claude Code doesn't hold them to a form. Told to answer in JSON, Claude does so in one go. Held to
/// a form, it often tries LordMouse's tools as functions of its own first, or thinks once more before it fills the form in, which
/// takes about twice as long. So the form is only for when an answer couldn't be read.
extension ClaudeCode {
    static let plain = """


        Reply with exactly one JSON object and nothing else, no code fence: \
        {"text":"what to tell the user, or empty","calls":[{"name":"a tool's name","input":{"its":"inputs"}}]}. finish is a tool like the others: it goes in "calls".
        """
    static let next = "\nGive your next reply: the JSON object only, starting with {.", nextInForm = "\nGive your next reply."
    static let unread = Said("Claude Code sent an answer LordMouse couldn't read.")
    static func isUnread(_ e: any Error) -> Bool { if case .garbled(let s)? = e as? Cloud.Problem { return s.english == unread.english }; return false }

    /// All that stays the same from one request to the next, in one piece at the start: Claude keeps what it has read of that for a while.
    static func instructions(_ system: String, _ tools: [Cloud.Tool]) -> String { rules + "\n\n" + toolsText(tools) + "\n\n" + system }

    /// What one message is made of. Claude Code looks for files to read in the last piece only, so that one is always LordMouse's own
    /// words, and never what came from the screen: this holds in a version that doesn't know the setting for it too.
    static func parts(_ body: String, _ pictures: [(String, String)], _ next: String) -> [[String: Any]] {
        [["type": "text", "text": body]] + pictures.map { ["type": "image", "source": ["type": "base64", "media_type": $0.0, "data": $0.1]] } + [["type": "text", "text": next]]
    }
    static func message(_ parts: [[String: Any]]) -> Data { Data((json(["type": "user", "message": ["role": "user", "content": parts]] as [String: Any]) + "\n").utf8) }

    /// The answer in Claude Code's result: from the form, or out of the words. `told`: what Claude was given to read.
    static func answer(_ result: [String: Any], told: String) -> [String: Any]? {
        guard let s = result["structured_output"] as? [String: Any] ?? answer(in: result["result"] as? String ?? "", told: told) else { return nil }
        return unwrapped(s).map(finishInside)
    }

    /// The answer in words that should be nothing but it: now and then Claude writes a sentence before it, or a stray tag around it.
    /// An answer that stands in `told` too may be a quote, and isn't one.
    static func answer(in said: String, told: String) -> [String: Any]? {
        let said = said.trimmingCharacters(in: .whitespacesAndNewlines)
        if let whole = try? JSONSerialization.jsonObject(with: Data(said.utf8), options: .fragmentsAllowed) { return whole as? [String: Any] }
        var found: (Range<String.Index>, [String: Any])?, at = said.startIndex
        while let i = said[at...].firstIndex(of: "{") {
            guard let end = closing(said, i), let o = object(String(said[i..<end])) else { at = said.index(after: i); continue }
            if o["calls"] is [Any] {
                // Two of them: nobody can tell which one it meant.
                if found != nil { return nil }
                found = (i..<end, o)
            }
            at = end
        }
        guard let (r, o) = found else { return nil }
        // It ends what was said, but for a code fence or a tag, and begins a line.
        let after = said[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
        guard after.isEmpty || after == "```" || (after.hasPrefix("</") && after.hasSuffix(">") && !after.contains("{")),
              said[..<r.lowerBound].last(where: { $0 != " " && $0 != "\t" }).map(\.isNewline) ?? true, !told.contains(said[r]) else { return nil }
        // With words around it, it may be something Claude read and wrote out again in its own way. If anything like an answer stood
        // there, this one isn't taken to do anything: Claude is asked again, for nothing but the answer.
        if (o["calls"] as? [Any])?.isEmpty == false, told.filter({ !$0.isWhitespace && $0 != "\\" }).contains(#""calls":[{"#) { return nil }
        return o
    }
    /// Where the brace that closes this one ends.
    private static func closing(_ s: String, _ from: String.Index) -> String.Index? {
        var deep = 0, inWords = false, escaped = false, i = from
        while i < s.endIndex {
            let c = s[i]
            i = s.index(after: i)
            if escaped { escaped = false; continue }
            if inWords { if c == "\\" { escaped = true } else if c == "\"" { inWords = false }; continue }
            switch c {
            case "\"": inWords = true
            case "{": deep += 1
            case "}": deep -= 1; if deep == 0 { return i }
            default: break
            }
        }
        return nil
    }

    /// Now and then Claude wraps its answer up once more: the whole answer, or finish's inputs, as JSON inside the words, or as a call
    /// named after the form itself. What is inside is what it meant, and is never shown to the person as it stands.
    /// Words that hold actions are not acted on, as they could be quoted from the screen: nil, so it is asked again.
    private static func unwrapped(_ given: [String: Any]) -> [String: Any]? {
        var s = given
        for _ in 0..<3 {
            let calls = s["calls"] as? [Any] ?? []
            var inner: [String: Any]?
            if calls.isEmpty {
                var t = (s["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if t.hasPrefix("```"), t.hasSuffix("```"), t.count > 6 { t = String(t.dropFirst(t.hasPrefix("```json") ? 7 : 3).dropLast(3)) }
                inner = object(t)
            } else if calls.count == 1, let one = calls[0] as? [String: Any], one["name"] as? String == "StructuredOutput" { inner = one["input"] as? [String: Any] }
            guard let inner else { break }
            func only(_ keys: [String]) -> Bool { inner.keys.allSatisfy(keys.contains) }
            if let its = inner["calls"] as? [Any], only(["text", "calls"]) {
                if calls.isEmpty, !its.isEmpty { return nil }
                s = inner
            } else if inner["message"] is String, inner["success"] is Bool, only(["message", "success", "waiting", "unclear", "offer", "offer_label", "expect"]) {
                return ["text": "", "calls": [["name": "finish", "input": inner] as [String: Any]]]
            } else { break }
        }
        return s
    }
    /// finish is sometimes put beside "calls" instead of in it.
    private static func finishInside(_ given: [String: Any]) -> [String: Any] {
        var s = given
        guard let calls = s["calls"] as? [[String: Any]], let f = s["finish"] as? [String: Any], f["message"] is String else { return s }
        s["finish"] = nil
        if !calls.contains(where: { $0["name"] as? String == "finish" }) { s["calls"] = calls + [["name": "finish", "input": f]] }
        return s
    }
}
