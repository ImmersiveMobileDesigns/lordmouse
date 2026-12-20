import Foundation

/// Plain-code understanding: no model, so it is instant and always does the same thing.
/// The rules here are the English ones. They come first, then the other languages in `Words`, so people can mix.
public enum Language {
    public enum Instant: Equatable {
        case scroll(Direction)
        case key(String)                       // "cmd+t"
        case undo(that: Bool)                  // "undo that": what LordMouse did last. "undo" on its own may also mean ⌘Z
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
        case media(Media.Ask)                   // "pause the song"
        case power(Power.Act)                   // "lock my Mac", "restart the computer"
        case recall(String)                     // "search my screen memory for solar panels"
        case expect(String)                     // "expect “Sent”": goes on only once that is on screen
        case draw(Drawing.Shape, on: String, words: String, color: Drawing.Color)      // "circle Save in red saying “here”"
        case clearDrawing                       // "clear the drawing"
    }
    public enum Direction: String { case up, down, top, bottom }

    public static func norm(_ s: String) -> String {
        s.lowercased().replacingOccurrences(of: "&", with: " and ").replacingOccurrences(of: "-", with: "").replacingOccurrences(of: "\u{AD}", with: "")
            .map { $0.isLetter || $0.isNumber ? String($0) : " " }.joined()
            .split(separator: " ").joined(separator: " ")
    }

    static let filler = #"^(?:please|pls|plz|kindly|ok|okay|hey|now|just|can you|can u|could you|could u|would you|would u|will you|will u|i want to|i want you to|i'd like to|i would like to|let's|lets|go ahead and)[, ]+"#

