import Foundation

/// What the plainest commands mean: "next tab", "scroll down a bit", "volume to 40", "minimize". Rules only, no model, so it takes
/// no time and always does the same thing. A command counts only when every word of it is understood, so "scroll down to the
/// prices" and "close tab 3" are left to the AI. The app's `QuickHands` carries them out.
public struct Quick: Equatable, Sendable {
    public enum Way: String, Sendable {
        case up, down, left, right
        init?(said: String) {
            switch said {
            case "up", "upward", "upwards": self = .up
            case "down", "downward", "downwards": self = .down
            case "left", "leftward", "leftwards": self = .left
            case "right", "rightward", "rightwards": self = .right
            default: return nil
            }
        }
        /// One step that way: right and down are positive, as Accessibility measures the screen.
        public var x: Int { self == .left ? -1 : self == .right ? 1 : 0 }
        public var y: Int { self == .up ? -1 : self == .down ? 1 : 0 }
    }
    /// How far to scroll. `turns`: steps of the wheel. `screens`: percent of what the window shows.
    public enum Far: Equatable, Sendable { case little, usual, lot, turns(Int), screens(Int) }
    public enum Speed: String, Sendable { case slow, usual, fast }
    /// `recent`: the one used before this one.
    public enum Tab: Equatable, Sendable { case next, previous, at(Int), last, recent, new, close, reopen }

    /// Where a window or the pointer goes.
    public enum Place: Sendable {
        case left, right, top, bottom, middle, topLeft, topRight, bottomLeft, bottomRight, otherScreen
        init?(said: String) {
            switch said {
            case "left": self = .left
            case "right": self = .right
            case "top", "up": self = .top
            case "bottom", "down": self = .bottom
            case "center", "centre", "middle": self = .middle
            case "top left", "upper left": self = .topLeft
            case "top right", "upper right": self = .topRight
            case "bottom left", "lower left": self = .bottomLeft
            case "bottom right", "lower right": self = .bottomRight
            default:
                guard ["screen", "monitor", "display"].contains(where: { said.hasSuffix($0) }) else { return nil }
                self = .otherScreen
            }
        }
    }
    public enum Do: Equatable, Sendable { case minimize, maximize, restore, close, quit, move(Place) }
    public enum Button: String, Sendable { case left, right, middle }
    /// A command that leaves out where to or how much: asked back in a few words, and the next words may be only the answer.
    public enum Unsure: String, CaseIterable, Sendable { case volume, window, pointer, drag }

    public enum Act: Equatable, Sendable {
        case scroll(Way, Far)
        case edge(top: Bool)
        /// Goes on until it is stopped. No way: on as before.
        case glide(Way?, Speed?)
        case halt
        case tab(Tab)
        /// Points out of 100, up or down.
        case volume(Int)
        case level(Int)
        /// The whole Mac: off, on, or the other of the two.
        case sound(Bool?)
        /// The window in use, or that of an app that was named.
        case window(Do, String?)
        /// The app with this name, if it is open.
        case front(String)
        /// The app used before this one.
        case back
        /// The window used before this one, also of the same app.
        case backWindow
        case click(Button, Int)
        /// The pointer, by so many points.
        case point(Way, Int)
        case pointAt(Place)
        case drag(Way, Int)
        /// Keys, or "mouse"; and for how many seconds, if that was said.
        case hold([String], Int?)
        case release
        case which(Unsure)
    }

    public var act: Act, times = 1
    public init(_ act: Act, times: Int = 1) { self.act = act; self.times = times }

    // MARK: the words

    /// How much louder or quieter "a bit", nothing and "a lot" are, and how far the pointer goes.
    private static let loudness = [5, 10, 25], distance = [30, 120, 400]
    /// The most of anything in one command.
    private static let most = 20

    private static let small = "slightly|little|little bit|bit|tiny bit|tad|touch|smidge|gently"
    private static let big = "lot|lots|far|way|much|more|further|farther|big"

    private static func amount(_ s: String) -> Int {
        if ["", "more", "further", "farther"].contains(s) { return 1 }
        return small.components(separatedBy: "|").contains(s) ? 0 : 2
    }

    private static let nothing: Set<String> = ["the", "my", "a", "an", "please", "current", "now", "just"]
    /// What "this" may stand before without meaning a thing of its own: "this tab" is the tab, but "move this" is about something in the app.
    private static let parts: Set<String> = ["window", "windows", "tab", "tabs", "page", "app", "application", "program", "screen", "document", "file", "list", "site", "website", "article", "chat", "mac", "pc", "computer", "laptop"]
    /// Takes these words out where one of those comes right after them.
    private static func drop(_ what: Set<String>, before of: Set<String>, _ words: [String]) -> [String] {
        words.enumerated().filter { i, w in !(what.contains(w) && i + 1 < words.count && of.contains(words[i + 1])) }.map { $0.element }
    }

