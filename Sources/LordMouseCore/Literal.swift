import Foundation

extension Language {
    private static func has(_ s: String, _ pattern: String) -> Bool { s.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
    /// Something else to do after the words, where to write them, or how often.
    private static let more = #"(?:\b(?:and|then)|[,;.])\s+(?:(?:and|then|now)\s+)*(?:press|hit|click|send|open|search|submit|go|enter|save|post|tab|scroll|select|close|run|delete|copy|paste|type|write|make|format|put|add|change|replace|use|check|read|tell|remove|clear|start|stop|mark|turn|set|repeat|move|switch|find|insert|bold)\b|\b(?:in|into|inside|to|on|onto|under|using|with|from|for|as|about|at the)\b|^(?:\d+|two|three|four|five|six|seven|eight|nine|ten)\s+\p{L}|\b(?:twice|times|again)$|\n"#
    /// What to write about, not the words themselves.
    private static let about = #"^(?:an?|some|something|someone|my|your|his|her|their|our|its|it|this|that|these|those|what|whatever|whichever|the|in|into|out|up|each|every|all|any|more|another|today|tomorrow|yesterday|current)\b"#

    /// The very words to type, when that is surely what they are: in quotes, or after "type" and not a description of what to
    /// write, like "type a short thank-you note", nor with where to write it or something else to do after them. When in doubt
    /// they aren't, and the ordinary way finds out.
    public static func literal(_ request: String) -> String? {
        guard let g = groups(clean(request), #"^type\s+(\S[\s\S]*)$"#) else { return nil }
        let rest = g[0].trimmingCharacters(in: .whitespacesAndNewlines), inner = unquote(rest)
        if inner.isEmpty { return nil }
        if isQuoted(rest) { return inner }
        if case .type(_, _?)? = english(request) { return nil }
        return has(rest, more) || has(rest, about) || rest.contains(where: { "\"“”".contains($0) }) ? nil : inner
    }
    /// "Write an email to Rosa": what to write, and an AI has to find the words. Narrow on purpose, because without an AI the words after
    /// "write" are otherwise typed as they are, like "write my name is Sam", "write thank you" or "write a letter opener". So only a kind of
    /// text, with a word or two like "short" before it, that ends there or goes on with who it is for or what it is about.
    static func isToCompose(_ request: String) -> Bool {
        has(clean(request), #"^write\s+(?:(?:up|out|down|back|me|us|him|her|them)\s+)?(?:an?|some|another)\s+"#
            + #"(?:(?:very|really|short|brief|quick|long|longer|shorter|little|small|new|nice|good|kind|friendly|polite|formal|informal|casual|professional|warm|sweet|funny|simple|sincere|heartfelt|thank[- ]you|follow[- ]up|cover|love|birthday|farewell|resignation|complaint|status|product|blog|text|email|two[- ]line|one[- ]line)\s+){0,3}"#
            + #"(?:e-?mails?|mail|messages?|letters?|repl(?:y|ies)|response|answer|notes?|memo|summary|poems?|haikus?|limerick|story|stories|essay|article|paragraphs?|report|review|speech|comment|post|tweet|caption|description|introduction|intro|invitation|joke|song)"#
            + #"(?:\s*[,.:;!?]|\s*$|\s+(?:to|for|about|on|of|from|with|in|into|at|as|saying|telling|asking|thanking|inviting|explaining|describing|apologi[sz]ing|that|which|and|based|under|below|here|back)\b)"#)
    }
    /// Quotes at both ends, and none between them.
    static func isQuoted(_ rest: String) -> Bool {
        let inner = unquote(rest)
        return rest.count >= inner.count + 2 && !inner.contains { "\"“”".contains($0) } && rest.first.map { !$0.isLetter && !$0.isNumber } == true
    }
    /// What was spoken gets a full stop at its end that nobody asked for. Words in quotes and "…" keep theirs.
    static func spokenText(_ text: String, in step: String) -> String {
        text.hasSuffix(".") && !text.hasSuffix("..") && quoted(step) == nil ? String(text.dropLast()) : text
    }

    /// Without an AI: the control whose name shares the most words with the request, if one clearly does.
    /// Cautious on purpose: a wrong press is worse than "I can't see that".
    static func closest(_ request: String, in controls: [Control]) -> Control? {
        var n = norm(clean(request)), among = controls
        if let g = groups(n, #"^(?:click|press|tap|hit|select|choose|pick|open|go to|show|switch to|turn on|turn off)(?: on)?(?: the)? (.+?)(?: button| link| tab| menu| checkbox| page| pane| section| settings)?$"#) { n = g[0] }
        else if let f = Words.find(request), [.press, .open, .start, .turnOn, .turnOff].contains(f.say) {
            // "关闭窗口" is "close the window": turning on and off is for switches.
            if [.turnOn, .turnOff].contains(f.say) { among = controls.filter { ["CheckBox", "Switch", "RadioButton", "Toggle"].contains($0.role) } }
            n = norm(f.words.name(f.x))
        }
        func words(_ s: String) -> [String] { strip(s).split(separator: " ").map(String.init) }
        let want = words(n).filter { $0.count > 1 }
        if want.isEmpty { return nil }
        var best: (Control, Double)?, second = 0.0
        for c in among {
            let have = words(norm(c.leaf))
            if have.isEmpty { continue }
            let hit = Double(want.filter { w in have.contains { h in h == w || (w.count > 3 && h.hasPrefix(w)) || (h.count > 3 && w.hasPrefix(h)) } }.count)
            if hit == 0 { continue }
            // Both ways: the words asked for that it has, and how much of its name was asked for.
            let score = hit / Double(want.count) * 0.6 + hit / Double(have.count) * 0.4
            if let b = best, score <= b.1 { second = max(second, score) } else { second = best?.1 ?? 0; best = (c, score) }
        }
        return best.flatMap { $0.1 >= 0.75 && $0.1 - second > 0.15 ? $0.0 : nil }
    }
}