    /// Without the polite words before it.
    static func front(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while let r = t.range(of: filler, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) }
        return t
    }
    /// The words after these are the person's own, to the last one: "type see you tomorrow, thank you".
    static func types(_ front: String) -> Bool { front.range(of: #"^(?:type|write)\s+\S"#, options: [.regularExpression, .caseInsensitive]) != nil }

    public static func clean(_ s: String) -> String {
        var t = front(s)
        if types(t) { return t }
        if t.range(of: #"^remember\s+\S"#, options: [.regularExpression, .caseInsensitive]) == nil { t = t.replacingOccurrences(of: #"[, ]+(?:please|pls|plz|for me|thanks|thank you|thx)[.!]*$"#, with: "", options: [.regularExpression, .caseInsensitive]) }
        if let l = t.last, ".!?。．！？।".contains(l), !t.hasSuffix("...") { t.removeLast() }
        return t
    }

    static let verbs = "open|click|press|tap|hit|type|write|enter|scroll|search|find|look|go|select|choose|pick|set|close|turn|add|show|save|switch|start|stop|play|send|delete|reply|create|make|check"

    /// Words that belong together, whatever they say: what was put in a workflow's blank. "Hi, then let's meet" is one message, not two steps.
    @TaskLocal public static var whole: [String] = []

    static let quotes = #""[^"\n]+"|“[^“”\n]+”|„[^„“”\n]+[“”]|«[^«»\n]+»|「[^「」\n]+」|『[^『』\n]+』|‘[^‘’\n]+’(?!\p{L})"#
    /// The first words in quotes.
    static func quoted(_ s: String) -> String? { s.range(of: quotes, options: .regularExpression).map { s[$0].dropFirst().dropLast().trimmingCharacters(in: .whitespaces) } }

    /// "open Notes, then press New Note and type milk" -> three steps. Words in quotes stay together.
    public static func steps(_ request: String) -> [String] {
        var t = request, kept: [String] = []
        func keep(_ r: Range<String.Index>) { kept.append(String(t[r])); t.replaceSubrange(r, with: "zq\(kept.count - 1)zq") }
        for w in whole.sorted(by: { $0.count > $1.count }) where w.contains(where: { !$0.isLetter && !$0.isNumber }) || RiskWords.isJoined(w) { while let r = t.range(of: w) { keep(r) } }
        while let r = t.range(of: quotes, options: .regularExpression) { keep(r) }
        if kept.isEmpty { return apart(request) }
        return apart(t).map { s in kept.indices.reversed().reduce(s) { $0.replacingOccurrences(of: "zq\($1)zq", with: kept[$1]) } }
    }
    private static func apart(_ request: String) -> [String] {
        // Something to remember is kept whole, whatever words it holds.
        if request.range(of: #"^\s*(?:(?:in|for) this app,?\s+)?(?:please\s+)?remember\b"#, options: [.regularExpression, .caseInsensitive]) != nil || Words.keepsWhole(request) { return [clean(request)] }
        return parts(request).flatMap { part -> [String] in
            // Words to be typed may contain "and"; leave them whole.
            if front(part).range(of: #"^(?:type|write|enter|set|search|find|look)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return [part] }
            let r = split(part, #"(?:\s*,\s*(?:and\s+)?|\s+and\s+)(?=(?:"# + verbs + #")\b)"#, limit: 1)
            return r.count == 2 ? [r[0]] + apart(r[1]) : Words.steps(part) ?? r
        }.map(clean).filter { !$0.isEmpty }
    }

    /// Cuts at "then" and ";". Words to be typed keep both: there, only "then" with a command after it begins the next step.
    private static func parts(_ request: String) -> [String] {
        let re = try! NSRegularExpression(pattern: #"(?:\s*[,;.]\s*|\s+)(?:and\s+)?then\s+|\s*;\s*"#, options: .caseInsensitive)
        var out: [String] = [], from = request.startIndex
        for m in re.matches(in: request, range: NSRange(request.startIndex..., in: request)) {
            guard let r = Range(m.range, in: request) else { continue }
            if types(front(String(request[from..<r.lowerBound]))) {
                let rest = front(String(request[r.upperBound...]))
                let command = { rest.range(of: "^(?:" + verbs + #")\b"#, options: [.regularExpression, .caseInsensitive]) != nil || english(rest) != nil || Words.find(rest) != nil }
                guard request[r].lowercased().contains("then"), command() else { continue }
            }
            out.append(String(request[from..<r.lowerBound])); from = r.upperBound
        }
        return out + [String(request[from...])]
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
        "backspace": "delete", "delete": "delete", "del": "delete", "forwarddelete": "forwarddelete", "up": "up", "down": "down", "left": "left", "right": "right",
        "home": "home", "end": "end", "pageup": "pageup", "pagedown": "pagedown"].merging((1...12).map { ("f\($0)", "f\($0)") }) { a, _ in a }
    /// Keys that are also what many a button is called. The one on screen is meant then.
    static let alsoButtons: Set<String> = ["delete", "home", "end"]
    static func isAlsoAButton(_ key: String, in controls: [Control]) -> Bool { alsoButtons.contains(key) && controls.contains { norm($0.leaf) == key } }

    public static func instant(_ raw: String) -> Instant? {
        if let a = Media.asked(raw) { return .media(a) }
        if let a = Power.asked(raw) { return .power(a) }
        guard let e = english(raw) else { return Words.find(raw).flatMap(other) }
        // "Open" and "start" are Dutch too, and "de Rekenmachine" is only "Rekenmachine".
        if case .open(let x) = e, let d = Words.own.first(where: { $0.code == "nl" })?.find(raw), case .open(let y)? = other(d), y.count < x.count { return .open(y) }
        return e
    }

    /// Whether a request is about the numbers that are on screen now.
    static func usesNumbers(_ steps: [String]) -> Bool {
        steps.contains { switch instant($0) { case .number?, .hideNumbers?, .showNumbers?: true; default: false } }
    }

    /// "7" for "press 7", "press seven" and "drücke sieben": the key to press when nothing on screen has that name.
    static func digitKey(_ step: String) -> String? {
        guard let said = groups(clean(step), #"^(?:press|hit)\s+(.+)$"#)?.first ?? Words.find(step).flatMap({ $0.say == .press ? $0.words.name($0.x) : nil }) else { return nil }
        let n = norm(said)
        return (numbers[n] ?? Words.digit(n)).flatMap { $0.count == 1 ? $0 : nil }
    }

    /// What a request in another language comes to. Nil for a press and for anything only an AI can do: `exact` looks for the button.
    private static func other(_ f: Words.Found) -> Instant? {
        switch f.say {
        case .scrollDown: return .scroll(.down)
        case .scrollUp: return .scroll(.up)
        case .scrollTop: return .scroll(.top)
        case .scrollBottom: return .scroll(.bottom)
        case .undoThat: return .undo(that: true)
        case .undo: return .undo(that: false)
        case .redo: return .key("cmd+shift+z")
        case .copy: return .key("cmd+c")
        case .paste: return .key("cmd+v")
        case .cut: return .key("cmd+x")
        case .selectAll: return .key("cmd+a")
        case .screenshot: return .screenshot
        case .showNumbers: return .showNumbers
        case .hideNumbers: return .hideNumbers
        case .number: return Words.digit(f.n).flatMap(Int.init).map { .number($0) }
        case .circle: return .draw(.circle, on: f.words.name(f.x), words: "", color: .amber)
        case .arrow: return .draw(.arrow, on: f.words.name(f.x), words: "", color: .amber)
        case .clearDrawing: return .clearDrawing
        case .doubleClick: return .click(target: f.words.name(f.x), how: "double")
        case .rightClick: return .click(target: f.words.name(f.x), how: "right")
        case .remember: return .remember(f.x, here: false)
        case .rememberHere: return .remember(f.x, here: true)
        case .forgetAll: return .forgetAll
        case .watch: return .watch(f.x)
        case .recall: return .recall(f.x)
        case .expect: return .expect(f.x)
        case .type: return .type(text: f.x, field: f.f.isEmpty ? nil : f.words.name(f.f))
        case .set: return .set(field: f.words.name(f.f), text: f.x)
        case .search: return .search(f.x)
        case .searchSite: return Words.site(f.s).flatMap { Finder_.siteSearch($0, f.x, language: f.words.code) }.map { .open($0) }
        case .open, .start: return .open(f.words.name(f.x))
        case .press: return f.words.keyNames(f.x).map { .key($0) }
        case .turnOn, .turnOff, .other: return nil
        }
    }

    /// Everything after "type", for when what looked like the name of a text box isn't one: "type I live in Berlin".
    static func everythingTyped(_ step: String) -> String? {
        if case .type(_, _?) = english(step) { return groups(clean(step), #"^\S+\s+(.+)$"#).map { unquote($0[0]) } }
        return Words.find(step).flatMap { $0.say == .type && !$0.whole.isEmpty ? $0.whole : nil }
    }

    /// Whether a request says that what follows is a text box: "in the address field", "住所欄に". Without that, only a box with exactly that name counts.
    static func saysBox(_ step: String) -> Bool {
        if case .type? = english(step) { return true }
        return Words.find(step).map { !$0.f.isEmpty && $0.words.names($0.f).count > 1 } ?? false
    }

    /// Whether a request turns something on (true) or off (false), or neither.
    static func turns(_ step: String) -> Bool? {
        let n = norm(step)
        if n.range(of: #"^(?:turn on|switch on|enable|tick|check)\b"#, options: .regularExpression) != nil { return true }
        if n.range(of: #"^(?:turn off|switch off|disable|untick|uncheck)\b"#, options: .regularExpression) != nil { return false }
        switch Words.find(step)?.say { case .turnOn, .start: return true; case .turnOff: return false; default: return nil }
    }

    /// Whether a request says to search for something.
    static func searches(_ step: String) -> Bool {
        if step.range(of: #"\b(?:search|find|look)\b"#, options: [.regularExpression, .caseInsensitive]) != nil { return true }
        return [.search, .searchSite].contains(Words.find(step)?.say)
    }

    /// What a request in English comes to.
    static func english(_ raw: String) -> Instant? {
        let s = clean(raw), n = norm(s)
        switch n {
        case "scroll", "scroll down", "page down", "go down", "further down", "keep scrolling": return .scroll(.down)
        case "scroll up", "page up", "go up": return .scroll(.up)
        case "scroll to the top", "scroll to top", "go to the top", "back to the top", "top of the page": return .scroll(.top)
        case "scroll to the bottom", "scroll to bottom", "go to the bottom", "bottom of the page": return .scroll(.bottom)
        case "undo": return .undo(that: false)
        case "undo what i did", "undo what i just did", "undo my last change": return .key("cmd+z")      // theirs, so not what LordMouse did
        case "undo that", "undo it", "undo this", "undo the last thing", "undo the last step", "undo the last request", "undo last", "undo your last step", "undo what you did", "undo what you just did", "undo all that", "undo all of that",
             "undo everything you did", "take that back", "take it back", "take back what you did", "reverse that", "put it back", "put that back", "put it back the way it was", "put it back how it was": return .undo(that: true)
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
        if n.range(of: #"^(?:clear|remove|erase|hide|wipe|delete|take away|get rid of)(?: (?:the|that|this|those|these|your|all|all the|all of the|every))? (?:drawings?|circles?|arrows?|box|boxes|underlines?|marks?|markings?|scribbles?)(?: (?:on|from) (?:the|my) screen)?$"#, options: .regularExpression) != nil
            || ["clear what you drew", "remove what you drew", "erase what you drew", "erase that", "stop drawing"].contains(n) { return .clearDrawing }
        if let d = drawing(s) { return d }
        if n.range(of: #"^(?:take |grab |copy )?(?:a )?(?:screenshot|screen shot|picture of (?:this|the|my) (?:window|screen))(?: of (?:this|the|my) (?:window|screen|app))?$"#, options: .regularExpression) != nil { return .screenshot }
        if let g = groups(s, #"^(double|right)[\s-]?click\s+(?:on\s+)?(?:the\s+)?(.+)$"#) { return .click(target: g[1], how: g[0].lowercased()) }
        if let g = groups(n, #"^(?:(?:click|press|tap|choose|pick|select|open)\s+)?(?:number|#)\s*([0-9]+|one|two|three|four|five|six|seven|eight|nine|ten)$"#) {
            if let k = Int(numbers[g[0]] ?? g[0]) { return .number(k) }
        }
        // Only with quotes: "make sure “Dark Mode” is on" and "wait for Sam" are for the AI, and "check “Remember me”" ticks a box.
        if let q = quoted(s), !q.isEmpty, let r = s.range(of: quotes, options: .regularExpression),
           (s[..<r.lowerBound] + "“”" + s[r.upperBound...]).range(of: #"^(?:expect(?: to see)?|make sure(?: that)?|(?:check|verify)(?: that| for| if| whether)|wait(?: for| until| till))(?: (?:it|the (?:page|screen|window|app)) (?:says|shows)| there(?:'s|’s| is)| (?:i|you)(?: can)? see| to see)? “”(?: (?:is|are)(?: there| shown| showing| visible| on (?:the )?(?:screen|page))| appears?| shows?(?: up)?| comes up| to (?:appear|show(?: up)?|come up))?$"#, options: [.regularExpression, .caseInsensitive]) != nil {
            return .expect(q)
        }
        // "tell me when my meeting is" is a question; "tell me when the build finishes" is a watch.
        if let g = groups(s, #"^(?:let me know|notify me|alert me|ping me)\s+(?:when|if|once)\s+(.+)$"#)
            ?? groups(s, #"^(?:tell me|say)\s+(?:when|once)\s+(.+\b(?:appears?|finish(?:es)?|is done|are done|shows? up|changes?|arrives?|comes? in|loads?|completes?|starts?|ends?|repl(?:y|ies)|is ready|are ready|goes? green|turns? \w+))$"#)
            ?? groups(s, #"^(?:watch|keep an eye out|look out)\s+for\s+(.+)$"#) {
            return .watch(g[0])
        }
        if let g = groups(s, #"^(?:search|look in|look through|check)\s+(?:my\s+|the\s+)?screen memory\s+for\s+(.+)$"#)
            ?? groups(s, #"^(?:find|search for|look for)\s+(.+?)\s+in\s+(?:my\s+|the\s+)?screen memory$"#) {
            return .recall(unquote(g[0]))
        }
        if let g = groups(s, #"^(?:(?:in|for) this app,?\s+)(?:please\s+)?remember\s+(?:that\s+)?(.+)$"#) ?? groups(s, #"^(?:please\s+)?remember\s+(?:that\s+)?(.+?),?\s+(?:in|for) this app$"#) {
            return .remember(unquote(g[0]), here: true)
        }
        if let g = groups(s, #"^(?:please\s+)?remember\s+(?:that\s+|this:\s*|:\s*)(.+)$"#) { return .remember(unquote(g[0]), here: false) }
        if let g = groups(s, #"^(?:press|hit)\s+(.+)$"#) {
            // Two words for one key.
            let one = g[0].lowercased().replacingOccurrences(of: #"\b(page) (up|down)\b|\b(forward) (delete)\b"#, with: "$1$2$3$4", options: .regularExpression)
            let words = one.components(separatedBy: CharacterSet(charactersIn: " +-")).filter { !$0.isEmpty && $0 != "key" && $0 != "the" && $0 != "and" }
            let mapped = words.map { keys[$0] ?? ($0.count == 1 ? $0 : "?") }
            let hasModifier = mapped.contains { ["cmd", "ctrl", "opt", "shift"].contains($0) }
            // A bare "press 5" means a button named 5, not the 5 key.
            if !mapped.contains("?"), hasModifier ? mapped.count > 1 : (mapped.count == 1 && mapped[0].count > 1) { return .key(mapped.joined(separator: "+")) }
        }
        if let g = groups(s, #"^(?:type|write|enter)\s+(.+?)\s+(?:in|into)\s+(?:the\s+)?(.+?)(?:\s+(?:field|box|bar))?[.!?]?$"#) { return .type(text: unquote(g[0]), field: g[1]) }
        if let g = groups(s, #"^(?:type|write|enter)\s+(.+)$"#) { return .type(text: unquote(g[0]), field: nil) }
        // "search youtube for lofi" names the site, so it opens that site's results; it is not words for the box in front.
        let sites = "google maps|google|youtube|bing|wikipedia|maps"
        if let g = groups(s, #"^(?:search|look up|find)\s+(?:on\s+|in\s+)?("# + sites + #")\s+for\s+(.+)$"#), let u = Finder_.siteSearch(g[0], unquote(g[1])) { return .open(u) }
        if let g = groups(s, #"^(?:search|look)\s+(?:for\s+|up\s+)?(.+?)\s+(?:on|in)\s+("# + sites + #")$"#), let u = Finder_.siteSearch(g[1], unquote(g[0])) { return .open(u) }
        if let g = groups(s, #"^(?:search|look)\s+(?:for|up)\s+(.+)$"#) ?? groups(s, #"^search\s+(.+)$"#) { return .search(unquote(g[0])) }
        if let g = groups(s, #"^(?:set|change)\s+(?:the\s+)?(.+?)\s+to\s+(.+)$"#) { return .set(field: g[0], text: unquote(g[1])) }
        if let g = groups(s, #"^(?:open|launch|start|switch to|go to)\s+(?:the\s+|my\s+)?(.+?)(?:\s+(?:app|application|folder))?$"#) {
            let folder = norm(g[0]) + " folder"
            return .open(norm(s).hasSuffix(folder) && Finder_.isFolder(folder) ? folder : g[0])
        }
        return nil
    }

    /// "Circle Save", "draw a red arrow to the total", "put a box around Send in blue saying “this one”". Not "highlight" or "underline": those change the text.
    private static func drawing(_ s: String) -> Instant? {
        let colors = "(" + (Drawing.Color.allCases.map(\.rawValue) + ["orange", "violet"]).joined(separator: "|") + ")"
        var t = s, words = "", color: Drawing.Color?
        if let g = groups(t, #"^(.+?),?\s+(?:saying|that says|which says|labell?ed|with the (?:words?|text|label))\s+("# + quotes + ")$") { t = g[0]; words = unquote(g[1]) }
        if let g = groups(t, #"^(.+?)\s+in\s+"# + colors + "$") { t = g[0]; color = .named(g[1]) }
        let ways: [(String, Drawing.Shape?)] = [
            (#"^(?:circle|encircle)\s+()()(.+)$"#, .circle), (#"^point\s+(?:to|at|out)\s+()()(.+)$"#, .arrow),
            (#"^(?:draw|put)\s+(?:an?\s+)?(?:"# + colors + #"\s+)?(circle|ring|oval|box|rectangle|square|frame|line)\s+(?:around|round|on|over|under|underneath|below)\s+(.+)$"#, nil),
            (#"^(?:draw|put)\s+(?:an?\s+)?(?:"# + colors + #"\s+)?(arrow)\s+(?:pointing\s+)?(?:to|towards?|at|on|by|next to)\s+(.+)$"#, nil)]
        for (way, shape) in ways {
            guard let g = groups(t, way), let shape = shape ?? .named(g[1]) else { continue }
            return .draw(shape, on: unquote(g[2].replacingOccurrences(of: #"^(?:the|my|this|that)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])), words: Drawing.clean(words), color: color ?? .named(g[0]) ?? .amber)
        }
        return nil
    }

    static func unquote(_ s: String) -> String { s.trimmingCharacters(in: CharacterSet(charactersIn: " 　\"“”„«»「」『』\u{A0}\u{202F}")) }

    static let fillers: Set<String> = ["a", "an", "the", "this", "that", "it", "my", "me", "now", "one", "ones", "make", "do", "some", "just"]
    static func strip(_ normed: String) -> String { normed.split(separator: " ").filter { !fillers.contains(String($0)) }.joined(separator: " ") }

    static let numbers = ["zero": "0", "one": "1", "two": "2", "three": "3", "four": "4", "five": "5", "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]

    /// A control whose name is exactly what the user said. Needs no model.
    public static func exact(_ request: String, in controls: [Control]) -> Control? {
        if let c = exactly(request, in: controls) { return c }
        // The same in other languages, and names written without their accents.
        let f = Words.find(request)
        var tries = [clean(request)] + Words.bare(clean(request)), among = controls
        switch f?.say {
        case .press, .open, .start: tries = f!.words.names(f!.x)
        case .turnOn, .turnOff:
            // "关闭窗口" is "close the window", and would press the Window menu: turning on and off is for switches.
            tries = f!.words.names(f!.x); among = controls.filter { ["CheckBox", "Switch", "RadioButton", "Toggle"].contains($0.role) }
        case nil, .other: break
        default: return nil
        }
        for t in tries {
            let p = Words.plain(t)
            if p.isEmpty { continue }
            for hits in [among.filter { norm($0.leaf) == norm(t) }, among.filter { Words.plain($0.leaf) == p }] {
                if hits.count == 1 || (hits.count > 1 && hits.allSatisfy { $0.frame == hits[0].frame && !$0.isMenu }) { return hits[0] }
            }
        }
        return nil
    }

    private static func exactly(_ request: String, in controls: [Control]) -> Control? {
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
        if let l = request.trimmingCharacters(in: .whitespaces).last, "?？".contains(l) { return true }
        if Words.any({ $0.asks }, in: request) { return true }
        return n.range(of: #"^(?:what|whats|what s|which|who|whose|when|where|why|how many|how much|how long|how do|is there|are there|is it|is this|does|do i|did|can you see|tell me|read me|read out|read the|summari[sz]e|explain)\b"#, options: .regularExpression) != nil
    }

    /// "How do I…", "show me how to…", "where is…": the person wants to learn or find it themselves, so it is shown, not done.
    public static func teaches(_ request: String) -> Bool {
        var t = request.trimmingCharacters(in: .whitespacesAndNewlines)
        for _ in 0..<3 { if let r = t.range(of: filler, options: [.regularExpression, .caseInsensitive]) { t.removeSubrange(r) } }
        let n = norm(t) + " "
        return ["how do i ", "how can i ", "how would i ", "how should i ", "how to ", "tell me how to ", "tell me how i ", "show me how to ", "show me how i ",
                "show me where ", "teach me how to ", "teach me to ", "explain how to ", "walk me through ", "guide me through ", "where do i click ", "where do i find ", "where can i find ",
                "where do i go to ", "where is ", "where s ", "where are ", "wheres "].contains { n.hasPrefix($0) } || Words.any({ $0.how }, in: clean(request))
    }

    /// The person asks for something to be kept for next time: "always use my Work profile", "don't ask me again".
    public static func asksToRemember(_ said: String) -> Bool {
        said.replacingOccurrences(of: "’", with: "'").range(of: #"\b(?:remember|always|from now on|every ?time|each time|next time|in (?:the )?future|by default|as (?:the |my )?default|don'?t ask|do not ask|stop asking|never ask|keep using|going forward)\b"#,
                                                            options: [.regularExpression, .caseInsensitive]) != nil || Words.any({ $0.always }, in: said)
    }

    /// A search that says where to look ("racing games in my recent tabs"), so it isn't only words for a search box.
    static func saysWhere(_ search: String) -> Bool {
        search.range(of: #"\b(?:from|form|in|on|under|through|using|with) my\b"#, options: [.regularExpression, .caseInsensitive]) != nil || Words.any({ $0.mine }, in: search)
    }

    /// "Press Save", "click the blue one": the press itself is all that was asked for. "Save the map" or "play the morning mix"
    /// names what should come of it, even when a button happens to have that very name.
    static func onlyAPress(_ step: String) -> Bool {
        if norm(clean(step)).range(of: #"^(?:click|press|tap|hit|select|choose|pick|open|go to|show|switch to|turn on|turn off|tick|untick|check|uncheck|close)\b"#, options: .regularExpression) != nil { return true }
        return [.press, .open, .start, .turnOn, .turnOff].contains(Words.find(step)?.say)
    }

    /// What buttons that get something out of the way are called: past an ad, or a box over the page.
    static let wayOut: Set<String> = ["skip", "skip ad", "skip ads", "skip intro", "close", "dismiss", "not now", "no thanks", "no thank you", "reject", "reject all",
        "decline", "decline all", "maybe later", "later", "got it", "cancel", "continue without signing in", "stay signed out", "use without an account"]

    static func isWayOut(_ label: String) -> Bool { wayOut.contains(norm(label)) || Words.named(label, \.wayOut) }

    /// A box to search in, by its name. Whole words: "Message to #research" is not one.
    static func isSearch(_ label: String) -> Bool {
        let n = " " + norm(label) + " "
        return ["search", "searchbar", "searchbox"].contains { n.contains(" " + $0 + " ") } || Words.holds(label, \.searchBox)
    }
    /// A box for writing to someone, by its name: "Message #search-team".
    static func isWriting(_ label: String) -> Bool {
        let l = RiskWords.spell(label) + " "
        if l.hasPrefix("search ") { return false }
        return label.contains { "#＃@".contains($0) } || Words.writing.contains { l.hasPrefix(RiskWords.spell($0) + " ") } || Words.writingHolds.contains { l.contains(RiskWords.spell($0)) }
    }
    /// A browser's own address bar, by a name nothing else has.
    static func isBar(_ label: String) -> Bool {
        let l = " " + RiskWords.spell(label) + " "
        return Words.bars.contains { let b = RiskWords.spell($0); return RiskWords.isJoined(b) ? l.contains(b) : l.contains(" " + b + " ") }
    }
    /// It may be a browser's address bar. A form's "Email address" too, so this never decides whether Return asks.
    static func isAddress(_ label: String) -> Bool { norm(label).contains("address") || Words.holds(label, \.addressBar) }

    /// Text may only be typed if the user actually said it. Keeps words on a web page from steering what gets entered.
    public static func wasSaid(_ text: String, in request: String) -> Bool {
        let t = norm(text)
        if !t.isEmpty, (" " + norm(request) + " ").contains(" " + t + " ") { return true }
        // Japanese, Korean and Chinese put no spaces around it: "牛乳" was said in "牛乳と入力して". One character is too little to tell.
        let p = Words.plain(text)
        return RiskWords.isJoined(p) && p.count > 1 && Words.plain(request).contains(p)
    }

    /// Whether a text says these words: whole ones, so "Sent" isn't in "Presentation" and "0 errors" isn't in "10 errors".
    /// Capitals, accents and the kind of space, quote or line break don't matter.
    static func says(_ text: String, _ words: String) -> Bool {
        func even(_ s: String) -> String { s.map { $0.isWhitespace ? " " : "’‘ʼ`".contains($0) ? "'" : "“”„‟«»".contains($0) ? "\"" : String($0) }.joined().split(separator: " ").joined(separator: " ") }
        let t = even(text), w = even(words)
        guard !w.isEmpty else { return false }
        func apart(_ inside: Character?, _ outside: Character?) -> Bool {
            guard let a = inside, let b = outside, a.isLetter || a.isNumber, b.isLetter || b.isNumber else { return true }
            return RiskWords.isJoined(String(a)) || RiskWords.isJoined(String(b))
        }
        var from = t.startIndex
        while let r = t.range(of: w, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], range: from..<t.endIndex) {
            if apart(w.first, t[..<r.lowerBound].last), apart(w.last, t[r.upperBound...].first) { return true }
            from = t.index(after: r.lowerBound)
        }
        return false
    }

    /// A name that is only a number of something: "263 unread", "Non lus (12)", "未読263件", "99+". Works without a list of words,
    /// so in any language. "3D", "1st", "10:45", "$5" and "Episode 12" are not numbers of something.
    static func isCount(_ label: String) -> Bool {
        let s = label.replacingOccurrences(of: #" #\d+$"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespacesAndNewlines)
        let number = #"\p{Nd}{1,3}(?:[.,'’\u00A0\u202F ]\p{Nd}{2,3})*[.,'’\u00A0\u202F ]\p{Nd}{3}(?!\p{Nd})|\p{Nd}+"#
        guard let r = s.range(of: number, options: .regularExpression) else { return false }
        let before = String(s[..<r.lowerBound]), after = String(s[r.upperBound...]).replacingOccurrences(of: #"^\+"#, with: "", options: .regularExpression)
        let rest = before + " " + after
        if rest.contains(where: { $0.isNumber && $0.isASCII || $0.isCurrencySymbol || "%/#№°".contains($0) }) || rest.range(of: #"\p{Nd}"#, options: .regularExpression) != nil { return false }
        // Japanese, Chinese and Korean put the number anywhere and join a counting word to it. "第12集" is the twelfth, not twelve.
        if RiskWords.isJoined(RiskWords.spell(rest)) { return rest.count <= 20 && !["第", "제"].contains { before.hasSuffix($0) } }
        if after.first?.isLetter == true || before.last?.isLetter == true { return false }
        let words = rest.split(separator: " ").filter { $0.contains(where: \.isLetter) }.count
        // First, or set apart at the end: "Unread: 263".
        return words <= 4 && (before.allSatisfy { !$0.isLetter } || before.range(of: #"[:：(\[（]\s*$"#, options: .regularExpression) != nil)
    }

    /// Counts that stand in a row with a name of its own, like "263 unread" beside Inbox. They tell how many there are. Pressing one
    /// doesn't show, sort or filter anything, so they are no answer to "show unread messages". One whose number is asked for is.
    static func counts(in controls: [Control], for request: String) -> [Control] {
        let rows = controls.filter { ["Row", "Cell"].contains($0.role) && $0.frame.width > 0 && $0.frame.height > 0 }
        if rows.isEmpty { return [] }
        let said = Set(norm(request).split(separator: " ").map { Words.digit(String($0)) ?? numbers[String($0)] ?? String($0) })
        return controls.filter { c in
            guard ["Button", "Item", "Text", "Image"].contains(c.role), c.frame.width > 0, isCount(c.label) else { return false }
            if norm(c.label).split(separator: " ").contains(where: { $0.contains(where: \.isNumber) && said.contains(String($0)) }) { return false }
            let middle = CGPoint(x: c.frame.midX, y: c.frame.midY)
            guard let row = rows.filter({ $0.frame.contains(middle) }).min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return false }
            // A day in a calendar, or a song called "7 Rings": the row is named after it, so it is a name. "Monday, December 14" is named after its "14" too.
            let name = " " + norm(row.label) + " ", own = " " + norm(c.label) + " "
            return !(own.contains(where: \.isLetter) ? name.hasPrefix(own) : name.contains(own))
        }
    }

    /// Menu commands that a request names: "View > Filter > Unread" for "show unread messages". They are offered together with what is
    /// in the window, because a menu is otherwise only looked at when nothing in the window seems to fit, and something often does.
    /// Not one whose name is in the window already. Nor one that is hard to undo: "Edit > Delete" has the word, but isn't how to
    /// "delete this repository". Greyed-out ones too: an app in the background greys out nearly everything, and `wayTo` helps with the rest.
    ///
    /// Someone who asks to see something may mean anything in the View menu, whatever they call it: "marked" for "Flagged", or a word in
    /// another language than the app's. So then all of that is offered, and `Brain.choose` looks there before it looks at buttons.
    static func named(in menus: [Control], for request: String, beside controls: [Control]) -> [Control] {
        let views = asksToSee(request, beside: controls) ? menus.filter { isView($0) && (!sorts($0) || asksToSort(request)) && Risk.reason($0, request: request) == nil } : []
        if !views.isEmpty { return Array(views.prefix(80)) + spoken(in: menus.filter { !isView($0) }, for: request, beside: controls) }
        let spoken = spoken(in: menus, for: request, beside: controls)
        if !spoken.isEmpty || meansThisOne(request) || asksToDo(request, beside: controls) { return spoken }
        // "The ones I flagged" may mean the filter or the button that flags one. Offered both, and `strays` asks about the button.
        let buttons = controls.filter { $0.role == "Button" }
        return menus.filter { m in filters(m) && buttons.contains { alike(m.leaf, $0.leaf) } }
    }

    private static func spoken(in menus: [Control], for request: String, beside controls: [Control]) -> [Control] {
        let here = Set(controls.map { Words.plain($0.leaf) })
        let all = menus.filter { !here.contains(Words.plain($0.leaf)) && names($0.leaf, in: request) && Risk.reason($0, request: request) == nil }
        // "Sort by unread" also names the menu it is in, so it isn't "View > Filter > Unread".
        let exact = all.filter { $0.label.components(separatedBy: " > ").dropFirst().dropLast().contains { names($0, in: request) } }
        return Array((exact.isEmpty ? all : exact).prefix(8))
    }

    /// Whether a request is to see something ("show the flagged ones", "only unread"), not to do something. In any language, whatever the app's is.
    /// `beside` is what is in the window: "underline only the title" starts with the name of a button, so it isn't one.
    static func asksToSee(_ request: String, beside controls: [Control] = []) -> Bool { hasAWordForSeeing(request) && !asksToDo(request, beside: controls) }

    /// "Archive only this message", "flag it so I can see it later": a word for seeing is in it, but it asks to do something. Those are about the
    /// one thing that is open or chosen, before any word like "show", or they start with what to do.
    static func asksToDo(_ request: String, beside controls: [Control] = []) -> Bool {
        let r = RiskWords.spell(clean(request))
        if RiskWords.isJoined(r) { return meansThisOne(request) && !seeJoined.contains { !onlyJoined.contains($0) && Words.plain(r).contains($0) } }
        let words = r.split(separator: " ").map(String.init), rest = Array(words.drop { onlyWords.contains($0) })
        guard let first = rest.first, !questions.contains(first), !["view", "list", "display"].contains(first) else { return false }
        func sees(_ w: String) -> Bool { (seeWords.contains(w) && !onlyWords.contains(w)) || seeStarts.contains { w.hasPrefix($0) } }
        if sees(first) { return false }
        if doing.contains(first) || controls.contains(where: { $0.role == "Button" && first.count > 2 && Words.plain($0.leaf).hasPrefix(first) && !$0.leaf.contains(" ") }) { return true }
        guard meansThisOne(request), let this = words.firstIndex(where: { thisWords.contains($0) || $0.hasPrefix("dies") }) else { return false }
        // "Show me this", "let me see it", "diese Nachricht anzeigen", "इसे दिखाओ".
        if let see = words.firstIndex(where: sees), see < this, see < 4 { return false }
        if let last = words.last, ["anzeig", "anseh", "bekijk"].contains(where: last.hasPrefix) { return false }
        if words.suffix(3).contains(where: { w in ["दिखा", "देख"].contains { w.hasPrefix(RiskWords.spell($0)) } }) { return false }
        return true
    }
    private static let doing: Set = ["click", "press", "tap", "type", "write", "enter", "scroll", "set", "close", "turn", "add", "save", "switch", "start", "stop", "play", "send", "delete", "reply", "create", "make",
                                     "archive", "forward", "answer", "print", "share", "flag", "mark", "attach", "insert", "put", "move", "copy", "change", "remove", "rename", "underline",
                                     // The same in other languages, as somebody says it to LordMouse. Not "markierte" or "archivados", which say which ones.
                                     "antworte", "beantworte", "archiviere", "losche", "sende", "schicke", "drucke", "markiere", "teile", "kopiere", "verschiebe",
                                     "responde", "contesta", "archiva", "elimina", "borra", "envia", "manda", "imprime", "marca", "comparte", "copia", "mueve", "reenvia",
                                     "reponds", "repondez", "supprime", "envoie", "envoyez", "marque", "partage", "copie", "deplace", "transfere",
                                     "rispondi", "archivia", "cancella", "invia", "stampa", "contrassegna", "segna", "condividi", "sposta", "inoltra",
                                     "antwoord", "beantwoord", "archiveer", "verwijder", "stuur", "verstuur", "markeer", "deel", "kopieer", "verplaats",
                                     "responda", "arquive", "exclua", "apague", "envie", "mande", "imprima", "compartilhe", "mova", "encaminhe"]
    /// Words that only narrow something down, so they are in requests of both kinds.
    private static let onlyWords = Set(["only", "just", "nur", "solo", "solamente", "soltanto", "seulement", "uniquement", "juste", "alleen", "enkel", "somente", "apenas", "सिर्फ", "केवल", "बस"].map(RiskWords.spell))
    private static let onlyJoined: Set = ["だけ", "のみ", "只", "仅"]

    private static func hasAWordForSeeing(_ request: String) -> Bool {
        let r = RiskWords.spell(clean(request)), all = " " + RiskWords.spell(request) + " "
        if RiskWords.isJoined(r) {
            // Korean puts "only" at the end of a word: "읽지 않은 것만".
            return seeJoined.contains(where: Words.plain(r).contains) || r.split(separator: " ").contains { $0.count > 1 && $0.hasSuffix("만") }
        }
        let words = r.split(separator: " ").map(String.init)
        // "List my drafts", but not "add this to my list". And "só" in Portuguese, but not "so".
        // A question asks what there is: "which ones did I flag?" never means the button that flags one.
        // `clean` takes the "just" off "just the ones I marked".
        return ["view", "list", "display"].contains(words.first) || words.starts(with: ["the", "ones"]) || questions.contains(words.first ?? "") || words.contains { w in ["कौन", "किन", "कहां"].contains { w.hasPrefix($0) } } || norm(request).split(separator: " ").contains("só") || seePhrases.contains { all.contains(" " + $0 + " ") }
            || words.contains { w in seeWords.contains(w) || seeStarts.contains { w.hasPrefix($0) } }
    }
    private static let seeWords = Set(["show", "see", "only", "hide", "filter", "sehen", "nur", "ver", "solo", "solamente", "voir", "seulement", "uniquement", "juste", "sors", "sortir", "vedere", "soltanto",
                                       "toon", "zien", "bekijk", "bekijken", "alleen", "enkel", "verberg", "verbergen", "vediamo", "somente",
                                       "which", "welche", "welcher", "welches", "cuales", "cual", "quels", "quelles", "quel", "quelle", "quali", "quale", "welke", "quais", "qual", "apenas", "cadê", "सिर्फ", "केवल", "बस"].map(RiskWords.spell))
    private static let seeStarts = ["zeig", "anzeig", "anseh", "ausblend", "filter", "muestr", "mostr", "ensena", "ocult", "escond", "filtr", "affich", "montr", "sorsmoi", "ressor", "masqu", "nascond", "visuali", "exib",
                                    "दिखा", "देख", "छिपा", "छुपा", "फिल्टर"].map(RiskWords.spell)
    private static let questions: Set = ["what", "where", "who", "was", "wo", "que", "donde", "qu", "ou", "cosa", "dove", "dov", "wat", "waar", "onde"]
    private static let seePhrases = ["o que", "tirami fuori", "bring up", "pull up", "just the", "just my", "a ver", "que les", "tira fuori", "pak de", "pak het", "haal de"]
    private static let seeJoined = ["見せ", "見た", "見る", "表示", "だけ", "のみ", "出して", "隠", "絞", "フィルタ", "一覧", "どれ", "どこ", "보여", "보고싶", "볼래", "볼수", "띄워", "숨겨", "필터", "어떤", "어디", "뭐", "什么", "显示", "看", "只", "仅", "找", "列出", "隐藏", "筛选", "过滤", "那些", "哪些"]

    /// Whether a request is about the one thing that is open or chosen: "flag this message", not "the messages I flagged".
    static func meansThisOne(_ request: String) -> Bool {
        var r = RiskWords.spell(request).replacingOccurrences(of: "ce que", with: "").replacingOccurrences(of: "ce qui", with: "")      // "all that", in French
        for week in ["这周", "这个月", "这个星期"] { r = r.replacingOccurrences(of: week, with: "") }
        // "Only the ones from this week" isn't about one thing.
        r = r.replacingOccurrences(of: #"\b(?:this|dies\w*|est[ea]|cette|ce|questa|questo|deze|इस) (?:week|month|year|woche\w*|monat\w*|jahr\w*|semana|mes|ano|semaine|mois|annee|settimana|mese|anno|maand|हफ्ते|महीने)\b"#, with: "", options: .regularExpression)
        if RiskWords.isJoined(r) { return ["この", "これ", "这", "此"].contains(where: r.contains) || r.split(separator: " ").contains { ["이", "이거", "이걸", "이것", "지금"].contains($0) } }
        return r.split(separator: " ").contains { w in thisWords.contains(String(w)) || w.hasPrefix("dies") }
    }
    private static let thisWords = Set(["this", "it", "that", "este", "esta", "esto", "ese", "esa", "ce", "cet", "cette", "questo", "questa", "dit", "deze", "isto", "esse", "essa", "इस", "इसे", "यह", "इसको"].map(RiskWords.spell))

    /// Whether a command is in the View menu, as macOS and the big apps call it.
    static func isView(_ c: Control) -> Bool {
        guard c.isMenu, let menu = c.label.components(separatedBy: " > ").first else { return false }
        return viewMenus.contains(Words.plain(menu))
    }
    private static let viewMenus = Set(["View", "Darstellung", "Ansicht", "Visualización", "Ver", "Présentation", "Affichage", "Vista", "Visualizza", "Weergave", "Beeld", "Visualizar", "Visualização", "Exibir",
                                        "दृश्य", "表示", "보기", "显示", "视图", "查看"].map(Words.plain))

    /// What can show something: rows, tabs, links, switches and the View menu. A plain button does something, and so does a command in another
    /// menu ("Mark All Messages as Read"), unless `shows` says otherwise. All of it in a window with nothing but buttons, like Calculator's.
    static func showing(_ controls: [Control]) -> [Control] {
        let views = controls.filter(isView), all = controls.filter { !acts($0) || shows($0, views) }
        return all.allSatisfy(\.isMenu) && controls.contains { !$0.isMenu } ? controls : all
    }
    private static func acts(_ c: Control) -> Bool { c.role == "Button" || (c.isMenu && !isView(c)) }
    /// It says that it shows something ("Show PIN"), or it is named after a menu inside the View menu ("Filter", as in "View > Filter > Unread").
    private static func shows(_ c: Control, _ views: [Control]) -> Bool {
        asksToSee(c.leaf) || views.contains { $0.label.components(separatedBy: " > ").dropFirst().dropLast().map(Words.plain).contains(Words.plain(c.leaf)) }
    }

    /// What a request to see something names. One thing: that is it, without asking a model, which often says that nothing fits.
    /// More than one: those for the model to choose from. A row or tab counts by its first words ("Sent", "Dana Li" in "Dana Li, Quarterly
    /// budget"), and a command in the View menu by its whole name. `whole`: only what is named in full, not "Dana" alone.
    static func pointed(at controls: [Control], in request: String, whole: Bool = false) -> [Control] {
        // "View > Comments > Show" has the word, but "show the ruler" isn't about comments.
        let r = Words.plain(request), views = spoken(in: controls.filter { isView($0) && !saysOnlyShow($0.leaf) }, for: request, beside: [])
        let rows = controls.filter { ["Row", "Cell", "Item", "Tab", "RadioButton", "Link"].contains($0.role) }
        // "Sent #2" is the second thing called that, usually the cell in the same row.
        func bare(_ c: Control) -> String { c.leaf.replacingOccurrences(of: #" #\d+$"#, with: "", options: .regularExpression) }
        func title(_ c: Control) -> String { Words.plain(bare(c).components(separatedBy: CharacterSet(charactersIn: ",、，")).first ?? "") }
        func once(_ all: [Control]) -> [Control] { var seen = Set<String>(); return all.filter { seen.insert(Words.plain(bare($0))).inserted } }
        func exactly(_ name: String) -> Bool { RiskWords.isJoined(r) ? r.contains(name.replacingOccurrences(of: " ", with: "")) : (" " + r + " ").contains(" " + name + " ") }
        let named = once(rows.filter { let t = title($0); return t.count > (RiskWords.isJoined(t) ? 1 : 2) && (exactly(t) || names(t, in: request)) }) + views
        let sure = named.filter { exactly($0.isMenu ? Words.plain($0.leaf) : title($0)) }
        // A command that is named wins from a row or a link with that name, which may be anybody's: links in an email are on the list too.
        let commands = sure.filter(\.isMenu)
        if !commands.isEmpty { return commands }
        if whole || !named.isEmpty { return sure.isEmpty ? named : sure }
        // "Dana's email", "the designers" for "Design team": the first word of a name. Any word would do too much: "the" is in "Take the survey".
        let asked = r.split(separator: " ").map(String.init).filter { $0.unicodeScalars.count > 3 }
        return once(rows.filter { c in
            guard let w = title(c).split(separator: " ").first.map(String.init), !asksToSee(w) else { return false }
            return asked.contains { $0 == w || (w.unicodeScalars.count > 4 && $0.hasPrefix(w)) }
        })
    }

    private static func saysOnlyShow(_ name: String) -> Bool {
        let n = RiskWords.spell(name)
        if RiskWords.isJoined(n) { return seeJoined.contains(Words.plain(n)) }
        return n.split(separator: " ").allSatisfy { w in seeWords.contains(String(w)) || seeStarts.contains { w.hasPrefix($0) } }
    }

    /// Whether a request has the first word of something's name with a capital, as names have: "Dana" in "show me Dana's email".
    static func isNamed(_ c: Control, in request: String) -> Bool {
        guard let first = Words.plain(c.leaf).split(separator: " ").first else { return false }
        return names(c.leaf.components(separatedBy: CharacterSet(charactersIn: ",、，")).first ?? "", in: request)
            || request.split { !$0.isLetter }.dropFirst().contains { $0.first?.isUppercase == true && Words.plain(String($0)) == first }
    }

    /// Whether a request is to open something, which may be a row: "open the email from Dana Li".
    static func asksToOpen(_ request: String) -> Bool { Words.find(request)?.say == .open || norm(clean(request)).hasPrefix("open ") || Words.plain(request).hasPrefix("打开") }

    /// `shortlist` for a request to see something: a long list of rows mustn't push the View menu out, because "ungelesene" shares no word with "Unread".
    static func keepingViews(_ showing: [Control], for request: String, limit: Int) -> [Control] {
        let views = showing.filter(isView)
        return shortlist(showing.filter { !isView($0) }, for: request, limit: max(20, limit - views.count)) + views
    }

    /// Whether a menu puts things in order. That shows nothing else than before, so it isn't an answer to "show the unread ones".
    static func sorts(_ c: Control) -> Bool { c.isMenu && c.label.components(separatedBy: " > ").dropFirst().contains(where: asksToSort) }
    static func asksToSort(_ request: String) -> Bool {
        let r = RiskWords.spell(request)
        if RiskWords.isJoined(r) { return ["順", "並べ", "並び", "정렬", "排序", "排列"].contains(where: Words.plain(r).contains) }
        return r.split(separator: " ").contains { w in sortStarts.contains { w.hasPrefix($0) } }
    }
    private static let sortStarts = ["sort", "arrange", "ordena", "ordene", "ordina", "trie", "classer", "सॉर्ट", "क्रम"].map(RiskWords.spell)

    /// Whether a pick is only a guess: the words asked for are on a count, which isn't an answer, and nothing ties the pick to them. In an
    /// app without a filter, "show unread messages" must not press Archive. "Filter" is tied to them by "View > Filter > Unread".
    static func strays(_ pick: Control, from request: String, counts: [Control], named: [Control]) -> Bool {
        // Asked to see something, and only what does something was left: "Flag" and "Archive" don't show the flagged messages.
        if acts(pick), asksToSee(request, beside: [pick]), named.contains(where: isView), !shows(pick, named.filter(isView)) { return true }
        // "The ones I flagged": the filter has nearly the name of the button that flags one, so which is meant isn't sure.
        if pick.role == "Button", !meansThisOne(request), !asksToDo(request, beside: [pick]), named.contains(where: { filters($0) && alike($0.leaf, pick.leaf) }) { return true }
        guard counts.contains(where: { sharesAWord($0.label, request) }) else { return false }
        // "New Message" isn't how to "show unread messages": to see something, only the count's own words tie a button to the request.
        let tied = acts(pick) && asksToSee(request, beside: [pick]) ? pick.leaf.split(separator: " ").contains { w in sharesAWord(String(w), request) && counts.contains { sharesAWord(String(w), $0.label) } } : sharesAWord(pick.leaf, request)
        if tied { return false }
        return !named.contains { $0.label.components(separatedBy: " > ").dropFirst().map(Words.plain).contains(Words.plain(pick.leaf)) }
    }

    /// "View > Filter > Flagged", as apps call that menu.
    static func filters(_ c: Control) -> Bool {
        isView(c) && c.label.components(separatedBy: " > ").dropFirst().dropLast().contains { p in ["filt", "फिल्टर", "フィルタ", "필터", "过滤", "筛选"].contains { RiskWords.spell(p).hasPrefix(RiskWords.spell($0)) } }
    }
    /// "Flag" and "Flagged", "Markeer" and "Gemarkeerd", "フラグを付ける" and "フラグ付き": one in the other, or the same beginning.
    static func alike(_ a: String, _ b: String) -> Bool {
        let a = Array(Words.plain(a).unicodeScalars), b = Array(Words.plain(b).unicodeScalars), short = min(a.count, b.count)
        guard short > 1 else { return false }
        let one = String(String.UnicodeScalarView(a)), other = String(String.UnicodeScalarView(b)), same = zip(a, b).prefix { $0 == $1 }.count
        return one.contains(other) || other.contains(one) || (same > 2 && same * 5 >= short * 3)
    }

    /// Whether a pick is asked about first, because it is only a guess. For the benchmark.
    public static func asksFirst(_ pick: Control, for request: String, in controls: [Control], menus: [Control]) -> Bool {
        strays(pick, from: request, counts: counts(in: controls, for: request), named: named(in: menus, for: request, beside: controls) + [pick])
    }

    /// What to press in the window instead of a menu command that is greyed out: the control with the name of the menu it is in.
    /// "View > Filter > Unread" only works once "Filter" is on. Not a switch that is on already, because pressing it turns it off.
    static func wayTo(_ c: Control, in controls: [Control]) -> Control? {
        guard c.isMenu, !c.enabled else { return nil }
        let menus = c.label.components(separatedBy: " > ").dropFirst().dropLast().map(Words.plain).filter { !$0.isEmpty }
        return controls.first { $0.enabled && $0.visible && ["Button", "MenuButton", "PopUpButton", "CheckBox", "Switch"].contains($0.role) && $0.value != "1" && menus.contains(Words.plain($0.label)) }
    }

    /// Whether every word of a name is in the request, give or take its ending: "Non lu" in "affiche les messages non lus".
    static func names(_ name: String, in request: String) -> Bool {
        let n = Words.plain(name), r = Words.plain(request)
        if RiskWords.isJoined(n) {
            // "읽지 않음" in "읽지 않은 메시지": all of it, or all but the last character of a longer name.
            return n.count > 1 && (r.contains(n) || (n.count > 3 && r.contains(n.dropLast())))
        }
        // Counted in letters and vowel signs, because Swift sees only two characters in "फ्लैग".
        let asked = r.split(separator: " ").map { Array($0.unicodeScalars) }, words = n.split(separator: " ").map { Array($0.unicodeScalars) }
        return words.contains { $0.count > 2 } && words.allSatisfy { w in
            asked.contains { q in
                if q == w || (w.count > 1 && q.starts(with: w) && q.count - w.count <= 2) { return true }
                let same = zip(q, w).prefix { $0 == $1 }.count
                return same >= 4 && same >= max(q.count, w.count) - 2
            }
        }
    }

    /// Keeps the list short enough for the on-device model, preferring names that share words with the request.
    public static func shortlist(_ controls: [Control], for request: String, limit: Int) -> [Control] {
        if controls.count <= limit { return controls }
        let words = Set(norm(request).split(separator: " ").map(String.init).filter { $0.count > 2 })
        // Without spaces between words, a name counts when it stands anywhere in the request, or shares a pair of characters with it.
        let joined = Words.plain(request), unspaced = RiskWords.isJoined(joined)
        func pairs(_ s: String) -> Set<String> { let c = Array(s); return c.count < 2 ? [] : Set((0..<(c.count - 1)).map { String(c[$0...($0 + 1)]) }) }
        let asked = unspaced ? pairs(joined) : []
        let scored = controls.enumerated().map { i, c -> (Int, Int) in
            let l = norm(c.label).split(separator: " ").map(String.init)
            let plain = c.role == "Text" || c.role == "Image"
            // What can be seen and pressed right now comes before anything further down the page, however well that matches.
            // The way past an ad or a box over the page is always worth listing, whatever was asked for.
            let base = !c.visible ? 0 : c.role == "Text" || !c.enabled ? 1 : 2
            let first = base + (base == 2 && isWayOut(c.label) ? 3 : 0) + (c.visible && c.enabled && !plain ? 20 : 0)
            if unspaced {
                let name = Words.plain(c.label)
                return (i, first + (name.count > 1 && joined.contains(name) ? 6 : min(3, pairs(name).intersection(asked).count)))
            }
            return (i, first + l.reduce(0) { s, w in s + (words.contains(w) ? 3 : words.contains { $0.hasPrefix(w) || w.hasPrefix($0) } ? 1 : 0) })
        }
        let keep = Set(scored.sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }.prefix(limit).map(\.0))
        return controls.enumerated().filter { keep.contains($0.offset) }.map(\.element)
    }
}

/// What needs a yes from the user first. Plain rules on purpose: a model never decides this.
public enum Risk {
    static let words = ["send", "delete", "remove", "trash", "bin", "erase", "pay", "buy", "purchase", "order", "checkout", "check out", "submit", "post", "publish",
        "reset", "sign out", "log out", "quit", "shut down", "restart", "uninstall", "transfer", "subscribe", "unsubscribe", "block", "merge", "discard",
        "dont save", "don t save", "empty", "close all", "turn off", "disable", "revert", "replace", "overwrite", "confirm", "donate", "withdraw", "format", "share", "junk",
        "reply all", "approve", "book now", "reject", "decline", "accept", "allow", "install", "forget",
        "deactivate", "go live", "exit"]
    /// "Exit Full Screen" leaves a way of looking at something, not the app.
    static let views: Set<String> = ["full", "fullscreen", "split", "picture", "reader", "slideshow", "presentation", "preview", "focus"]
    /// These end a program, or take the person away from what they are doing, so they ask at every setting. "Lock" only as the whole name: "Lock cells" is fine.
    static let ends = ["end task", "end process", "switch user", "login window", "hibernate"]
    private static func endsThings(_ n: String) -> Bool { n == "lock" || ends.contains { n == $0 || n.hasPrefix($0 + " ") } }

    /// Commands of two parts: the first starts the name, one of the others comes after it. "Clear All", "Start your free trial".
    /// "Book club" and "All Clear" on a calculator aren't commands to book or to clear something.
    static let pairs: [(first: [String], then: [String], reason: String)] = [
        (["clear"], ["history", "all", "everything", "data", "cookies"], "clear"),
        (["cancel"], ["subscription", "membership", "plan", "trial", "account", "booking", "reservation"], "unsubscribe"),
        (["close"], ["account"], "deactivate"),
        // As ⌘W does. "Close" on its own doesn't ask: it often shuts only a small box.
        (["close"], ["window", "windows", "tab", "tabs"], "close window"),
        (["start", "begin", "try"], ["trial"], "free trial"),
        (["place"], ["bid"], "place bid"),
        (["renew", "start"], ["subscription", "membership"], "subscribe"),
        (["book", "reserve"], ["a", "an", "it", "this", "your", "my", "now", "online", "table", "room", "flight", "flights", "hotel", "seat", "seats", "ticket", "tickets", "spot", "appointment"], "book now"),
    ]
    /// Words that count only when the name starts with them: "Upgrade to Pro", not "The best upgrade for your Mac".
    static let starts = ["upgrade": "upgrade", "repost": "repost", "retweet": "repost", "invite": "invite", "call": "call", "bel": "call", "chiama": "call"]
    /// Words that count only as the whole name, because in a longer one they are usually a thing: "Address Book".
    static let whole = ["book": "book now", "reserve": "book now", "bid": "place bid", "bid now": "place bid", "free trial": "free trial",
                        "voice call": "call", "video call": "call", "audio call": "call", "start call": "call", "start video call": "call", "dial": "call"]
    /// What starts like one of those and does nothing: "Call History", "Clear all filters".
    static let harmless = ["call history", "call log", "call logs", "call settings", "call details", "call of", "call forwarding", "call waiting", "call center", "call centre", "call for", "call to", "clear all filters", "bel air"]
    /// These open a box to write in, or a draft, and that needs no question. Once something is written there, they send it.
    static let answers = ["reply", "comment", "antworten", "kommentieren", "responder", "comentar", "répondre", "commenter", "जवाब दें", "टिप्पणी करें", "कमेंट करें", "rispondi", "commenta",
                          "返信", "コメント", "답장", "댓글", "antwoord", "beantwoord", "reageer", "reageren", "回复", "回覆", "评论", "評論", "留言", "转发", "轉發"].map(RiskWords.spell)
    /// Every reason there is, in English.
    static var reasons: Set<String> { Set(words + pairs.map(\.reason) + starts.values + whole.values + ["turn off", "end task"]) }

    private static func command(_ control: Control) -> String? {
        // "Book #2" is the second button called Book.
        let n = Language.norm(control.leaf.replacingOccurrences(of: #" #\d+$"#, with: "", options: .regularExpression)), w = n.split(separator: " ").map(String.init)
        guard let first = w.first, !harmless.contains(where: { (n + " ").hasPrefix($0 + " ") }) else { return nil }
        if let r = whole[n] { return r }
        if let p = pairs.first(where: { p in p.first.contains(first) && w.dropFirst().contains(where: p.then.contains) }) { return p.reason }
        // A reminder to "Call Sam" calls nobody: only what can be pressed as a command does.
        return ["Text", "Row", "Cell", "CheckBox"].contains(control.role) ? nil : starts[first]
    }
    /// "Submit payment", "Review and confirm payment", "Send money". The word before it says so: "Payment schedule" only shows one.
    private static func money(_ l: String) -> String? {
        let w = l.split(separator: " ").map(String.init)
        func has(_ things: Set<String>, after verbs: Set<String>, not next: Set<String> = []) -> Bool {
            w.indices.contains { i in things.contains(w[i]) && w[..<i].contains(where: verbs.contains) && !(i + 1 < w.count && next.contains(w[i + 1])) }
        }
        let other: Set<String> = ["method", "methods", "schedule", "process", "history", "reminder", "reminders", "options", "settings"]
        // Who approves a request for a payment pays. Who sends one asks somebody else to.
        if has(["payment", "payments"], after: ["confirm", "process", "authorize", "authorise", "approve", "finish", "finalize", "finalise"], not: other)
            || has(["payment", "payments"], after: ["submit", "make", "complete", "send", "schedule"], not: other.union(["request", "requests", "link", "links"])) { return "pay" }
        // It is charged again from then on. "Restart subscription service" is about a program.
        if let first = w.first, has(["subscription", "membership"], after: ["restart", "resume", "reactivate", "rejoin"], not: ["service", "services"]), ["restart", "resume", "reactivate", "rejoin"].contains(first) { return "subscribe" }
        return has(["money", "funds"], after: ["send", "wire", "move", "add"]) ? "transfer" : nil
    }
    static func isAnswer(_ label: String) -> Bool {
        let l = " " + RiskWords.spell(label) + " "
        return answers.contains { RiskWords.isJoined($0) ? l.contains($0) : l.contains(" " + $0 + " ") }
    }

    /// `written`: there are words in the box with the cursor, so "Reply" would send them.
    public static func reason(_ control: Control, request: String, written: @autoclosure () -> Bool = false) -> String? {
        if let ways = control.readings { let all = ways.compactMap { reason($0, request: request, written: written()) }; return Policy.weightiest(all) }
        let l = " " + Language.norm(control.leaf) + " "
        let staysOpen = l.split(separator: " ").drop { $0 != "exit" }.dropFirst().first.map { views.contains(String($0)) } ?? false
        // "Delete post" posts nothing.
        let deletes = control.leaf.range(of: #"^(?:delete|remove)(?: (?!and |then )\p{L}+){0,2} (?:post|call|share|invite)…?$"#, options: [.regularExpression, .caseInsensitive]) != nil
        let hits = words.filter { !(deletes && $0 == "post" || deletes && $0 == "share") && l.contains(" " + $0 + " ") && !($0 == "exit" && staysOpen) }.map { $0 == "bin" ? "trash" : $0 } + [RiskWords.reason(control.leaf), command(control), money(l)].compactMap { $0 }
            + (endsThings(l.trimmingCharacters(in: .whitespaces)) ? ["end task"] : [])
        // "Empty Trash" is both: see `Policy.weightiest`.
        let why = Policy.weightiest(hits)
        // "Approve and reply" and "Reply and delete" send what is written there, too. "Delete comment" doesn't.
        let first = RiskWords.spell(control.leaf).split(separator: " ").first.map(String.init) ?? ""
        if why.map({ ["approve", "confirm", "accept", "allow", "reject", "decline"].contains($0) || (!Policy.paying.contains($0) && !RiskWords.isJoined(first) && answers.contains(first)) }) ?? true,
           !control.isField, isAnswer(control.leaf), written() { return "send" }
        if let why { return why }
        // In Dutch, "Stop Mail" in the Mail menu is Quit.
        if control.isMenu, let menu = control.label.components(separatedBy: " > ").first, Language.norm(control.leaf) == "stop " + Language.norm(menu) { return "quit" }
        // "Turn it off" aimed at a switch that is on.
        if ["CheckBox", "Switch"].contains(control.role), control.value == "1",
           Language.norm(request).range(of: #"\b(?:off|disable|stop)\b"#, options: .regularExpression) != nil || Language.turns(request) == false || Words.any({ $0.off }, in: request) { return "turn off" }
        return nil
    }
}
