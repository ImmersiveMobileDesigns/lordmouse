import Foundation

/// Adds LordMouse to the MCP settings of AI apps on this Mac, with one click, and takes it out again.
/// Only the "lordmouse" entry is touched; everything else in those files is kept. The first change to a file
/// keeps a copy of the original beside it (name + ".before-lordmouse"). Comments in a JSON file can't be kept, so
/// a file that has any is copied before each change, and the person is told where to.
public enum Connect {
    public enum Client: String, CaseIterable, Identifiable, Sendable {
        case claudeCode, claudeDesktop, codex, cursor, vsCode, devin, windsurf, openCode
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .claudeDesktop: "Claude for Mac"
            case .codex: "Codex"
            case .cursor: "Cursor"
            case .vsCode: "VS Code"
            case .devin: "Devin"
            case .windsurf: "Windsurf"
            case .openCode: "OpenCode"
            }
        }
        /// The settings file, from the home folder.
        var file: String {
            switch self {
            case .claudeCode: ".claude.json"
            case .claudeDesktop: "Library/Application Support/Claude/claude_desktop_config.json"
            case .codex: ".codex/config.toml"
            case .cursor: ".cursor/mcp.json"
            case .vsCode: "Library/Application Support/Code/User/mcp.json"
            // Windsurf's name since June 2026. It has a file of its own, and nothing says it still reads the old one.
            case .devin: ".config/devin/mcp_config.json"
            case .windsurf: ".codeium/windsurf/mcp_config.json"
            case .openCode: ".config/opencode/opencode.json"
            }
        }
        /// Where the app keeps its things; if it's there, the app is set up on this Mac.
        var folder: String {
            switch self {
            case .claudeCode: ".claude"
            case .claudeDesktop: "Library/Application Support/Claude"
            case .codex: ".codex"
            case .cursor: ".cursor"
            case .vsCode: "Library/Application Support/Code/User"
            case .devin: ".config/devin"
            case .windsurf: ".codeium/windsurf"
            case .openCode: ".config/opencode"
            }
        }
        /// What needs restarting before it sees the change.
        public var after: String {
            switch self {
            case .claudeCode: "Start a new Claude Code session to use it."
            case .claudeDesktop: "Quit and reopen Claude to use it."
            case .vsCode: "Use it from Copilot Chat in agent mode."
            default: "Restart \(title) to use it."
            }
        }
    }

    public static var home = FileManager.default.homeDirectoryForCurrentUser

    public static func installed(_ c: Client) -> Bool {
        var dir: ObjCBool = false
        return FileManager.default.fileExists(atPath: home.appendingPathComponent(c.folder).path, isDirectory: &dir) && dir.boolValue
    }

    /// What an app's own setup says about LordMouse.
    public enum Link: Sendable {
        case none
        /// It's there, but without a key that counts: connected before LordMouse made them, or by hand.
        case keyless
        case keyed
    }
    public static func link(_ c: Client) -> Link {
        guard let text = try? String(contentsOf: url(c), encoding: .utf8) else { return .none }
        let key: String?
        if c == .codex {
            let mine = splitTOML(text).mine
            if mine.isEmpty { return .none }
            key = mine.joined(separator: "\n").firstMatch(of: #/LORDMOUSE_AGENT_KEY"?\s*=\s*["']([^"']+)["']/#).map { String($0.1) }
        } else {
            guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8), options: [.json5Allowed]) as? [String: Any],
                  let mine = entry(root, c) else { return .none }
            key = ((mine as? [String: Any])?[environment(c)] as? [String: Any])?[AgentKeys.variable] as? String
        }
        return AgentKeys.app(with: key) == c ? .keyed : .keyless
    }
    public static func connected(_ c: Client) -> Bool { link(c) != .none }

    /// `helper` is the full path of lordmouse-mcp inside the app. The app gets a new key each time, and the last one stops counting once
    /// the new one is in its setup. Returns the copy of a file whose comments were lost.
    @discardableResult public static func connect(_ c: Client, helper: String) throws -> URL? {
        let secret = AgentKeys.fresh(), copy = try add(c, helper: helper, secret: secret)
        AgentKeys.keep(secret, for: c)
        return copy
    }
    private static func add(_ c: Client, helper: String, secret: String) throws -> URL? {
        let args = ["--client", c.title], env = [AgentKeys.variable: secret]
        // Claude Code rewrites its own file all the time, so its own command makes the change.
        if c == .claudeCode {
            _ = try? claude(["mcp", "remove", "--scope", "user", "lordmouse"])
            // The name can't come right after -e: that takes every word up to the next option.
            try claude(["mcp", "add", "-e", "\(AgentKeys.variable)=\(secret)", "--scope", "user", "lordmouse", "--", helper] + args, hiding: secret)
            return nil
        }
        if c == .codex {
            // A file that is there but can't be read isn't an empty one.
            var text = ""
            if exists(c) { guard let t = try? String(contentsOf: url(c), encoding: .utf8) else { throw unsafe(c) }; text = t }
            text = removeTOML(text)
            if namesItOtherwise(text) { throw unsafe(c) }
            if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
            text += "\n[mcp_servers.lordmouse]\ncommand = \(quote(helper))\nargs = [\(args.map(quote).joined(separator: ", "))]\nenv = { \(AgentKeys.variable) = \(quote(secret)) }\n"
            try write(c, Data(text.utf8))
            return nil
        }
        var root = without(try read(c), c)
        var servers = root[key(c)] as? [String: Any] ?? [:]
        // OpenCode 2 keeps them one level deeper, and still reads the form before it. OpenCode 1 doesn't know the new one, so that is
        // only used in a file that has it already.
        if c == .openCode, var deeper = newer(root) {
            deeper["lordmouse"] = ["type": "local", "command": [helper] + args, environment(c): env] as [String: Any]
            servers["servers"] = deeper
        } else {
            servers["lordmouse"] = switch c {
            case .openCode: ["type": "local", "command": [helper] + args, "enabled": true, environment(c): env] as [String: Any]
            case .vsCode: ["type": "stdio", "command": helper, "args": args, environment(c): env]
            default: ["command": helper, "args": args, environment(c): env]
            }
        }
        root[key(c)] = servers
        return try write(c, root)
    }

    /// Returns the same as `connect`.
    @discardableResult public static func disconnect(_ c: Client) throws -> URL? {
        AgentKeys.forget(c)          // first, so it stops counting even when the app's setup can't be changed
        if c == .claudeCode { try claude(["mcp", "remove", "--scope", "user", "lordmouse"]); return nil }
        guard FileManager.default.fileExists(atPath: url(c).path) else { return nil }
        if c == .codex {
            let text = try String(contentsOf: url(c), encoding: .utf8)
            try write(c, Data(removeTOML(text).utf8))
            return nil
        }
        let root = try read(c)
        return entry(root, c) == nil ? nil : try write(c, without(root, c))
    }

    // MARK: -

    /// The `claude` command, wherever it was installed: apps don't see the Terminal's PATH.
    public static var claudePath: String? {
        let fm = FileManager.default, h = home.path
        var spots = ["\(h)/.claude/local/claude", "\(h)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(h)/.npm-global/bin/claude", "\(h)/.bun/bin/claude", "\(h)/.volta/bin/claude"]
        if let nodes = try? fm.contentsOfDirectory(atPath: "\(h)/.nvm/versions/node") {
            spots += nodes.sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { "\(h)/.nvm/versions/node/\($0)/bin/claude" }
        }
        return spots.first { fm.isExecutableFile(atPath: $0) }
    }
    /// What to paste in Terminal when it can't be done from here.
    public static func claudeCommand(helper: String) -> String { "claude mcp add --scope user lordmouse -- \(quote(helper)) --client \"Claude Code\"" }

    /// `hiding` is left out of whatever it says went wrong.
    @discardableResult static func claude(_ args: [String], hiding secret: String? = nil) throws -> String {
        guard let path = claudePath else { throw Failure("LordMouse couldn't find the claude command. Copy the command below into Terminal instead.") }
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ((path as NSString).deletingLastPathComponent) + ":/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        p.environment = env
        p.standardOutput = out; p.standardError = out; p.standardInput = FileHandle.nullDevice
        try p.run()
        let deadline = Date().addingTimeInterval(20)
        while p.isRunning, Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        if p.isRunning { p.terminate(); throw Failure("Claude Code took too long to answer.") }
        var text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        if let secret { text = text.replacingOccurrences(of: secret, with: "…") }
        guard p.terminationStatus == 0 else { throw text.split(separator: "\n").last.map { Failure(said: Said(verbatim: String($0))) } ?? Failure("Claude Code said no.") }
        return text
    }

    static func url(_ c: Client) -> URL { home.appendingPathComponent(c.file) }
    static func key(_ c: Client) -> String { c == .vsCode ? "servers" : c == .openCode ? "mcp" : "mcpServers" }

    /// OpenCode 2's own form: `mcp` > `servers`. Nil in a file from before that. A server that is itself called "servers" isn't it.
    private static func newer(_ root: [String: Any]) -> [String: Any]? {
        guard let s = (root[key(.openCode)] as? [String: Any])?["servers"] as? [String: Any], !(s["type"] is String), !(s["enabled"] is Bool) else { return nil }
        return s
    }
    /// LordMouse's own entry, wherever it stands: OpenCode moves it when it updates its file.
    private static func entry(_ root: [String: Any], _ c: Client) -> Any? {
        (c == .openCode ? newer(root)?["lordmouse"] : nil) ?? (root[key(c)] as? [String: Any])?["lordmouse"]
    }
    private static func without(_ root: [String: Any], _ c: Client) -> [String: Any] {
        guard var servers = root[key(c)] as? [String: Any] else { return root }
        var root = root
        servers["lordmouse"] = nil
        if c == .openCode, var deeper = newer(root) { deeper["lordmouse"] = nil; servers["servers"] = deeper }
        root[key(c)] = servers
        return root
    }

    /// Where an app's setup keeps values for the programs it starts.
    static func environment(_ c: Client) -> String { c == .openCode ? "environment" : "env" }

    static func read(_ c: Client) throws -> [String: Any] {
        guard exists(c) else { return [:] }
        guard let data = try? Data(contentsOf: url(c)) else { throw unsafe(c) }
        if data.isEmpty { return [:] }
        guard let root = try JSONSerialization.jsonObject(with: data, options: [.json5Allowed]) as? [String: Any] else { throw unsafe(c) }
        return root
    }
    private static func exists(_ c: Client) -> Bool { FileManager.default.fileExists(atPath: url(c).path) }
    private static func unsafe(_ c: Client) -> Failure { Failure("\(c.title)'s settings file isn't in a form LordMouse can safely change, so it was left alone.") }

    /// A JSON file. What isn't plain JSON in it, such as comments, is lost, so then it is copied first, each time. Returns that copy.
    private static func write(_ c: Client, _ root: [String: Any]) throws -> URL? {
        let old = (try? Data(contentsOf: url(c))) ?? Data(), plain = old.isEmpty || (try? JSONSerialization.jsonObject(with: old)) != nil
        return try write(c, try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]), losing: !plain)
    }

    @discardableResult static func write(_ c: Client, _ data: Data, losing: Bool = false) throws -> URL? {
        // Some keep these files elsewhere, with a link here. The real one is changed, and the copy is of that one.
        let u = url(c), real = u.resolvingSymlinksInPath(), fm = FileManager.default
        // It leads to a file that isn't there now, like one on a disk that isn't connected. A new file here would cut that link.
        if (try? fm.destinationOfSymbolicLink(atPath: real.path)) != nil { throw unsafe(c) }
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        var keep = u.appendingPathExtension("before-lordmouse"), isNew = !fm.fileExists(atPath: keep.path)
        if losing, !isNew {
            let day = Date().formatted(.verbatim("\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits)", locale: Locale(identifier: "en_US_POSIX"), timeZone: .current, calendar: Calendar(identifier: .gregorian)))
            let first = keep.path + "-" + day
            var n = 1
            while !isNew { keep = URL(fileURLWithPath: n == 1 ? first : "\(first)-\(n)"); isNew = !fm.fileExists(atPath: keep.path); n += 1 }
        }
        if fm.fileExists(atPath: real.path), isNew { try fm.copyItem(at: real, to: keep) }
        let mode = (try? fm.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int) ?? 0o600
        try data.write(to: real, options: .atomic)
        try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: real.path)
        return losing ? keep : nil
    }

    /// The lines of the [mcp_servers.lordmouse] table and its sub-tables, and all the others, as written.
    private static func splitTOML(_ text: String) -> (mine: [Substring], rest: [Substring]) {
        var mine: [Substring] = [], rest: [Substring] = [], inside = false
        func isNote(_ l: Substring) -> Bool { l.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#") }
        /// The notes and empty lines at the end of this table.
        func below() -> Int { mine.reversed().prefix { isNote($0) || $0.allSatisfy(\.isWhitespace) }.count }
        func giveBack(_ n: Int) { rest += mine.suffix(n); mine.removeLast(n) }
        // By the character itself: with Windows line ends, Swift takes "\r\n" for another one.
        for line in text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map(Substring.init) {
            if let name = tomlTable(line) {
                let was = inside
                inside = name.starts(with: ["mcp_servers", "lordmouse"])
                // What is written right above somebody else's table is about that one.
                if was, !inside { giveBack(below()) }
            }
            if inside { mine.append(line) } else { rest.append(line) }
        }
        // So are notes at the end of the file, where this table usually is the last.
        if inside, mine.suffix(below()).contains(where: isNote) { giveBack(below()) }
        return (mine, rest)
    }
    /// The name in a line that begins a table, in its parts: `[ mcp_servers."lordmouse" ]  # mine` is mcp_servers and lordmouse, as it is
    /// for Codex. Nil for any other line. `[[…]]` begins an item of a list, which is never this table, so it has no name.
    static func tomlTable(_ line: some StringProtocol) -> [String]? {
        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard t.hasPrefix("[") else { return nil }
        if t.hasPrefix("[[") { return [] }
        var parts: [String] = [], part = "", quote: Character?, wasQuoted = false, rest = t.dropFirst()
        func end() { parts.append(wasQuoted ? part : part.trimmingCharacters(in: .whitespaces)); part = ""; wasQuoted = false }
        while let c = rest.popFirst() {
            if let q = quote {
                if c == q { quote = nil } else if c == "\\", q == "\"", let next = rest.popFirst() { part.append(next) } else { part.append(c) }
            } else if c == "\"" || c == "'" { quote = c; part = ""; wasQuoted = true }
            else if c == "." { end() }
            else if c == "]" {
                end()
                // Something else behind it: a line of a longer value, like `["a", "b"],`.
                let after = rest.drop { $0.isWhitespace }
                return after.isEmpty || after.first == "#" ? parts : nil
            } else if c == "," || c == "#" { return nil }
            else if !wasQuoted || !c.isWhitespace { part.append(c) }
        }
        return nil
    }
    /// The entry is there in another way than as a table of its own: `lordmouse = { … }` under [mcp_servers], or `mcp_servers.lordmouse.command = …`.
    /// A second one beside it would make the whole file unreadable for Codex.
    static func namesItOtherwise(_ text: String) -> Bool {
        var table: [String] = []
        for line in text.unicodeScalars.split(separator: "\n").map(Substring.init) {
            if let name = tomlTable(line) { table = name; continue }
            let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if table == ["mcp_servers"], t.firstMatch(of: #/^["']?lordmouse["']?\s*[.=]/#) != nil { return true }
            if table.isEmpty, t.firstMatch(of: #/^["']?mcp_servers["']?\s*(=|\.\s*["']?lordmouse["']?\s*[.=])/#) != nil { return true }
        }
        return false
    }
    static func removeTOML(_ text: String) -> String {
        var s = splitTOML(text).rest.joined(separator: "\n")
        while s.hasSuffix("\n\n") { s.removeLast() }
        return s
    }

    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    public struct Failure: Telling, Sendable {
        let said: Said
        init(_ words: @autoclosure () -> String.LocalizationValue) { said = Said(words()) }
        init(said: Said) { self.said = said }
    }
}
