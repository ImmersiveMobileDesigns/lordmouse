import CryptoKit
import Foundation
import Testing
@testable import LordMouseCore

@Suite(.serialized) struct ConnectTests {
    let helper = "/Applications/LordMouse.app/Contents/MacOS/lordmouse-mcp"

    func home() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("lm-connect-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    /// A stand-in for the claude command: takes its time, writes down each call, and changes the file as the real one does.
    func slowClaude(_ h: URL, fails: Bool = false) throws {
        let f = h.appendingPathComponent(".claude/local/claude")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try """
            #!/bin/sh
            echo "$2" >> "\(h.path)/calls"; sleep 0.4
            \(fails ? "echo Not today, $4; exit 1" : "")
            [ "$2 $3" = "add -e" ] && printf '{"mcpServers":{"lordmouse":{"env":{"%s":"%s"}}}}' "${4%%=*}" "${4#*=}" > "\(h.path)/.claude.json"
            [ "$2" = remove ] && echo '{}' > "\(h.path)/.claude.json"
            exit 0
            """.write(to: f, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path)
    }
    func calls(_ h: URL) -> [String] { ((try? String(contentsOf: h.appendingPathComponent("calls"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init) }

    @MainActor @Test func aSlowClaudeCodeHoldsNothingUp() async throws {
        let h = try home(); Connect.home = h; try slowClaude(h)
        let links = Links(), clicked = ContinuousClock.now
        let work = try #require(links.change(.claudeCode, true, helper: helper))
        #expect(ContinuousClock.now - clicked < .milliseconds(200))              // the click itself is over at once
        #expect(links.busy == [.claudeCode] && !links.linked.contains(.claudeCode))
        #expect(links.change(.claudeCode, true, helper: helper) == nil)         // a second click
        #expect(links.change(.claudeCode, false, helper: helper) == nil)
        var turns = 0
        while links.busy.contains(.claudeCode), turns < 500 { turns += 1; try await Task.sleep(for: .milliseconds(10)) }
        #expect(turns > 20)                                                      // the window goes on drawing meanwhile
        await work.value
        #expect(links.linked.contains(.claudeCode) && links.last == .added(.claudeCode) && links.busy.isEmpty)
        #expect(calls(h) == ["remove", "add"])                                   // made once
        let secret = try key(.claudeCode)
        #expect(links.keyless.isEmpty && AgentKeys.app(with: secret) == .claudeCode)
        await links.change(.claudeCode, false, helper: helper)?.value
        #expect(!links.linked.contains(.claudeCode) && links.last == .removed(.claudeCode))
    }

    @MainActor @Test func anotherAppCanBeConnectedMeanwhile() async throws {
        let h = try home(); Connect.home = h; try slowClaude(h, fails: true)
        let links = Links()
        let slow = try #require(links.change(.claudeCode, true, helper: helper))
        await links.change(.cursor, true, helper: helper)?.value
        #expect(links.linked == [.cursor] && links.busy == [.claudeCode])
        await slow.value
        #expect(links.linked == [.cursor] && links.last == .failed("Not today, LORDMOUSE_AGENT_KEY=…") && links.busy.isEmpty)      // and it can be tried again
        try FileManager.default.removeItem(at: h.appendingPathComponent(".cursor/mcp.json"))
        await links.refresh().value
        #expect(links.linked.isEmpty && links.last == nil)                       // Settings opened again, after a change by hand
    }

    /// The key in an app's setup, read the way that app would find it.
    func key(_ c: Connect.Client) throws -> String {
        let all = try String(contentsOf: Connect.url(c), encoding: .utf8).matches(of: #/LORDMOUSE_AGENT_KEY"?\s*[:=]\s*"([^"]+)"/#).map { String($0.1) }
        #expect(all.count == 1)
        return try #require(all.first)
    }

    @Test func jsonKeepsEverythingElse() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".cursor/mcp.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #"{"mcpServers":{"other":{"command":"x"}},"theme":"dark"}"#.write(to: f, atomically: true, encoding: .utf8)
        #expect(Connect.installed(.cursor))
        #expect(!Connect.connected(.cursor))
        try Connect.connect(.cursor, helper: helper)
        #expect(Connect.connected(.cursor))
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any]
        let servers = root["mcpServers"] as! [String: Any]
        #expect(servers["other"] != nil && root["theme"] as? String == "dark")
        #expect((servers["lordmouse"] as! [String: Any])["command"] as? String == helper)
        #expect(FileManager.default.fileExists(atPath: f.path + ".before-lordmouse"))
        try Connect.disconnect(.cursor)
        #expect(!Connect.connected(.cursor))
        #expect(((try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any])["mcpServers"] as! [String: Any])["other"] != nil)
    }

    @Test func eachAppsShape() throws {
        let h = try home(); Connect.home = h
        try Connect.connect(.vsCode, helper: helper)
        try Connect.connect(.openCode, helper: helper)
        try Connect.connect(.claudeDesktop, helper: helper)
        let vs = try JSONSerialization.jsonObject(with: Data(contentsOf: h.appendingPathComponent("Library/Application Support/Code/User/mcp.json"))) as! [String: Any]
        #expect(((vs["servers"] as! [String: Any])["lordmouse"] as! [String: Any])["type"] as? String == "stdio")
        let oc = try JSONSerialization.jsonObject(with: Data(contentsOf: h.appendingPathComponent(".config/opencode/opencode.json"))) as! [String: Any]
        #expect(((oc["mcp"] as! [String: Any])["lordmouse"] as! [String: Any])["command"] as? [String] == [helper, "--client", "OpenCode"])
        #expect(Connect.connected(.claudeDesktop))
    }

    @Test func openCodesTwoForms() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.openCode)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        func mcp() throws -> [String: Any] { (try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any])["mcp"] as! [String: Any] }
        func put(_ s: String) throws { try s.write(to: f, atomically: true, encoding: .utf8) }
        // A file in OpenCode 2's form: added there, and taken out again, with everything else kept.
        try put(#"{"mcp":{"timeout":{"catalog":9},"servers":{"other":{"type":"local","command":["x"]}}},"theme":"dark"}"#)
        #expect(Connect.link(.openCode) == .none)
        try Connect.connect(.openCode, helper: helper)
        let mine = (try mcp()["servers"] as! [String: Any])["lordmouse"] as! [String: Any]
        #expect(mine["command"] as? [String] == [helper, "--client", "OpenCode"] && mine["enabled"] == nil)      // it has "disabled" instead
        #expect(try mcp()["lordmouse"] == nil && Connect.link(.openCode) == .keyed)
        try Connect.disconnect(.openCode)
        #expect(try Set((mcp()["servers"] as! [String: Any]).keys) == ["other"] && mcp()["timeout"] != nil && Connect.link(.openCode) == .none)
        // Connected in the old form, then OpenCode moved it: still found, and connecting again leaves one entry, not two.
        try put(#"{"mcp":{"other":{"type":"local","command":["x"],"enabled":true}}}"#)
        try Connect.connect(.openCode, helper: helper)
        #expect(try mcp()["servers"] == nil && mcp()["lordmouse"] != nil)
        let k = try key(.openCode)
        try put(#"{"mcp":{"lordmouse":{"type":"local","command":["old"]},"servers":{"lordmouse":{"type":"local","command":["\#(helper)"],"environment":{"LORDMOUSE_AGENT_KEY":"\#(k)"}}}}}"#)
        #expect(Connect.link(.openCode) == .keyed)
        try Connect.connect(.openCode, helper: helper)
        #expect(try mcp()["lordmouse"] == nil && key(.openCode) != k && Connect.link(.openCode) == .keyed)
        // A server that happens to be called "servers".
        try put(#"{"mcp":{"servers":{"type":"local","command":["x"],"enabled":true}}}"#)
        try Connect.connect(.openCode, helper: helper)
        #expect(try mcp()["lordmouse"] != nil && (mcp()["servers"] as! [String: Any]).count == 3)
    }

    @Test func windsurfIsCalledDevinNow() throws {
        let h = try home(); Connect.home = h
        try FileManager.default.createDirectory(at: h.appendingPathComponent(".config/devin"), withIntermediateDirectories: true)
        #expect(Connect.installed(.devin) && !Connect.installed(.windsurf))
        try Connect.connect(.devin, helper: helper)
        let root = try JSONSerialization.jsonObject(with: Data(contentsOf: h.appendingPathComponent(".config/devin/mcp_config.json"))) as! [String: Any]
        let mine = (root["mcpServers"] as! [String: Any])["lordmouse"] as! [String: Any]
        #expect(mine["command"] as? String == helper && mine["args"] as? [String] == ["--client", "Devin"])
        #expect(mine["env"] as? [String: String] == [AgentKeys.variable: try key(.devin)])
        #expect(Connect.link(.windsurf) == .none)
    }

    @Test func tomlForCodex() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".codex/config.toml")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        let before = "model = \"gpt-5\"\n\n[mcp_servers.other]\ncommand = \"x\"\n"
        try before.write(to: f, atomically: true, encoding: .utf8)
        try Connect.connect(.codex, helper: helper)
        try Connect.connect(.codex, helper: helper)          // twice gives one entry
        let text = try String(contentsOf: f, encoding: .utf8)
        #expect(text.components(separatedBy: "[mcp_servers.lordmouse]").count == 2)
        #expect(text.contains("[mcp_servers.other]") && text.contains("model = \"gpt-5\""))
        #expect(text.contains("args = [\"--client\", \"Codex\"]"))
        try Connect.disconnect(.codex)
        #expect(try String(contentsOf: f, encoding: .utf8) == before)           // back exactly as it was
    }

    /// Written by hand, the same table may look different. Codex refuses a file that has it twice.
    @Test func tomlWrittenByHandIsFoundToo() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.codex), other = "[mcp_servers.other] # keep\ncommand = \"x\"\nargs = [\n  [\"a\", \"b\"],\n]\n"
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        for head in ["[mcp_servers.lordmouse]", "[mcp_servers.\"lordmouse\"]", "[mcp_servers.'lordmouse']", "[mcp_servers.lordmouse] # mine", "[ mcp_servers . lordmouse ]", "  [\"mcp_servers\".\"lordmouse\"]\t# a ] here", "[mcp_servers.lordmouse]\r"] {
            let end = head.hasSuffix("\r") ? "\r\n" : "\n"
            try (other + head + "\ncommand = \"old\"" + end + "env = { A = \"b\" }" + end + (head.contains("\"") ? "[mcp_servers.\"lordmouse\".env]\nB = \"c\"\n" : "")).write(to: f, atomically: true, encoding: .utf8)
            #expect(Connect.link(.codex) == .keyless, "\(head)")
            try Connect.connect(.codex, helper: helper)
            var text = try String(contentsOf: f, encoding: .utf8)
            #expect(text.components(separatedBy: "lordmouse").filter { $0.hasSuffix("[mcp_servers.") || $0.hasSuffix("[mcp_servers.\"") }.count == 1 && !text.contains("old") && text.contains(other), "\(text)")
            #expect(Connect.link(.codex) == .keyed)
            try Connect.disconnect(.codex)
            text = try String(contentsOf: f, encoding: .utf8)
            #expect(text == other, "\(text)")
        }
        // Names that only look like it, and lines that begin no table.
        for (line, name) in [("[mcp_servers.lordmouse2]", ["mcp_servers", "lordmouse2"]), ("[mcp_servers.\"lord.mouse\"]", ["mcp_servers", "lord.mouse"]), ("[[mcp_servers.lordmouse]]", []), ("[\"a \\\" b\"]", ["a \" b"])] {
            #expect(Connect.tomlTable(line) == name, "\(line)")
        }
        for line in ["[\"a\", \"b\"],", "[\"a\"],", "[1, 2]", "command = \"[mcp_servers.lordmouse]\"", "# [mcp_servers.lordmouse]", "[mcp_servers.lordmouse", ""] { #expect(Connect.tomlTable(line) == nil, "\(line)") }
        #expect(!Connect.connected(.codex))
    }

    /// What can't be read, or has the entry in another form, is left as it is, to the last byte.
    @Test func aFileItCannotReadIsLeftAlone() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.codex)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("old".utf8).write(to: f.appendingPathExtension("before-lordmouse"))
        let odd: [Data] = [Data("# caf".utf8) + [0xE9] + Data("\nmodel = \"x\"\n".utf8), Data("[mcp_servers]\nlordmouse = { command = \"x\" }\n".utf8), Data("mcp_servers.lordmouse.command = \"x\"\n".utf8), Data("mcp_servers = { }\n".utf8), Data("[ mcp_servers ]\n\"lordmouse\".command = \"x\"\n".utf8)]
        for data in odd {
            try data.write(to: f)
            #expect(throws: (any Error).self) { try Connect.connect(.codex, helper: helper) }
            #expect(try Data(contentsOf: f) == data, "\(String(decoding: data, as: UTF8.self))")
        }
        for fine in ["", "[mcp_servers]\nlordmouse2 = { }\n", "[other]\nlordmouse = 1\n", "mcp_servers.other.command = \"x\"\n"] { #expect(!Connect.namesItOtherwise(fine), "\(fine)") }
        // A JSON file that is there but may not be read.
        let j = Connect.url(.cursor); try FileManager.default.createDirectory(at: j.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: j); try Data("{}".utf8).write(to: j.appendingPathExtension("before-lordmouse"))
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: j.path)
        #expect(throws: (any Error).self) { try Connect.connect(.cursor, helper: helper) }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: j.path)
        #expect(try Data(contentsOf: j) == Data("{}".utf8))
    }

    /// Some keep their settings in a folder of their own, with a link to it. The link stays, and so do the rights of the real file.
    @Test func aLinkedFileStaysLinked() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.cursor), real = h.appendingPathComponent("dotfiles/mcp.json"), fm = FileManager.default
        for u in [f, real] { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true) }
        try Data(#"{"mcpServers":{"other":{"command":"x"}}}"#.utf8).write(to: real); try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: real.path)
        try fm.createSymbolicLink(at: f, withDestinationURL: real)
        try Connect.connect(.cursor, helper: helper)
        #expect(try fm.destinationOfSymbolicLink(atPath: f.path) == real.path)
        #expect(try String(contentsOf: real, encoding: .utf8).contains("lordmouse") && fm.attributesOfItem(atPath: real.path)[.posixPermissions] as? Int == 0o600)
        let copy = f.appendingPathExtension("before-lordmouse")
        #expect(try fm.attributesOfItem(atPath: copy.path)[.type] as? FileAttributeType == .typeRegular && !String(contentsOf: copy, encoding: .utf8).contains("lordmouse"))
        try Connect.disconnect(.cursor)
        #expect(try !String(contentsOf: real, encoding: .utf8).contains("lordmouse"))
        // The disk it is on isn't there. The link isn't cut, and nothing says that LordMouse was added.
        try fm.removeItem(at: real)
        for to in [real.path, "../dotfiles/mcp.json"] {
            try fm.removeItem(at: f); try fm.createSymbolicLink(atPath: f.path, withDestinationPath: to)
            #expect(throws: (any Error).self) { try Connect.connect(.cursor, helper: helper) }
            #expect(try fm.destinationOfSymbolicLink(atPath: f.path) == to && !fm.fileExists(atPath: real.path) && !Connect.connected(.cursor))
        }
    }

    /// The table is put at the end of the file, so that is where people write below it.
    @Test func aNoteAtTheEndStays() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.codex), note = "# Work server, off for now\n# [mcp_servers.work]\n# command = \"w\""
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "model = \"x\"\n".write(to: f, atomically: true, encoding: .utf8)
        try Connect.connect(.codex, helper: helper)
        try (String(contentsOf: f, encoding: .utf8) + "\n" + note + "\n").write(to: f, atomically: true, encoding: .utf8)
        for _ in 0..<2 { try Connect.connect(.codex, helper: helper); #expect(try String(contentsOf: f, encoding: .utf8).contains(note) && Connect.link(.codex) == .keyed) }
        try Connect.disconnect(.codex)
        let text = try String(contentsOf: f, encoding: .utf8)
        #expect(text.contains(note) && text.hasPrefix("model") && !text.contains("lordmouse"), "\(text)")
    }

    @Test func aNoteAboveTheNextTableStays() throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.codex), next = "# Work server, from Anna\n[mcp_servers.work]\ncommand = \"w\"\n"
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        for end in ["\n", "\r\n"] {
            try ("model = \"x\"\n\n[mcp_servers.lordmouse]\ncommand = \"old\"\n# mine\n[mcp_servers.lordmouse.env]\nA = \"b\"\n\n" + next).replacingOccurrences(of: "\n", with: end).write(to: f, atomically: true, encoding: .utf8)
            try Connect.connect(.codex, helper: helper); try Connect.disconnect(.codex)
            let text = try String(contentsOf: f, encoding: .utf8)
            #expect(text.contains(next.replacingOccurrences(of: "\n", with: end).trimmingCharacters(in: .whitespacesAndNewlines)) && !text.contains("mine") && !text.contains("lordmouse"), "\(text)")
        }
    }

    /// Comments can't be kept, so the file as it was is, each time, and the person hears where.
    @MainActor @Test func commentsAreCopiedBeforeTheyAreLost() async throws {
        let h = try home(); Connect.home = h
        let f = Connect.url(.vsCode), folder = f.deletingLastPathComponent(), links = Links()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        func put(_ note: String, _ mine: String = "") throws { try "{\n  // \(note)\n  \"servers\": { \"other\": { \"command\": \"x\" }\(mine) }\n}\n".write(to: f, atomically: true, encoding: .utf8) }
        func copies() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains("before-lordmouse") }.sorted() }
        for (i, note) in ["first", "second", "third"].enumerated() {
            try put(note)
            await links.change(.vsCode, true, helper: helper)?.value
            #expect(links.last == .added(.vsCode) && Connect.link(.vsCode) == .keyed)
            let all = try copies(), name = try #require(all.first { links.lost?.hasSuffix(" " + $0) == true })
            #expect(all.count == i + 1)
            #expect(try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8).contains("// \(note)"))
            #expect(((try JSONSerialization.jsonObject(with: Data(contentsOf: f)) as! [String: Any])["servers"] as! [String: Any]).keys.sorted() == ["lordmouse", "other"])
        }
        // Without comments nothing is lost, and there is no other copy.
        await links.change(.vsCode, false, helper: helper)?.value
        #expect(try links.lost == nil && copies().count == 3)
        // An entry in a file with comments is found, so it can be taken out, and that keeps a copy too.
        try put("fourth", #", "lordmouse": { "command": "x" }"#)
        #expect(Connect.link(.vsCode) == .keyless)
        await links.change(.vsCode, false, helper: helper)?.value
        #expect(try links.lost != nil && copies().count == 4 && Connect.link(.vsCode) == .none)
    }

    @Test func brokenFilesAreLeftAlone() throws {
        let h = try home(); Connect.home = h
        let f = h.appendingPathComponent(".cursor/mcp.json")
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "not json {".write(to: f, atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try Connect.connect(.cursor, helper: helper) }
        #expect(try String(contentsOf: f, encoding: .utf8) == "not json {")
    }
}

