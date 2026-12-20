import AppKit

/// What is installed on this Mac. The folders apps live in are read once, and again when something in them changed, so an app
/// is known right after it is there. Questions about it ("is Figma installed?") are answered here, without an AI, when the
/// answer is sure.
public enum Apps {
    /// `tool`: a part of macOS, like Activity Monitor.
    public struct App: Equatable, Sendable {
        public let name: String, url: URL, tool: Bool
        var id: String { Bundle(url: url)?.bundleIdentifier ?? "" }
        var version: String { Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }
    }
    public struct Index: Sendable {
        /// By every name people say, as `Finder_.resolve` takes them.
        public let names: [String: URL], apps: [App]
        init(names: [String: URL]) {
            self.names = names
            var seen = Set<String>()
            apps = names.values.filter { seen.insert($0.path).inserted }.compactMap { u in
                // CoreServices holds dozens of helpers nobody opens. The Finder is the one app in it.
                if u.path.hasPrefix("/System/Library/CoreServices/"), u.lastPathComponent != "Finder.app" { return nil }
                return App(name: u.deletingPathExtension().lastPathComponent, url: u, tool: u.path.contains("/Utilities/"))
            }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        }

        /// The app that goes by this name, in any language LordMouse speaks.
        func named(_ said: String) -> App? {
            guard case .app(let u)? = Finder_.resolve(said, apps: names) else { return nil }
            return apps.first { $0.url == u } ?? App(name: u.deletingPathExtension().lastPathComponent, url: u, tool: true)
        }
        /// The app whose name is most like this one, for "did you mean". Never one that is kept back.
        func closest(_ said: String) -> App? {
            let n = Language.norm(said), k = n.replacingOccurrences(of: " ", with: "")
            let mine = apps.filter { !$0.tool && !Apps.hidden($0) }
            if n.count > 2, let a = mine.filter({ " \(Language.norm($0.name)) ".contains(" \(n) ") }).min(by: { $0.name.count < $1.name.count }) { return a }
            let near = mine.map { ($0, Apps.distance(k, Language.norm($0.name).replacingOccurrences(of: " ", with: ""))) }.min { $0.1 < $1.1 }
            return near.flatMap { k.count > 3 && $0.1 * 3 < k.count ? $0.0 : nil }
        }
        /// The list for an AI. What the person keeps LordMouse out of is only counted.
        func forAI(about: String? = nil) -> String {
            let shown = apps.filter { !Apps.hidden($0) }
            func list(_ tool: Bool) -> String { shown.filter { $0.tool == tool }.prefix(400).map(\.name).joined(separator: "; ") }
            var s = "Apps on this Mac: \(list(false))\nmacOS's own utilities: \(list(true))"
            if let about, !about.isEmpty {
                if let a = named(about), !Apps.hidden(a) { s += "\nThe one looked up is installed: \(a.name)" + (a.version.isEmpty ? "" : ", version \(a.version)") }
                else if let a = closest(about) { s += "\nThe name most like the one looked up: \(a.name)" }
            }
            if apps.count > shown.count { s += "\n\(apps.count - shown.count) more are installed that the user keeps LordMouse out of, so their names aren't here. Say that if the one they mean isn't in the list." }
            return s
        }
    }

    // MARK: kept current

    private final class Kept: @unchecked Sendable { let lock = NSLock(); var index: Index?, was: [String: Date] = [:], read = Date.distantPast }
    private static let kept = Kept()
    /// When each folder apps live in last had one come or go.
    private static func folders() -> [String: Date] {
        let roots = ["/Applications", "/Applications/Utilities", "/System/Applications", NSHomeDirectory() + "/Applications"]
        return Dictionary(uniqueKeysWithValues: roots.map { ($0, ((try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date) ?? .distantPast) })
    }
    public static func now() -> Index {
        kept.lock.lock(); defer { kept.lock.unlock() }
        let is_ = folders()
        // An app inside a folder of its own changes that folder only, so it is read again now and then as well.
        if let i = kept.index, is_ == kept.was, Date().timeIntervalSince(kept.read) < 600 { return i }
        let i = Index(names: Finder_.installed())
        kept.index = i; kept.was = is_; kept.read = Date()
        return i
    }

    /// Reads the folders again, for an app installed a moment ago. False when that was only just done.
    static func again() -> Bool {
        kept.lock.lock(); defer { kept.lock.unlock() }
        if Date().timeIntervalSince(kept.read) < 3 { return false }
        kept.index = nil
        return true
    }

    /// Whether the person keeps LordMouse out of this app, so an AI isn't told of it.
    static func hidden(_ a: App) -> Bool { Policy.refusal(.app(a.url)) != nil }

    static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        if a.isEmpty || b.isEmpty { return max(a.count, b.count) }
        var row = Array(0...b.count)
        for i in 1...a.count {
            var last = row[0]; row[0] = i
            for j in 1...b.count { let up = row[j]; row[j] = min(up + 1, row[j - 1] + 1, last + (a[i - 1] == b[j - 1] ? 0 : 1)); last = up }
        }
        return row[b.count]
    }

    // MARK: questions about them

    public enum Ask: Equatable, Sendable { case all, one(String) }