    /// The words of a command in one spelling: small letters, numbers as digits, "%" as a word, and without the words that change nothing.
    static func plain(_ said: String) -> String {
        let whole = Language.clean(said).replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        let n = Language.norm(whole.replacingOccurrences(of: "%", with: " percent "))
        let sounds = #"^(?:(?:um|uh|er|hmm|so|alright|all right|and|then|also) )+"#
        let s = Language.clean(n.replacingOccurrences(of: sounds, with: "", options: .regularExpression))
        var words = s.split(separator: " ").map(String.init).filter { !nothing.contains($0) }
        // "The browser tab" is the tab. "The browser window" isn't the window in use, which may be another app's.
        words = drop(["browser", "browsers"], before: ["tab", "tabs", "page"], words)
        words = drop(["this"], before: parts, words)
        return numbers(words).joined(separator: " ")
    }

    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve", "thirteen", "fourteen",
                               "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
    private static let tens = ["twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]

    /// "twenty five" as "25".
    private static func numbers(_ words: [String]) -> [String] {
        var out: [String] = [], i = 0
        while i < words.count {
            let w = words[i]
            i += 1
            if let t = tens.firstIndex(of: w) {
                var n = (t + 2) * 10
                if i < words.count, let more = ones.firstIndex(of: words[i]), (1..<10).contains(more) { n += more; i += 1 }
                out.append(String(n))
            } else if w == "hundred" {
                if let last = out.last, let n = Int(last), n < 10 { out[out.count - 1] = String(n * 100) } else { out.append("100") }
            } else if let n = ones.firstIndex(of: w) { out.append(String(n)) }
            else { out.append(w) }
        }
        return out
    }

    // MARK: the rules

    /// A command that fits one of the rules, and the parts of it that have a name there.
    private struct Match {
        let said: String, found: NSTextCheckingResult, names: Set<String>
        /// Empty when that part isn't in it.
        func part(_ name: String) -> String {
            guard names.contains(name), let r = Range(found.range(withName: name), in: said) else { return "" }
            return String(said[r])
        }
        func callAsFunction(_ name: String) -> String { part(name) }
        /// Whichever of several parts with the same meaning took part.
        func either(_ names: String...) -> String { names.map(part).first(where: { !$0.isEmpty }) ?? "" }
        func way(_ names: String...) -> Way? { names.compactMap { Way(said: part($0)) }.first }
    }

    private struct Rule {
        let words: NSRegularExpression, names: Set<String>, make: (Match) -> Act?
        init(_ pattern: String, _ make: @escaping (Match) -> Act?) {
            words = try! NSRegularExpression(pattern: pattern)
            let all = Rule.name.matches(in: pattern, range: NSRange(pattern.startIndex..., in: pattern))
            names = Set(all.compactMap { m in Range(m.range(at: 1), in: pattern).map { String(pattern[$0]) } })
            self.make = make
        }
        private static let name = try! NSRegularExpression(pattern: #"\(\?<([a-z0-9]+)>"#)
        func act(_ said: String) -> Act? {
            guard let m = words.firstMatch(in: said, range: NSRange(said.startIndex..., in: said)) else { return nil }
            return make(Match(said: said, found: m, names: names))
        }
    }

    private static let until = "(?: (?:until|till) (?:i|you) .*(?:stop|enough))?"
    private static let ways = "up|down|left|right|upwards?|downwards?"
    private static let go = "(?:(?:go|switch|move|change|jump|flip|skip|take me|get me|show me) (?:over )?(?:back )?(?:to )?)?"
    private static let which = "window|app|application|program|screen|it|this"
    private static let vol = "(?:system |mac |pc |computer |master )?(?:volume|sound|audio)(?: level)?"
    private static let place = "(?:top|upper|bottom|lower) (?:left|right)|left|right|top|bottom|up|down|cent(?:er|re)|middle|(?:other|next|another|external) (?:screen|monitor|display)"
    private static let key = "control|ctrl|option|alt|shift|space|spacebar|up|down|left|right|w|a|s|d"
    private static let everything = "(?: (?:system|mac|pc|computer|laptop|sound|audio|volume|speakers?|everything|all sounds?|system (?:volume|sound|audio)))?"
    private static let ordinals = ["first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth"]

    /// Each command's words, with what it does. The words are the ones `plain` leaves. One call for each, so the compiler takes them one by one.
    private static let rules: [Rule] = {
        var all: [Rule] = []
        func add(_ pattern: String, _ make: @escaping (Match) -> Act?) { all.append(Rule(pattern, make)) }

        // MARK: scrolling
        add(#"^(?:scroll|page|go|slide) (?:page )?(?:(?<a>\#(small)|\#(big)) )?(?<way>\#(ways))(?: page)?(?: (?<b>\#(small)|\#(big)))?$"#) { c in
            guard let way = c.way("way") else { return nil }
            // "Go left" is about something else.
            if way != .up, way != .down, !c.said.hasPrefix("scroll") { return nil }
            let far: [Far] = [.little, .usual, .lot]
            return .scroll(way, far[amount(c.either("a", "b"))])
        }
        add(#"^(?<a>\#(small)) (?<way>up|down)$|^(?<way2>up|down) (?<b>\#(small))$"#) { c in c.way("way", "way2").map { Act.scroll($0, .little) } }
        add("^scroll (?:some )?more$") { _ in .scroll(.down, .usual) }
        let units = "pages?|screens?|screenfuls?|lines?|notch(?:es)?|steps?|clicks?"
        add(#"^(?:scroll|go) (?<way>\#(ways)) (?:by )?(?<n>\d+) (?<of>\#(units))$|^(?:scroll|go) (?:by )?(?<n2>\d+) (?<of2>\#(units)) (?<way2>\#(ways))$"#) { c in
            guard let way = c.way("way", "way2"), let n = Int(c.either("n", "n2")), (1...50).contains(n) else { return nil }
            let of = c.either("of", "of2")
            if of.hasPrefix("page") || of.hasPrefix("screen") { return .scroll(way, .screens(min(n, 20) * 100)) }
            return .scroll(way, .turns(of.hasPrefix("line") ? (n + 2) / 3 : n))
        }
        add(#"^scroll (?:(?<way>\#(ways)) half(?: page| screen)?|half (?:page|screen) (?<way2>\#(ways)))$"#) { c in c.way("way", "way2").map { Act.scroll($0, .screens(50)) } }
        add("^(?:(?:scroll|go|jump|take me|get me|page) )?(?:all way )?(?:back )?to (?:very )?(?<to>top|bottom)(?: of (?:page|document|file|list|site|website|screen|article|chat))?$") { c in .edge(top: c("to") == "top") }
        add("^(?:scroll|go|jump|take me) (?:all way )?(?:back )?to (?:very )?(?<to>end|start|beginning) of (?:page|document|file|list|article)$|^scroll to (?:very )?(?<to2>end|start|beginning)$") { c in .edge(top: c.either("to", "to2") != "end") }
        add("^(?:scroll|go) all way (?<to>up|down)$|^(?:scroll|go) (?<to2>up|down) all way$|^(?:page|very) (?<to3>top|bottom)$") { c in .edge(top: c.either("to", "to2") == "up" || c("to3") == "top") }
        // Until it is stopped.
        add(#"^(?:auto ?scroll|(?:keep(?: on)?|continue|start|carry on|go on|begin) scroll(?:ing)?|scroll(?:ing)? (?:continuously|nonstop|non stop|forever|automatically))(?: (?<way>up|down))?(?: (?<how>slowly|slow|fast|quickly|faster|slower))?(?: page)?\#(until)$"#, glide)
        add(#"^scroll (?<way>up|down) (?:continuously|nonstop|non stop|forever|automatically)(?: (?<how>slowly|slow|fast|quickly))?\#(until)$"#, glide)
        add(#"^scroll(?: (?<way>up|down))?(?: page)? (?:slowly|slow)(?: (?<way2>up|down))?\#(until)$|^slowly scroll(?: (?<way3>up|down))?\#(until)$"#) { c in .glide(c.way("way", "way2", "way3") ?? .down, .slow) }
        add("^scroll(?: (?<way>up|down))? (?:until|till) (?:i|you) .*(?:stop|enough)$", glide)
        add("^scroll (?<how>faster|slower)$", glide)
        add("^(?:stop|end|quit|halt) (?:auto ?)?scroll(?:ing)?$|^(?:dont|do not) scroll$") { _ in .halt }

        // MARK: tabs
        add(#"^\#(go)(?:next|following) tab(?: over)?$|^tab (?:right|forward|forwards)$|^\#(go)tab (?:to|on) right$|^\#(go)(?:another|different|other) tab$|^(?:switch|change|cycle|flip) (?:between )?tabs?$|^(?:go|move) (?:1 tab right|right 1 tab|forward 1 tab|1 tab forward|to right tab)$"#) { _ in .tab(.next) }
        add(#"^\#(go)(?:previous|prev|prior|preceding) tab$|^tab (?:left|back|backward|backwards)$|^\#(go)tab (?:to|on) left$|^(?:go|move) (?:1 tab left|left 1 tab|back 1 tab|1 tab back|to left tab)$"#) { _ in .tab(.previous) }
        let turn = "(?:(?:go|switch|move|change|jump|open|select|show|take me)(?: me)? (?:to )?)?"
        add(#"^\#(turn)tab (?:number |no )?(?<n>\d+)$|^\#(turn)(?<o>1st|2nd|3rd|[4-9]th|\#(ordinals.joined(separator: "|"))) tab$"#) { c in
            let o = c("o")
            guard let n = Int(c("n")) ?? ordinals.firstIndex(of: o).map({ $0 + 1 }) ?? Int(o.prefix(1)), (1...99).contains(n) else { return nil }
            return .tab(.at(n))
        }
        add(#"^\#(go)(?:last|final|rightmost) tab$"#) { _ in .tab(.last) }
        add(#"^\#(go)(?:last|most recent|recent|recently|previously|previous|most recently) (?:active|used|viewed|visited|open|selected) tab$|^\#(go)most recent tab$|^\#(go)(?:tab )?(?:i was (?:on|in|at|using|looking at)(?: before)?|before) ?tab?$|^\#(go)tab i was (?:on|in|at|using|looking at)(?: before)?$"#) { c in
            c.said.contains("tab") ? .tab(.recent) : nil
        }
        add("^(?:(?:open|create|make|start|add|launch|give me|get me) )?(?:(?:blank|empty|fresh|brand) )?new (?:(?:blank|empty) )?tab$|^(?:open|add|create) (?:another|1 more|blank|empty) tab$") { _ in .tab(.new) }
        add("^(?:close|shut|exit|kill|close down)(?: out)? tab$") { _ in .tab(.close) }
        add("^(?:reopen|re open|restore|bring back|get back|recover|undo closing|undo close|open again)(?: (?:last|previous|most recent|recent|recently|that|1))*(?: closed)? tab(?: (?:again|i (?:just |last )?closed|that i (?:just |last )?closed|back))?$|^open (?:(?:last|previous|most recent|recently|most recently) )+closed tab(?: again)?$|^open (?:last )?tab i (?:just |last )?closed$|^open closed tab(?: again)?$") { _ in .tab(.reopen) }

        // MARK: sound
        add(#"^(?:increase|raise|turn up|up|boost|bump up|crank up) \#(vol)(?: (?<much>\#(small)|\#(big)))?(?: by)?(?: (?<n>\d+)(?: percent| points)?)?$|^(?:(?:turn|put|bring|crank|move|make) )?\#(vol) up(?: (?<much2>\#(small)|\#(big)))?(?: by)?(?: (?<n2>\d+)(?: percent| points)?)?$"#) { c in louder(c, 1) }
        add(#"^(?:decrease|reduce|lower|turn down|down|drop|cut) \#(vol)(?: (?<much>\#(small)|\#(big)))?(?: by)?(?: (?<n>\d+)(?: percent| points)?)?$|^(?:(?:turn|put|bring|move|make) )?\#(vol) down(?: (?<much2>\#(small)|\#(big)))?(?: by)?(?: (?<n2>\d+)(?: percent| points)?)?$"#) { c in louder(c, -1) }
        add(#"^(?<much>\#(small)|lot|much) (?<how>louder|quieter|softer)$|^(?:make it )?(?<how2>louder|quieter) (?<much2>\#(small)|lot)$|^make it (?<much3>\#(small)|lot|much) (?<how3>louder|quieter|softer)$"#) { c in
            let by = loudness[amount(c.either("much", "much2", "much3"))]
            return .volume(c.either("how", "how2", "how3") == "louder" ? by : -by)
        }
        // Turned up and down like the volume. "Cut the video", "move the video down" and "set the music to 40" are about something else.
        let by = #"(?: (?<much>\#(small)|\#(big)))?(?: by)?(?: (?<n>\d+)(?: percent| points)?)?$"#, by2 = by.replacingOccurrences(of: "<much>", with: "<much2>").replacingOccurrences(of: "<n>", with: "<n2>")
        add("^(?:(?:increase|raise) (?:music|song)|(?:turn|crank|bump) up (?:music|song|video))" + by + "|^(?:turn|bring|crank) (?:music|song|video) up" + by2) { c in louder(c, 1) }
        add("^(?:(?:decrease|reduce|lower) (?:music|song)|turn down (?:music|song|video))" + by + "|^(?:turn|bring) (?:music|song|video) down" + by2) { c in louder(c, -1) }
        add("^(?:make it |turn it )?(?<how>louder|quieter|softer)$") { c in .volume(c("how") == "louder" ? loudness[1] : -loudness[1]) }
        add(#"^(?:set|turn|put|change|make|bring|raise|increase|lower|decrease|reduce|turn up|turn down|drop) \#(vol) (?:up |down )?(?:to|at) (?<n>\d+)(?: percent)?$|^\#(vol) (?:to |at )?(?<n2>\d+)(?: percent)?$|^(?<n3>\d+) percent \#(vol)$"#) { c in
            guard let n = Int(c.either("n", "n2", "n3")), n <= 100 else { return nil }
            return .level(n)
        }
        add(#"^(?:(?:set|turn|put|change|make|bring) )?\#(vol) (?:up |down )?(?:to |at |on )?(?:all way )?(?<to>maximum|max|full|highest|minimum|min|lowest|half|up all way|down all way|all way up|all way down)$|^(?:turn (?<up>up|down) )?\#(vol) all way(?: (?<up2>up|down))?$|^(?:set |turn |put )?(?:to )?(?<to2>maximum|max|full|highest|minimum|min|lowest|half) \#(vol)$"#) { c in
            let to = c.either("to", "to2", "up", "up2")
            if to.isEmpty { return nil }
            return .level(to == "half" ? 50 : to.contains("down") || ["minimum", "min", "lowest"].contains(to) ? 0 : 100)
        }
        add(#"^mute\#(everything)$|^(?:turn|switch) off (?:sound|audio|volume)$|^(?:turn|switch) (?:sound|audio|volume) off$|^silence (?:mac|pc|computer|laptop)$|^(?:sound|volume|audio) off$"#) { _ in .sound(false) }
        add(#"^un ?mute\#(everything)$|^(?:turn|switch) (?:back )?on (?:sound|audio|volume)$|^(?:turn|switch) (?:sound|audio|volume) (?:back )?on$|^(?:sound|volume|audio) (?:back )?on$"#) { _ in .sound(true) }
        add("^(?:toggle (?:mute|sound|audio)|mute toggle|mute (?:or|and|slash) unmute|mute unmute)$") { _ in .sound(nil) }
        add(#"^(?:change |adjust |set |turn )?\#(vol)$"#) { c in c.said.contains("sound") || c.said.contains("audio") ? nil : .which(.volume) }

        // MARK: windows
        add(#"^minimi[sz]e(?: (?:\#(which)))?$|^hide (?:window|app|application)$|^(?:put|send) (?:window|app) (?:away|down)$"#) { _ in .window(.minimize, nil) }
        add(#"^maximi[sz]e(?: (?:\#(which)))?$|^make (?:window|app) (?:full size|fullsize|maximum|maximi[sz]ed)$"#) { _ in .window(.maximize, nil) }
        add(#"^(?:restore|unmaximi[sz]e|un maximi[sz]e|unminimi[sz]e|un minimi[sz]e|restore down)(?: (?:\#(which)))?(?: size)?$|^(?:bring|get) (?:window|app) back$|^bring back (?:window|app)$"#) { c in
            ["restore it", "restore this"].contains(c.said) || c.said.hasSuffix("screen") ? nil : .window(.restore, nil)
        }
        // On a Mac an app goes on without a window, so quitting it is something else than closing that.
        add("^(?:exit|quit) (?:app|application|program)$") { _ in .window(.quit, nil) }
        add("^(?:close|exit|quit|shut) (?:window|app|application|program)$") { _ in .window(.close, nil) }
        // "Move it to the left" is about a picture or a card as often as about the window. Only windows are snapped.
        add(#"^(?:(?:move|snap|put|dock|send|shift|throw|tile|place) (?:window|app)|(?:snap|dock|tile) (?:it|this)) (?:over )?(?:to |on |in |at |into )?(?<to>\#(place))(?: (?:half|side|edge|corner))?(?: of screen)?$|^(?:snap|dock|tile) (?:to )?(?<to2>\#(place))$|^cent(?:er|re) window$"#) { c in
            let to = c.either("to", "to2")
            return (to.isEmpty ? Place.middle : Place(said: to)).map { Act.window(.move($0), nil) }
        }
        add("^(?:move|shift|snap) (?:window|app)$") { _ in .which(.window) }
        add("^(?:(?:go|switch|move|change|jump|flip|take me)(?: over)?(?: back)? (?:to )?)?(?:previous|prev|last|last used|other) (?:app|application|window|program)$|^(?:switch|change|swap|toggle) (?:apps?|applications?|windows?|programs?)$|^(?:go|switch|move) (?:back )?to (?:app|window|application|program) i was (?:in|on|using)(?: before)?$|^(?:alt|command|cmd) tab$|^(?:(?:go|switch|move) to )?next (?:app|application|window|program)$") { c in c.said.contains("window") ? .backWindow : .back }

        // MARK: pointer and mouse buttons
        add("^(?:left )?(?:mouse )?click(?: (?:mouse|mouse button|left mouse button|once))?$|^press (?:left )?mouse button$") { _ in .click(.left, 1) }
        add("^double ?click(?: (?:here|there|mouse))?$|^click (?:twice|2 times)$") { _ in .click(.left, 2) }
        add("^triple ?click(?: (?:here|there|mouse))?$|^click 3 times$") { _ in .click(.left, 3) }
        add("^right ?(?:mouse )?click(?: (?:here|there|mouse))?$|^click right(?: mouse button)?$|^press right mouse button$") { _ in .click(.right, 1) }
        add("^middle ?(?:mouse )?click(?: (?:here|there))?$") { _ in .click(.middle, 1) }
        let mouse = "(?:mouse|pointer|cursor|mouse (?:pointer|cursor))"
        add(#"^(?:move|nudge|push|shift) \#(mouse) (?:to )?(?:(?<much>\#(small)|\#(big)) )?(?<way>up|down|left|right)(?: (?<much2>\#(small)|\#(big)))?(?: by)?(?: (?<n>\d+)(?: pixels?)?)?$|^(?:move|nudge) \#(mouse) (?:by )?(?<n2>\d+) (?:pixels? )?(?<way2>up|down|left|right)$|^(?:mouse|pointer|cursor) (?<way3>up|down|left|right)$"#) { c in
            guard let way = c.way("way", "way2", "way3") else { return nil }
            // "Mouse up" and "mouse down" are about its button.
            if c.said == "mouse up" { return .release }
            if c.said == "mouse down" { return .hold(["mouse"], nil) }
            return far(c).map { Act.point(way, $0) }
        }
        add(#"^(?:move|put|send|bring) \#(mouse) (?:to|in|at|into) (?<to>(?:top|upper|bottom|lower) (?:left|right)|cent(?:er|re)|middle|(?:left|right|top|bottom) (?:edge|side))(?: corner)?(?: of (?:screen|window))?$|^cent(?:er|re) (?:mouse|pointer|cursor)$"#) { c in
            let to = c("to").replacingOccurrences(of: " (?:edge|side)$", with: "", options: .regularExpression)
            return (to.isEmpty ? Place.middle : Place(said: to)).map { Act.pointAt($0) }
        }
        add(#"^move \#(mouse)$"#) { _ in .which(.pointer) }
        add(#"^drag (?:it |mouse )?(?:to )?(?:(?<much>\#(small)|\#(big)) )?(?<way>up|down|left|right)(?: (?<much2>\#(small)|\#(big)))?(?: by)?(?: (?<n>\d+)(?: pixels?)?)?$|^drag (?:it )?(?:by )?(?<n2>\d+) (?:pixels? )?(?<way2>up|down|left|right)$"#) { c in
            guard let way = c.way("way", "way2"), let n = far(c) else { return nil }
            return .drag(way, n)
        }
        add("^drag(?: and drop)?$") { _ in .which(.drag) }

        // MARK: held keys
        add(#"^(?:hold(?: down)?|press and hold|keep holding|keep pressing) (?<k>(?:\#(key))(?: (?:and )?(?:\#(key)))*)(?: keys?| arrow| arrow key| bar)*(?: down)?(?: for (?<n>\d+) seconds?)?$"#, hold)
        add(#"^keep (?<k>(?:\#(key))(?: (?:and )?(?:\#(key)))*)(?: keys?| arrow| arrow key| bar)* (?:pressed|held|down)(?: down)?(?: for (?<n>\d+) seconds?)?$"#, hold)
        add(#"^(?:hold(?: down)?|press and hold) (?:left )?mouse(?: button)?(?: down)?(?: for (?<n>\d+) seconds?)?$|^(?:start|begin) dragging$"#) { c in .hold(["mouse"], Int(c("n"))) }
        add(#"^(?:release|let go(?: of)?|unhold|stop holding)(?: (?:it|everything|all|keys?|all keys|mouse|mouse button|left mouse button|(?:\#(key))(?: (?:and )?(?:\#(key)))*(?: key| keys)?))?$|^stop dragging$"#) { _ in .release }

        // Whole commands in the other languages people mix with English.
        let tab = "(?:टैब|टॅब|tab|ટેબ|ટૅબ)", on = "(?: (?:पर|में|પર|par|pe))?(?: (?:जाओ|जाएं|करो|खोलो|જાઓ|કરો|ખોલો|karo|kholo|jao))?"
        let sound = "(?:आवाज|आवाज़|वॉल्यूम|volume|awaz|અવાજ|વોલ્યુમ)"
        add(#"^(?:अगला|अगले|नेक्स्ट|next|આગલો|આગળનો|આગલા|નેક્સ્ટ) \#(tab)\#(on)$"#) { _ in .tab(.next) }
        add(#"^(?:पिछला|पिछले|previous|પાછલો|પાછલા|પાછળનો) \#(tab)\#(on)$"#) { _ in .tab(.previous) }
        add(#"^(?:नया|न्यू|new|naya|નવો|નવું|ન્યૂ) \#(tab) (?:खोलो|खोलें|खोल दो|ખોલો|kholo|open karo)$"#) { _ in .tab(.new) }
        add(#"^\#(tab) (?:को )?(?:बंद|बन्द|બંધ|band|close) (?:करो|कर दो|करें|કરો|કરી દો|karo|kar do)$"#) { _ in .tab(.close) }
        add(#"^\#(sound) (?:बढ़ाओ|बढाओ|बढ़ा दो|ऊपर करो|વધારો|વધારી દો|badhao|up karo)$"#) { _ in .volume(loudness[1]) }
        add(#"^\#(sound) (?:कम करो|घटाओ|कम कर दो|नीचे करो|ઘટાડો|ઓછો કરો|kam karo|ghatao|down karo)$"#) { _ in .volume(-loudness[1]) }
        return all
    }()

    private static func glide(_ c: Match) -> Act? {
        let how = c("how")
        return .glide(c.way("way"), how.isEmpty ? nil : how.hasPrefix("slow") ? .slow : .fast)
    }
    private static func louder(_ c: Match, _ sign: Int) -> Act? {
        let n = c.either("n", "n2")
        if n.isEmpty { return .volume(sign * loudness[amount(c.either("much", "much2"))]) }
        guard let by = Int(n), (1...100).contains(by) else { return nil }
        return .volume(sign * by)
    }
    private static func far(_ c: Match) -> Int? {
        let n = c.either("n", "n2")
        if n.isEmpty { return distance[amount(c.either("much", "much2"))] }
        return Int(n).flatMap { (1...5000).contains($0) ? $0 : nil }
    }
    private static func hold(_ c: Match) -> Act? {
        var keys: [String] = []
        for k in c("k").split(separator: " ").map(String.init) where k != "and" {
            let one = ["control": "ctrl", "option": "alt", "spacebar": "space"][k] ?? k
            if !keys.contains(one) { keys.append(one) }
        }
        // Held keys come again and again: Control+W would close one tab after the other. Shift only makes a game's figure run.
        let with: Set<String> = ["ctrl", "alt"]
        if keys.contains(where: with.contains), keys.contains(where: { !with.contains($0) && $0 != "shift" }) { return nil }
        // "Hold up" means wait.
        if keys.allSatisfy({ Way(said: $0) != nil }), !["key", "arrow", "pressed", "held"].contains(where: c.said.contains) { return nil }
        return .hold(keys, Int(c("n")))
    }

    // MARK: what was asked for

    /// What a whole step asks for, if it is one of the plain commands. "Three times" and "twice" at its end repeat it.
    public static func find(_ step: String) -> Quick? {
        // Nothing here is longer, and long requests are the ones that would cost time.
        if step.utf8.count > 160 { return nil }
        let said = plain(step)
        if said.isEmpty { return nil }
        if let act = one(said) { return Quick(act) }
        guard let g = Language.groups(said, #"^(.+?) (?:(\d+) times|(twice)|(once))$"#), let act = one(g[0]) else { return nil }
        let times = !g[2].isEmpty ? 2 : !g[3].isEmpty ? 1 : Int(g[1]) ?? 0
        guard (1...most).contains(times) else { return nil }
        // Only what can be done again without a second thought.
        switch act {
        case .scroll, .tab(.next), .tab(.previous), .tab(.new), .volume, .point: return Quick(act, times: times)
        default: return nil
        }
    }

    private static func one(_ said: String) -> Act? {
        for r in rules { if let act = r.act(said) { return act } }
        return nil
    }

    /// "Minimize Chrome", "switch to VS Code": with the name as it was said. Whether such an app is open is for `QuickHands` to see.
    public static func named(_ step: String) -> Quick? {
        if step.utf8.count > 100 { return nil }
        let s = Language.clean(step)
        if let g = Language.groups(s, #"^(minimi[sz]e|maximi[sz]e|restore)\s+(?:the\s+|my\s+)?(.+?)(?:\s+(?:window|app|application))?$"#) {
            if ["all", "everything", "all windows", "it", "this", "that", "them", "these", "those"].contains(Language.norm(g[1])) { return nil }
            let what = g[0].lowercased()
            return Quick(.window(what.hasPrefix("mi") ? .minimize : what.hasPrefix("ma") ? .maximize : .restore, g[1]))
        }
        if let g = Language.groups(s, #"^(?:quit|exit)\s+(?:the\s+|my\s+)?(.+?)(?:\s+(?:app|application))?$"#) {
            return ["it", "this", "that", "them", "all", "everything", "lordmouse"].contains(Language.norm(g[0])) ? nil : Quick(.window(.quit, g[0]))
        }
        guard let g = Language.groups(s, #"^(?:switch(?:\s+(?:over|back))*\s+to|focus(?:\s+on)?|bring\s+up|activate|alt[\s-]?tab\s+to|bring)\s+(?:the\s+|my\s+)?(.+?)(?:\s+(?:window|app|application|program))?(\s+to\s+(?:the\s+)?front|\s+forward)?$"#) else { return nil }
        // A tab has no window of its own, and which one is meant takes looking.
        if Language.norm(g[0]).split(separator: " ").contains(where: { ["tab", "tabs"].contains($0) }) { return nil }
        // "Bring the salt" is no command; "bring Chrome to the front" is.
        let l = s.lowercased()
        if l.hasPrefix("bring "), !l.hasPrefix("bring up"), g[1].isEmpty { return nil }
        return Quick(.front(g[0]))
    }

    /// The answer to what was asked back: "left", for "move the window".
    public static func answer(_ to: Unsure, _ said: String) -> Quick? {
        var said = plain(said)
        if said.hasPrefix("to ") { said.removeFirst(3) }
        let act: Act?
        switch to {
        case .volume:
            switch said {
            case "up", "louder", "higher": act = .volume(loudness[1])
            case "down", "quieter", "lower": act = .volume(-loudness[1])
            case "mute", "off": act = .sound(false)
            case "max", "maximum", "full": act = .level(100)
            case "min", "minimum": act = .level(0)
            default: act = Int(said.replacingOccurrences(of: " percent", with: "")).flatMap { (0...100).contains($0) ? Act.level($0) : nil }
            }
        case .window: act = one("move window " + said)
        case .pointer: act = one("move mouse " + said) ?? one("move mouse to " + said)
        case .drag: act = one("drag " + said)
        }
        guard let act else { return nil }
        if case .which = act { return nil }
        return Quick(act)
    }

    /// The command in a whole request, if it is one plain command and nothing else. Looks at nothing but the words.
    /// `asked`: what was asked back a moment ago, so these words may be only the answer to it.
    public static func order(_ request: String, asked: Unsure? = nil, after: Before = .nothing) -> Quick? {
        if request.utf8.count > 160 { return nil }
        if let asked, let q = answer(asked, request) { return q }
        // Only what the older rules know is never an answer, like "scroll down".
        if after == .question {
            guard let known = Language.instant(request) else { return nil }
            if case .open = known { return nil }      // "switch to tab 3" also reads as opening something
        }
        if let q = find(request) { return q }
        let steps = Language.steps(request)
        guard steps.count == 1 else { return nil }
        // The same in the other languages.
        if case .scroll(let d)? = Language.instant(steps[0]) {
            switch d {
            case .up: return Quick(.scroll(.up, .usual))
            case .down: return Quick(.scroll(.down, .usual))
            case .top: return Quick(.edge(top: true))
            case .bottom: return Quick(.edge(top: false))
            }
        }
        return after == .nothing ? named(steps[0]) : nil
    }

    /// The steps of a request in which a window closes before the last of them, and nothing before that needs an AI. Nil for every other request.
    public static func closing(_ request: String) -> [String]? {
        let steps = Language.steps(request)
        guard let i = steps.firstIndex(where: closesWindow), i + 1 < steps.count, steps[..<i].allSatisfy({ order($0) != nil }) else { return nil }
        return steps
    }
    public static func closesWindow(_ step: String) -> Bool { [.window(.close, nil), .window(.quit, nil)].contains(find(step)?.act) }

    /// What an AI left open just before. `question`: it asked something, and "the second tab" answers "which tab has the invoice?" better than it
    /// asks for that tab. `unfinished`: it got stuck, and "switch to Work" may be about that.
    public enum Before: Sendable { case nothing, unfinished, question }

    /// After "close the window" another one is in front, which nobody meant. Only a step that says itself where it goes may follow…
    public static func leadsToAWindow(_ step: String) -> Bool {
        guard let first = Language.steps(step).first else { return false }
        if case .open? = Language.instant(first) { return true }
        switch order(first)?.act {
        case .front?, .back?, .backWindow?: return true
        // Put away or closed, an app's window leads nowhere.
        case .window(let what, let name)?: return name != nil && ![.minimize, .close, .quit].contains(what)
        default: return false
        }
    }
    /// …or one that isn't about the window in front at all.
    public static func needsNoWindow(_ step: String) -> Bool {
        switch order(step)?.act {
        case .volume?, .level?, .sound?, .halt?, .release?: return true
        case .window(let what, let name)?: return name != nil && [.minimize, .close, .quit].contains(what)
        default: return false
        }
    }

    /// "New browser tab" while another app is in use: which browser, and where, is for the ordinary way to find.
    public static func wantsABrowser(_ said: String, _ q: Quick, in app: String) -> Bool {
        guard case .tab = q.act, !isBrowser(app) else { return false }
        return Language.norm(said).split(separator: " ").contains { $0.hasPrefix("browser") }
    }

    /// Words that are the name of many a button too, like "Restore" in a list of old versions, or "Mute" in a call: a button that is there comes first.
    public static func mayBeAButton(_ step: String) -> Bool {
        ["restore", "release", "minimize", "minimise", "maximize", "maximise", "mouse up", "mouse down", "mute", "unmute"].contains(Language.norm(Language.clean(step)))
    }
}

// MARK: what it comes to on a Mac

extension Quick {
    private static let safari: Set<String> = ["com.apple.Safari", "com.apple.SafariTechnologyPreview"]
    private static let browsers: Set<String> = ["com.google.Chrome", "com.google.Chrome.beta", "com.google.Chrome.dev", "com.google.Chrome.canary", "org.chromium.Chromium",
        "com.brave.Browser", "com.brave.Browser.beta", "com.brave.Browser.nightly", "com.microsoft.edgemac", "com.microsoft.edgemac.Beta", "com.microsoft.edgemac.Dev",
        "com.microsoft.edgemac.Canary", "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly",
        "com.vivaldi.Vivaldi", "app.zen-browser.zen", "org.mozilla.librewolf", "net.waterfox.waterfox", "ai.perplexity.comet", "com.openai.atlas"]
    /// Browsers in which a number with ⌘ isn't that tab: in Arc and Dia it may be a pinned one, and Opera has its own. Their tabs are picked from the strip.
    private static let unnumbered: Set<String> = ["company.thebrowser.Browser", "company.thebrowser.dia", "com.operasoftware.Opera", "com.operasoftware.OperaGX", "com.operasoftware.OperaAir"]
    private static let editors: Set<String> = ["com.microsoft.VSCode", "com.microsoft.VSCodeInsiders", "com.vscodium", "com.todesktop.230313mzl4w4u92", "com.exafunction.windsurf"]
    private static let terminals: Set<String> = ["com.googlecode.iterm2", "com.mitchellh.ghostty", "dev.warp.Warp-Stable"]
    /// "The browser" is whichever one is open.
    public static func meansTheBrowser(_ name: String) -> Bool { ["browser", "web browser", "internet browser"].contains(Language.norm(name)) }
    /// It shows websites, in tabs.
    public static func isBrowser(_ app: String) -> Bool { safari.contains(app) || browsers.contains(app) || unnumbered.contains(app) }

    /// Many keyboards have no key for ] and [. Browsers also go through their tabs with these; elsewhere they mean something else.
    public static func otherKeys(for t: Tab, in app: String) -> String? {
        guard isBrowser(app) else { return nil }
        return switch t { case .next: "ctrl+tab"; case .previous: "ctrl+shift+tab"; default: nil }
    }
    /// The keys for this in the app's own way, or nil if they aren't known: then the AI has to find the tab. `app`: its bundle ID.
    public static func keys(for t: Tab, in app: String) -> String? {
        if isBrowser(app) {
            let numbered = !unnumbered.contains(app)
            switch t {
            case .next: return "cmd+shift+]"
            case .previous: return "cmd+shift+["
            case .at(let n): return numbered && (1...8).contains(n) ? "cmd+\(n)" : nil
            // The last one in most browsers. In Safari it may be the ninth.
            case .last: return safari.contains(app) || !numbered ? nil : "cmd+9"
            case .new: return "cmd+t"
            case .close: return "cmd+w"
            case .reopen: return "cmd+shift+t"
            case .recent: return nil
            }
        }
        if editors.contains(app) {
            switch t {
            case .next: return "cmd+shift+]"
            case .previous: return "cmd+shift+["
            case .at(let n): return (1...9).contains(n) ? "ctrl+\(n)" : nil
            case .last: return "ctrl+0"
            case .new: return "cmd+n"
            case .close: return "cmd+w"
            case .reopen: return "cmd+shift+t"
            // Of the ones used, the one before this.
            case .recent: return "ctrl+tab"
            }
        }
        if terminals.contains(app) {
            switch t {
            case .next: return "cmd+shift+]"
            case .previous: return "cmd+shift+["
            case .at(let n): return (1...8).contains(n) ? "cmd+\(n)" : nil
            case .new: return "cmd+t"
            case .close: return "cmd+w"
            case .last, .recent, .reopen: return nil
            }
        }
        if ["com.apple.finder", "com.apple.Terminal"].contains(app) {
            switch t {
            case .next: return "ctrl+tab"
            case .previous: return "ctrl+shift+tab"
            case .new: return "cmd+t"
            case .close: return "cmd+w"
            default: return nil
            }
        }
        return nil
    }

    /// Too many things are called these for the end of a name to mean one app.
    private static let vague: Set<String> = ["code", "app", "browser", "player", "manager", "studio", "host", "files", "desktop", "window", "windows", "editor", "home", "mode"]

    /// Which of the open apps is called this: by a whole name, or by its last words, as "Chrome" is "Google Chrome". Nil when none is, or
    /// when several are, as nobody can tell. `names`: what each app is called, one or more names for each.
    public static func app(called said: String, among names: [[String]]) -> Int? {
        let n = Language.norm(said)
        if n.isEmpty { return nil }
        let known = [n, Finder_.aliases[n] ?? n], all = names.map { $0.map(Language.norm) }
        func together(_ s: String) -> String { s.replacingOccurrences(of: " ", with: "") }
        let whole = all.indices.filter { i in all[i].contains { a in known.contains { together($0) == together(a) } } }
        let hits = whole.isEmpty && !vague.contains(n) ? all.indices.filter { i in all[i].contains { $0.hasSuffix(" " + n) } } : whole
        guard let first = hits.first, hits.allSatisfy({ all[$0] == all[first] }) else { return nil }
        return first
    }

    /// Where a window goes. `screens`: the parts of the screens that windows can use, all measured from the top left, as Accessibility does.
    /// `sizes`: the window can be made bigger and smaller. Nil when there is no other screen.
    public static func frame(_ to: Place, of f: CGRect, on screens: [CGRect], sizes: Bool = true) -> CGRect? {
        func shared(_ s: CGRect) -> CGFloat { let r = s.intersection(f); return r.isNull ? 0 : r.width * r.height }
        guard let i = screens.indices.max(by: { shared(screens[$0]) < shared(screens[$1]) }) else { return nil }
        let a = screens[i]
        let full = sizes ? a.size : f.size, half = sizes ? CGSize(width: (a.width / 2).rounded(.down), height: (a.height / 2).rounded(.down)) : f.size
        let right = a.maxX - half.width, low = a.maxY - half.height
        switch to {
        case .left: return CGRect(x: a.minX, y: a.minY, width: half.width, height: full.height)
        case .right: return CGRect(x: right, y: a.minY, width: half.width, height: full.height)
        case .top: return CGRect(x: a.minX, y: a.minY, width: full.width, height: half.height)
        case .bottom: return CGRect(x: a.minX, y: low, width: full.width, height: half.height)
        case .topLeft: return CGRect(origin: a.origin, size: half)
        case .topRight: return CGRect(x: right, y: a.minY, width: half.width, height: half.height)
        case .bottomLeft: return CGRect(x: a.minX, y: low, width: half.width, height: half.height)
        case .bottomRight: return CGRect(x: right, y: low, width: half.width, height: half.height)
        case .middle: return CGRect(x: a.midX - f.width / 2, y: max(a.minY, a.midY - f.height / 2), width: f.width, height: f.height)
        case .otherScreen:
            if screens.count < 2 { return nil }
            let b = screens[(i + 1) % screens.count]
            let size = sizes ? CGSize(width: min(f.width, b.width), height: min(f.height, b.height)) : f.size
            // As far along on that screen as it was on this one.
            func along(_ at: CGFloat, _ from: CGFloat, _ room: CGFloat, _ newFrom: CGFloat, _ newRoom: CGFloat) -> CGFloat {
                newFrom + (room > 0 ? min(max((at - from) / room, 0), 1) : 0) * max(newRoom, 0)
            }
            return CGRect(x: along(f.minX, a.minX, a.width - f.width, b.minX, b.width - size.width), y: along(f.minY, a.minY, a.height - f.height, b.minY, b.height - size.height),
                          width: size.width, height: size.height)
        }
    }

    /// How far to scroll, in points. `shown`: how much of it the window shows. A page leaves a little of the last one in view.
    public static func points(_ far: Far, shown: CGFloat) -> Int {
        let page = Double(max(shown, 100)) * 0.85
        switch far {
        case .little: return Int(page / 4)
        case .usual: return Int(page)
        case .lot: return Int(page * 3)
        case .turns(let n): return n * 48
        case .screens(let percent): return Int(page * Double(percent) / 100)
        }
    }
}