@Test func updates() {
    #expect(Update.newer("0.1.10", than: "0.1.9"))
    #expect(Update.newer("v0.2", than: "0.1.9"))
    #expect(!Update.newer("0.1.0", than: "0.1.0"))
    #expect(!Update.newer("0.1.0", than: "0.1.1"))           // never back
    #expect(Update.newer("1.0", than: "0.9.9"))
    let json = #"""
    {"tag_name":"v0.1.1","draft":false,"prerelease":false,"body":"Faster.","html_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/tag/v0.1.1",
     "assets":[{"name":"LordMouse.dmg","browser_download_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/download/v0.1.1/LordMouse.dmg"},
               {"name":"LordMouse-0.1.1.dmg","digest":"sha256:ABC","browser_download_url":"https://github.com/ImmersiveMobileDesigns/lordmouse/releases/download/v0.1.1/LordMouse-0.1.1.dmg"}]}
    """#
    let r = Update.parse(Data(json.utf8))
    #expect(r?.version == "0.1.1" && r?.sha256 == "ABC" && r?.download.lastPathComponent == "LordMouse-0.1.1.dmg" && r?.build == nil)
    #expect(Update.parse(Data(json.replacingOccurrences(of: "https://github.com", with: "https://evil.example").utf8)) == nil)
    #expect(Update.parse(Data(json.replacingOccurrences(of: "\"prerelease\":false", with: "\"prerelease\":true").utf8)) == nil)
    // The same version again, told apart by the build number in the file's name.
    func named(_ s: String) -> Update.Release? { Update.parse(Data(json.replacingOccurrences(of: "LordMouse-0.1.1.dmg", with: s).utf8)) }
    #expect(named("LordMouse-0.1.1-9.dmg")?.build == "9" && named("LordMouse-0.1.1-12.dmg")?.build == "12")
    #expect(named("LordMouse-0.1.1-beta.dmg")?.build == nil && named("LordMouse-0.1.1-.dmg")?.build == nil && named("LordMouse-0.1.10-9.dmg")?.build == nil)
    // Earlier files may still be in the same release, in any order.
    func among(_ names: [String]) -> Update.Release? {
        let files = names.map { ["name": $0, "browser_download_url": "https://github.com/ImmersiveMobileDesigns/lordmouse/releases/download/v0.1.0/" + $0, "digest": "sha256:" + $0] }
        return Update.parse(try! JSONSerialization.data(withJSONObject: ["tag_name": "v0.1.0", "assets": files]))
    }
    for names in [["LordMouse-0.1.0.dmg", "LordMouse-0.1.0-9.dmg", "LordMouse-0.1.0-10.dmg", "LordMouse.dmg"], ["LordMouse.dmg", "LordMouse-0.1.0-10.dmg", "LordMouse-0.1.0-9.dmg", "LordMouse-0.1.0.dmg"], ["LordMouse-0.1.0-10.dmg", "LordMouse-0.1.0.dmg"]] {
        let r = among(names); #expect(r?.build == "10" && r?.download.lastPathComponent == "LordMouse-0.1.0-10.dmg" && r?.sha256 == "LordMouse-0.1.0-10.dmg", "\(names)")
    }
    #expect(among(["LordMouse.dmg", "LordMouse-0.1.0.dmg"])?.download.lastPathComponent == "LordMouse-0.1.0.dmg" && among(["LordMouse.dmg"])?.build == nil && among(["notes.txt"]) == nil)
    let mine = (version: "0.1.0", build: "9")
    #expect(Update.newer("0.1.0", build: "10", than: mine))
    #expect(!Update.newer("0.1.0", build: "9", than: mine) && !Update.newer("0.1.0", build: "8", than: mine) && !Update.newer("0.1.0", build: nil, than: mine))
    #expect(Update.newer("0.1.1", build: "1", than: mine) && Update.newer("0.1.1", build: nil, than: mine))
    #expect(!Update.newer("0.0.9", build: "99", than: mine)) // never back
}

@Test func wakePhrase() {
    #expect(Wake.starts("Hey, Lord Mouse, open Safari", with: "Hey LordMouse"))
    #expect(Wake.starts("hey lordmouse", with: "Hey LordMouse"))
    #expect(Wake.starts("Okay LordMouse turn on dark mode", with: "Hey LordMouse"))
    #expect(Wake.starts("Lord Mouse, stop", with: "Hey LordMouse"))
    #expect(!Wake.starts("hey there how are you", with: "Hey LordMouse"))
    #expect(!Wake.starts("the lord of the rings", with: "Hey LordMouse"))
    #expect(Wake.rest("Hey, Lord Mouse, open Safari.", after: "Hey LordMouse") == "open Safari")
    #expect(Wake.rest("Hey LordMouse open Safari", after: "Hey LordMouse") == "open Safari")
    #expect(Wake.rest("Hey Lord Mouse", after: "Hey LordMouse") == "")
    #expect(Wake.starts("Computer, next slide", with: "Computer"))
    #expect(Wake.rest("Computer, next slide", after: "Computer") == "next slide")
}

@Test func wakeGivesUpEarly() {
    #expect(Wake.compatible("", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey, l", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey Lord", with: "Hey LordMouse"))
    #expect(Wake.compatible("Hey Lord Mouse open Saf", with: "Hey LordMouse"))
    #expect(!Wake.compatible("Hey there", with: "Hey LordMouse"))
    #expect(!Wake.compatible("Open the door", with: "Hey LordMouse"))
}

@Test func screenMemory() {
    let f = FileManager.default.temporaryDirectory.appendingPathComponent("lm-recall-\(UUID().uuidString)")
    let r = Recall(home: f, keys: .pretend())
    defer { try? FileManager.default.removeItem(at: f) }
    r.add("Solar panels on a south-facing roof make the most power. Prices fell 12% this year.", title: "Solar guide", app: "Safari", site: "example.com", at: Date().addingTimeInterval(-3600))
    r.add("Meeting notes: ship the café menu on Friday.", title: "Notes", app: "Notes")
    #expect(r.search("solar").first?.title == "Solar guide")
    // A phrase stays together, in whatever quotes the Mac makes of the ones that were typed.
    #expect(["\"most power\"", "“most power”", "„most power“", "« most power »", "「most power」"].allSatisfy { r.search($0).count == 1 })
    #expect(["\"power most\"", "“power most”", "„power most“", "« power most »", "「power most」"].allSatisfy { r.search($0).isEmpty })
    #expect(r.search("power most").count == 1 && RecallFind.terms("“south-facing roof” sol") == ["south facing roof", "sol"])
    #expect(r.search("pan").first?.app == "Safari")                       // words match from their start
    #expect(r.search("cafe").first?.app == "Notes")                       // accents don't matter
    #expect(r.search("\"south facing roof\"").count == 1)
    #expect(r.search("roof facing south\"").count == 1)                   // a stray quote is harmless
    #expect(r.search("solar friday").isEmpty)
    #expect(r.search("NOT OR AND * ( )").isEmpty)                         // search words can't break the query
    #expect(r.search("solar").first?.snippet.contains("«Solar»") == true)
    r.forget(since: Date().addingTimeInterval(-60))
    #expect(r.count == 1)
    #expect(Language.instant("search my screen memory for solar panels") == .recall("solar panels"))
    #expect(Language.instant("find “café menu” in screen memory") == .recall("café menu"))
}

@Test func phoneMessagesAreSealed() {
    let p = Relay.Pairing.fresh()
    #expect(p.room.count >= 22)
    let phone = P256.KeyAgreement.PrivateKey()
    let k = Relay.deviceKey(p, "abcdefgh", phone.publicKey.x963Representation)!
    // The phone works out the same key from the Mac's public key in the QR code.
    let theirs = try! phone.sharedSecretFromKeyAgreement(with: p.mac.publicKey)
        .hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(p.room.utf8), sharedInfo: Data("lordmouse/1 device abcdefgh".utf8), outputByteCount: 32)
    #expect(k == theirs)
    let aad = Relay.aad(p, "p2m", "abcdefgh")
    let sealed = Relay.seal(["t": "do", "request": "open Safari"], with: k, aad)!
    let text = String(data: try! JSONSerialization.data(withJSONObject: sealed), encoding: .utf8)!
    #expect(!text.contains("Safari"))                                                  // the relay can't read it
    #expect(Relay.open(sealed, with: k, aad)?["request"] as? String == "open Safari")
    #expect(Relay.open(sealed, with: k, Relay.aad(p, "m2p", "abcdefgh")) == nil)      // can't be bounced back the other way
    #expect(Relay.open(sealed, with: p.key, aad) == nil)                               // the QR code's key alone can't open it
    let other = Relay.deviceKey(p, "abcdefgh", P256.KeyAgreement.PrivateKey().publicKey.x963Representation)!
    #expect(Relay.open(sealed, with: other, aad) == nil)                               // nor can another phone
    var bad = sealed; var c = Relay.unb64(bad["c"] as! String)!; c[0] ^= 1; bad["c"] = Relay.b64(c)
    #expect(Relay.open(bad, with: k, aad) == nil)                                      // nor a changed message
    let link = Relay.link(p, name: "Studio Mac").absoluteString
    #expect(link.hasPrefix("https://lordmouse.com/phone/#r=") && link.contains("&m="))
    #expect(Relay.check(Data([1, 2, 3])).count == 4)
}