    /// "Which apps do I have?", "is Figma installed?": nil for anything else. Only what can hardly mean something other than the
    /// Mac's apps: "is my report on this Mac" is for the AI, which can look them up as well.
    public static func asks(_ request: String) -> Ask? {
        let mac = #"\s+on\s+(?:this|my|the)\s+(?:mac|macbook|imac|pc|computer|laptop|machine|system)"#
        let any = "(?:apps|applications|programs|software)", app = "(?:app|application|program)"
        let s = Language.clean(request.split(whereSeparator: \.isWhitespace).joined(separator: " ")).trimmingCharacters(in: CharacterSet(charactersIn: "?.! "))
        guard !s.isEmpty, s.count < 120 else { return nil }
        func fits(_ p: String) -> Bool { s.range(of: p, options: [.regularExpression, .caseInsensitive]) != nil }
        if fits(#"^(?:what|which)(?:\s+all)?\s+apps\s+(?:do\s+i\s+have|have\s+i\s+got|i\s+have|can\s+you\s+open)(?:\s+installed)?(?:"# + mac + ")?$")
            || fits(#"^(?:what|which)(?:\s+all)?\s+"# + any + #"\s+(?:do\s+i\s+have|have\s+i\s+got|i\s+have|are\s+there|are|is)(?:\s+installed(?:"# + mac + ")?|" + mac + ")$") { return .all }
        if fits(#"^(?:list|show|show\s+me|tell\s+me|give\s+me|what\s+are|which\s+are)(?:\s+(?:a\s+|the\s+)?list\s+of)?(?:\s+all)?(?:\s+of)?(?:\s+(?:the|my))?(?:\s+installed)?\s+"# + any
                + #"(?:\s+(?:that\s+)?(?:i\s+have|(?:are\s+)?installed))?(?:"# + mac + ")?$"),
           fits(#"\binstalled\b|"# + mac + #"$|\bmy\s+apps$|\bapps\s+(?:that\s+)?i\s+have$"#) { return .all }
        let one = [#"^(?:(?:check|tell\s+me|see)\s+(?:if|whether)|is)\s+(.+?)\s+(?:is\s+)?(?:already\s+)?installed(?:"# + mac + ")?$",
                   #"^(?:do\s+i|do\s+we|have\s+i)\s+(?:already\s+)?(?:have|got)\s+(.+?)\s+(?:(?:"# + app + #"\s+)?(?:already\s+)?installed|"# + app + ")(?:" + mac + ")?$",
                   #"^is\s+there\s+an?\s+"# + app + #"\s+(?:called|named)\s+(.+?)(?:"# + mac + ")?$",
                   #"^is\s+(.+?)\s+"# + app + mac + "$"]
        for p in one {
            guard var n = Language.groups(s, p)?.first else { continue }
            n = n.replacingOccurrences(of: #"^(?:the|my)\s+|\s+"# + app + "$", with: "", options: [.regularExpression, .caseInsensitive]).trimmingCharacters(in: .whitespaces)
            // "Is it installed?", "do I have an antivirus installed": no name to go by.
            if n.isEmpty || n.count > 40 || n.range(of: #"^(?:it|this|that|they|these|those)$|^there\b|^(?:an?|any|some|the)\s"#, options: [.regularExpression, .caseInsensitive]) != nil { return nil }
            return .one(n)
        }
        return nil
    }
    /// Whether the answer needs no AI: the list, or an app that is really there.
    static func sure(_ request: String) -> Bool {
        switch asks(request) { case .all?: true; case .one(let n)?: now().named(n) != nil; case nil: false }
    }

    /// The answer. `agent`: another program's AI asks, which isn't told of apps the person keeps LordMouse out of.
    static func answer(_ ask: Ask, agent: Bool, in i: Index = now()) -> Outcome {
        switch ask {
        case .all:
            let names = i.apps.filter { !$0.tool && !(agent && hidden($0)) }.map(\.name)
            return .answer(Said("There are \(names.count) apps on this Mac:").then(lines: names.joined(separator: ", ")))
        case .one(let n):
            if let a = i.named(n) {
                if agent, let no = Policy.refusal(.app(a.url)) { return .failed(no) }
                return .answer(a.version.isEmpty ? Said("\(a.name) is installed on this Mac.") : Said("\(a.name) is installed on this Mac. Its version is \(a.version)."))
            }
            if let a = i.closest(n) { return .answer(Said("I can’t find an app called \(n) on this Mac. Do you mean \(a.name)?")) }
            return .answer(Said("I can’t find an app called \(n) on this Mac."))
        }
    }
    private static func isList(_ english: String) -> Bool { english.range(of: #"^There are \d+ apps on this Mac:\n"#, options: .regularExpression) != nil }
    /// Nobody wants eighty names read out: of the list, only the line that says how many. And the list was for the person, with
    /// the apps they keep an AI from: what is kept for the AI is that line as well.
    public static func short(_ o: Outcome) -> Outcome {
        guard case .answer(let s) = o, isList(s.english) else { return o }
        func first(_ t: String) -> String { String(t.prefix { $0 != "\n" }).trimmingCharacters(in: CharacterSet(charactersIn: ":： ")) }
        return .answer(Said(text: first(s.text), english: first(s.english)))
    }
}
extension Said {
    /// More under it, the same in every language.
    func then(lines more: String) -> Said { Said(text: text + "\n" + more, english: english + "\n" + more) }
}
