import Foundation

/// Adds LordMouse to the MCP settings of AI apps on this Mac, with one click, and takes it out again.
/// Only the "lordmouse" entry is touched; everything else in those files is kept. The first change to a file
/// keeps a copy of the original beside it (name + ".before-lordmouse").
public enum Connect {
    public enum Client: String, CaseIterable, Identifiable, Sendable {
        case claudeCode, claudeDesktop, codex, cursor, vsCode, windsurf, openCode
        public var id: String { rawValue }
        public var title: String {
            switch self {
            case .claudeCode: "Claude Code"
            case .claudeDesktop: "Claude for Mac"
            case .codex: "Codex"
            case .cursor: "Cursor"
            case .vsCode: "VS Code"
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

    public static func connected(_ c: Client) -> Bool {
        guard let text = try? String(contentsOf: url(c), encoding: .utf8) else { return false }
        if c == .codex { return text.contains("[mcp_servers.lordmouse]") }
        guard let root = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else { return false }
        return (root[key(c)] as? [String: Any])?["lordmouse"] != nil
    }

    /// `helper` is the full path of lordmouse-mcp inside the app.
    public static func connect(_ c: Client, helper: String) throws {
        let args = ["--client", c.title]
        // Claude Code rewrites its own file all the time, so its own command makes the change.
        if c == .claudeCode {
            _ = try? claude(["mcp", "remove", "--scope", "user", "lordmouse"])
            try claude(["mcp", "add", "--scope", "user", "lordmouse", "--", helper] + args)
            return
        }
        if c == .codex {
            var text = (try? String(contentsOf: url(c), encoding: .utf8)) ?? ""
            text = removeTOML(text)
            if !text.isEmpty, !text.hasSuffix("\n") { text += "\n" }
            text += "\n[mcp_servers.lordmouse]\ncommand = \(quote(helper))\nargs = [\(args.map(quote).joined(separator: ", "))]\n"
            try write(c, Data(text.utf8))
            return
        }
        var root = try read(c)
        var servers = root[key(c)] as? [String: Any] ?? [:]
        servers["lordmouse"] = switch c {
        case .openCode: ["type": "local", "command": [helper] + args, "enabled": true] as [String: Any]
        case .vsCode: ["type": "stdio", "command": helper, "args": args]
        case .claudeCode: ["type": "stdio", "command": helper, "args": args, "env": [String: String]()]
        default: ["command": helper, "args": args]
        }
        root[key(c)] = servers
        try write(c, try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
    }

    public static func disconnect(_ c: Client) throws {
        if c == .claudeCode { try claude(["mcp", "remove", "--scope", "user", "lordmouse"]); return }
        guard FileManager.default.fileExists(atPath: url(c).path) else { return }
        if c == .codex {
            let text = try String(contentsOf: url(c), encoding: .utf8)
            try write(c, Data(removeTOML(text).utf8))
            return
        }
        var root = try read(c)
        guard var servers = root[key(c)] as? [String: Any] else { return }
        servers["lordmouse"] = nil
        root[key(c)] = servers
        try write(c, try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]))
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

    @discardableResult static func claude(_ args: [String]) throws -> String {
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
        let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        guard p.terminationStatus == 0 else { throw Failure(text.split(separator: "\n").last.map(String.init) ?? "Claude Code said no.") }
        return text
    }

    static func url(_ c: Client) -> URL { home.appendingPathComponent(c.file) }
    static func key(_ c: Client) -> String { c == .vsCode ? "servers" : c == .openCode ? "mcp" : "mcpServers" }

    static func read(_ c: Client) throws -> [String: Any] {
        guard let data = try? Data(contentsOf: url(c)), !data.isEmpty else { return [:] }
        guard let root = try JSONSerialization.jsonObject(with: data, options: [.json5Allowed]) as? [String: Any] else {
            throw Failure("\(c.title)'s settings file isn't in a form LordMouse can safely change, so it was left alone.")
        }
        return root
    }

    static func write(_ c: Client, _ data: Data) throws {
        let u = url(c), fm = FileManager.default
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let keep = u.appendingPathExtension("before-lordmouse")
        if fm.fileExists(atPath: u.path), !fm.fileExists(atPath: keep.path) { try fm.copyItem(at: u, to: keep) }
        let mode = (try? fm.attributesOfItem(atPath: u.path)[.posixPermissions] as? Int) ?? 0o600
        try data.write(to: u, options: .atomic)
        try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: u.path)
    }

    /// Takes out the [mcp_servers.lordmouse] table and its sub-tables, keeping everything else as written.
    static func removeTOML(_ text: String) -> String {
        var out: [Substring] = [], skipping = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("[") {
                skipping = t == "[mcp_servers.lordmouse]" || t.hasPrefix("[mcp_servers.lordmouse.")
            }
            if !skipping { out.append(line) }
        }
        var s = out.joined(separator: "\n")
        while s.hasSuffix("\n\n") { s.removeLast() }
        return s
    }

    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    public struct Failure: LocalizedError { public let errorDescription: String?; init(_ s: String) { errorDescription = s } }
}
