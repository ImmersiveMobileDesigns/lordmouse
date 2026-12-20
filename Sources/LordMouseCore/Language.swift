import Foundation

/// Plain-code understanding: no model, so it is instant and always does the same thing.
public enum Language {
    public enum Instant: Equatable {
        case scroll(Direction)
        case key(String)                       // "cmd+t"
        case open(String)                      // app, folder or website
        case type(text: String, field: String?)
        case search(String)
        case set(field: String, text: String)
        case screenshot                        // a picture of the front window, to the clipboard
        case click(target: String, how: String) // "double" or "right"
        case remember(String, here: Bool)      // "remember that …", "in this app, remember that …"
        case forgetAll
        case showNumbers, hideNumbers
        case number(Int)                        // "number 5", "click number 5"
        case watch(String)                      // "tell me when the build finishes"
        case recall(String)                     // "search my screen memory for solar panels"
    }
    public enum Direction: String { case up, down, top, bottom }

    public static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "-", with: "")
            .map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    static let filler = #"^(?:please|ok|okay|hey|now|can you|could you|would you|i want to|i want you to|i'd like to|let's|go ahead and)[, ]+"#

    public static func clean(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = t.range(of: filler, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        t = t.replacingOccurrences(of: #"[, ]+(?:please|for me|thanks|thank you)[.!]*$"#, with: "", options: [.regularExpression, .caseInsensitive])
        if let l = t.last, ".!?".contains(l), !t.hasSuffix("...") { t.removeLast() }
        return t
    }

    static let verbs = "open|click|press|tap|hit|type|write|enter|scroll|search|find|look|go|select|choose|pick|set|close|turn|add|show|save|switch|start|stop|play|send|delete|reply|create|make|check"

    /// "open Notes, then press New Note and type milk" -> three steps.
    public static func steps(_ request: String) -> [String] {
        // Something to remember is kept whole, whatever words it holds.
        if request.range(of: #"^\s*(?:(?:in|for) this app,?\s+)?(?:please\s+)?remember\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return [clean(request)] }
        let parts = split(request, #"(?:\s*[,;.]\s*|\s+)(?:and\s+)?then\s+|\s*;\s*"#)
        return parts.flatMap { part -> [String] in
            // Words to be typed may contain "and"; leave them whole.
            if part.range(of: #"^\s*(?:type|write|enter|set|search|find|look)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return [part] }
            let r = split(part, #"(?:\s*,\s*(?:and\s+)?|\s+and\s+)(?=(?:"# + verbs + #")\b)"#, limit: 1)
            return r.count == 2 ? [r[0]] + steps(r[1]) : r
        }.map(clean).filter { !$0.isEmpty }
    }

    static func split(_ s: String, _ pattern: String, limit: Int = .max) -> [String] {
        let re = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        var out: [String] = [], from = s.startIndex
        for m in re.matches(in: s, range: NSRange(s.startIndex..., in: s)).prefix(limit) {
            guard let r = Range(m.range, in: s) else { continue }
            out.append(String(s[from..<r.lowerBound])); from = r.upperBound
        }
        return out + [String(s[from...])]
    }

    static func groups(_ s: String, _ pattern: String) -> [String]? {
        let re = try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
        guard let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (1..<m.numberOfRanges).map { Range(m.range(at: $0), in: s).map { String(s[$0]) } ?? "" }
    }

    static let keys: [String: String] = ["command": "cmd", "cmd": "cmd", "control": "ctrl", "ctrl": "ctrl", "option": "opt", "alt": "opt", "opt": "opt",
        "shift": "shift", "return": "return", "enter": "return", "escape": "esc", "esc": "esc", "tab": "tab", "space": "space", "spacebar": "space",
        "backspace": "delete", "up": "up", "down": "down", "left": "left", "right": "right"]

    public static func instant(_ raw: String) -> Instant? {
        let s = clean(raw), n = norm(s)
        switch n {
        case "scroll", "scroll down", "page down", "go down", "further down", "keep scrolling": return .scroll(.down)
        case "scroll up", "page up", "go up": return .scroll(.up)
        case "scroll to the top", "scroll to top", "go to the top", "back to the top", "top of the page": return .scroll(.top)
        case "scroll to the bottom", "scroll to bottom", "go to the bottom", "bottom of the page": return .scroll(.bottom)
        case "undo", "undo that", "undo it", "undo the last thing", "undo last", "take that back": return .key("cmd+z")
        case "redo", "redo that", "redo it": return .key("cmd+shift+z")
        case "copy", "copy that", "copy it", "copy this": return .key("cmd+c")
        case "paste", "paste it", "paste that", "paste here": return .key("cmd+v")
        case "cut", "cut that", "cut it": return .key("cmd+x")
        case "select all", "select everything": return .key("cmd+a")
        case "show numbers", "show the numbers", "number the buttons", "number everything", "number things", "show labels", "show me numbers", "label the buttons": return .showNumbers
        case "hide numbers", "hide the numbers", "no numbers", "remove the numbers", "hide labels", "clear the numbers": return .hideNumbers
        case "reset memory", "reset your memory", "forget everything", "forget everything you remember", "clear your memory", "forget what you remember": return .forgetAll
        default: break
        }
        if n.range(of: #"^(?:take |grab |copy )?(?:a )?(?:screenshot|screen shot|picture of (?:this|the|my) (?:window|screen))(?: of (?:this|the|my) (?:window|screen|app))?$"#, options: .regularExpression) != nil { return .screenshot }
        if let g = groups(s, #"^(double|right)[\s-]?click\s+(?:on\s+)?(?:the\s+)?(.+)$"#) { return .click(target: g[1], how: g[0].lowercased()) }
        if let g = groups(n, #"^(?:(?:click|press|tap|choose|pick|select|open)\s+)?(?:number|#)\s*([0-9]+|one|two|three|four|five|six|seven|eight|nine|ten)$"#) {
            if let k = Int(numbers[g[0]] ?? g[0]) { return .number(k) }
        }
        // "tell me when my meeting is" is a question; "tell me when the build finishes" is a watch.
        if let g = groups(s, #"^(?:let me know|notify me|alert me|ping me)\s+(?:when|if|once)\s+(.+)$"#)
            ?? groups(s, #"^(?:tell me|say)\s+(?:when|once)\s+(.+\b(?:appears?|finish(?:es)?|is done|are done|shows? up|changes?|arrives?|comes? in|loads?|completes?|starts?|ends?|repl(?:y|ies)|is ready|are ready|goes? green|turns? \w+))$"#)
            ?? groups(s, #"^(?:watch|keep an eye out|look out)\s+for\s+(.+)$"#) {
            return .watch(g[0])
        }
        if let g = groups(s, #"^(?:search|look in|look through|check)\s+(?:my\s+|the\s+)?screen memory\s+for\s+(.+)$"#)
            ?? groups(s, #"^find\s+(.+?)\s+in\s+(?:my\s+|the\s+)?screen memory$"#) {
            return .recall(unquote(g[0]))
        }
        if let g = groups(s, #"^(?:(?:in|for) this app,?\s+)(?:please\s+)?remember\s+(?:that\s+)?(.+)$"#) ?? groups(s, #"^(?:please\s+)?remember\s+(?:that\s+)?(.+?),?\s+(?:in|for) this app$"#) {
            return .remember(unquote(g[0]), here: true)
        }
        if let g = groups(s, #"^(?:please\s+)?remember\s+(?:that\s+|this:\s*|:\s*)(.+)$"#) { return .remember(unquote(g[0]), here: false) }
        if let g = groups(s, #"^(?:press|hit)\s+(.+)$"#) {
            let words = g[0].lowercased().components(separatedBy: CharacterSet(charactersIn: " +-")).filter { !$0.isEmpty && $0 != "key" && $0 != "the" && $0 != "and" }
            let mapped = words.map { keys[$0] ?? ($0.count == 1 ? $0 : "?") }
            let hasModifier = mapped.contains { ["cmd", "ctrl", "opt", "shift"].contains($0) }
            // A bare "press 5" means a button named 5, not the 5 key.
            if !mapped.contains("?"), hasModifier ? mapped.count > 1 : (mapped.count == 1 && mapped[0].count > 1) { return .key(mapped.joined(separator: "+")) }
        }
        if let g = groups(s, #"^(?:type|write|enter)\s+(.+?)\s+(?:in|into)\s+(?:the\s+)?(.+?)(?:\s+(?:field|box|bar))?$"#) { return .type(text: unquote(g[0]), field: g[1]) }
        if let g = groups(s, #"^(?:type|write|enter)\s+(.+)$"#) { return .type(text: unquote(g[0]), field: nil) }
        if let g = groups(s, #"^(?:search|look)\s+(?:for|up)\s+(.+)$"#) ?? groups(s, #"^search\s+(.+)$"#) { return .search(unquote(g[0])) }
        if let g = groups(s, #"^(?:set|change)\s+(?:the\s+)?(.+?)\s+to\s+(.+)$"#) { return .set(field: g[0], text: unquote(g[1])) }
        if let g = groups(s, #"^(?:open|launch|start|switch to|go to)\s+(?:the\s+|my\s+)?(.+?)(?:\s+(?:app|application|folder))?$"#) { return .open(g[0]) }
        return nil
    }

    static func unquote(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " \"“”")) }

    static let fillers: Set<String> = ["a", "an", "the", "this", "that", "it", "my", "me", "now", "one", "ones", "make", "do", "some", "just"]
    static func strip(_ normed: String) -> String { normed.split(separator: " ").filter { !fillers.contains(String($0)) }.joined(separator: " ") }

    static let numbers = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]

    /// A control whose name is exactly what the user said. Needs no model.
    public static func exact(_ request: String, in controls: [Control]) -> Control? {
        var n = norm(clean(request))
        var tries = [n]
        if let g = groups(n, #"^(?:click|press|tap|hit|select|choose|pick|open|go to|show|switch to|turn on|turn off)(?: on)?(?: the)? (.+?)(?: button| link| tab| menu| checkbox| page| pane| section| settings)?$"#) { n = g[0]; tries.append(n) }
        if let d = numbers[n] { tries.append(d) }
        // "make it bold" is "Bold", "export this as a pdf" is "Export as PDF".
        let bare = strip(n)
        for t in tries + (bare.isEmpty ? [] : ["~" + bare]) {
            let hits = controls.filter { t.hasPrefix("~") ? strip(norm($0.leaf)) == bare : norm($0.leaf) == t }
            if hits.count == 1 || (hits.count > 1 && hits.allSatisfy { $0.frame == hits[0].frame && !$0.isMenu }) { return hits[0] }
        }
        return nil
    }

    /// "What's the total?", "how many unread", "read me the first line": answer, don't press.
    public static func isQuestion(_ request: String) -> Bool {
        let n = norm(request)
        if request.trimmingCharacters(in: .whitespaces).hasSuffix("?") { return true }
        return n.range(of: #"^(?:what|whats|what s|which|who|whose|when|where|why|how many|how much|how long|how do|is there|are there|is it|is this|does|do i|did|can you see|tell me|read me|read out|read the|summari[sz]e|explain)\b"#, options: .regularExpression) != nil
    }

    /// Text may only be typed if the user actually said it. Keeps words on a web page from steering what gets entered.
    public static func wasSaid(_ text: String, in request: String) -> Bool {
        let t = norm(text)
        return !t.isEmpty && (" " + norm(request) + " ").contains(" " + t + " ")
    }

    /// Keeps the list short enough for the on-device model, preferring names that share words with the request.
    public static func shortlist(_ controls: [Control], for request: String, limit: Int) -> [Control] {
        if controls.count <= limit { return controls }
        let words = Set(norm(request).split(separator: " ").map(String.init).filter { $0.count > 2 })
        let scored = controls.enumerated().map { i, c -> (Int, Int) in
            let l = norm(c.label).split(separator: " ").map(String.init)
            return (i, (c.visible && c.enabled ? 1 : 0) + l.reduce(0) { s, w in s + (words.contains(w) ? 3 : words.contains { $0.hasPrefix(w) || w.hasPrefix($0) } ? 1 : 0) })
        }
        let keep = Set(scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(limit).map(\.0))
        return controls.enumerated().filter { keep.contains($0.offset) }.map(\.element)
    }
}

/// What needs a yes from the user first. Plain rules on purpose: a model never decides this.
public enum Risk {
    static let words = ["send", "delete", "remove", "trash", "erase", "pay", "buy", "purchase", "order", "checkout", "check out", "submit", "post", "publish",
        "reset", "sign out", "log out", "quit", "shut down", "restart", "uninstall", "transfer", "subscribe", "unsubscribe", "block", "merge", "discard",
        "dont save", "don t save", "empty", "close all", "turn off", "disable", "revert", "replace", "overwrite", "confirm", "donate", "withdraw", "format", "share", "junk",
        "reply all", "approve", "book now", "reject", "decline", "accept", "allow", "install", "forget"]

    public static func reason(_ control: Control, request: String) -> String? {
        let l = " " + Language.norm(control.leaf) + " "
        if let w = words.first(where: { l.contains(" " + $0 + " ") }) { return w }
        // "Turn it off" aimed at a switch that is on.
        if ["CheckBox", "Switch"].contains(control.role), control.value == "1",
           Language.norm(request).range(of: #"\b(?:off|disable|stop)\b"#, options: .regularExpression) != nil { return "turn off" }
        return nil
    }
}
