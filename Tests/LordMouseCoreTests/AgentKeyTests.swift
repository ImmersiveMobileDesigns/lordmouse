import Foundation
import Testing
@testable import LordMouseCore

/// Part of ConnectTests, because both change where the apps' setup files are, and those run one after another.
extension ConnectTests {
    /// The apps whose files LordMouse changes itself. Claude Code's own command makes its change: see aSlowClaudeCodeHoldsNothingUp.
    private var byFile: [Connect.Client] { Connect.Client.allCases.filter { $0 != .claudeCode } }

    @Test func eachAppGetsAKeyOfItsOwn() throws {
        Connect.home = try home()
        for c in byFile { try Connect.connect(c, helper: helper) }
        let keys = try byFile.map(key)
        #expect(Set(keys).count == byFile.count && keys.allSatisfy { $0.count == 43 })        // 32 bytes
        for (c, k) in zip(byFile, keys) { #expect(AgentKeys.app(with: k) == c && Connect.link(c) == .keyed) }
        // Where each app looks for it.
        let open = try JSONSerialization.jsonObject(with: Data(contentsOf: Connect.url(.openCode))) as! [String: Any]
        #expect(((open["mcp"] as! [String: Any])["lordmouse"] as! [String: Any])["environment"] as? [String: String] == [AgentKeys.variable: try key(.openCode)])
        let cursor = try JSONSerialization.jsonObject(with: Data(contentsOf: Connect.url(.cursor))) as! [String: Any]
        #expect(((cursor["mcpServers"] as! [String: Any])["lordmouse"] as! [String: Any])["env"] as? [String: String] == [AgentKeys.variable: try key(.cursor)])
        // LordMouse itself keeps only the fingerprints.
        let kept = "\(UserDefaults.standard.dictionaryRepresentation())"
        for k in keys { #expect(!kept.contains(k) && kept.contains(AgentKeys.fingerprint(k))) }
    }

    @Test func connectingAgainEndsTheOldKey() throws {
        Connect.home = try home()
        for c in [Connect.Client.cursor, .codex] {
            try Connect.connect(c, helper: helper); let first = try key(c)
            try Connect.connect(c, helper: helper); let second = try key(c)
            #expect(first != second && AgentKeys.app(with: first) == nil && AgentKeys.app(with: second) == c)
            try Connect.disconnect(c)
            #expect(AgentKeys.app(with: second) == nil && Connect.link(c) == .none)
        }
    }

    /// A setup file that can't be changed keeps the key it has, and that one goes on working.
    @Test func aConnectThatFailsEndsNothing() throws {
        Connect.home = try home()
        try Connect.connect(.cursor, helper: helper); let k = try key(.cursor)
        try "not json {".write(to: Connect.url(.cursor), atomically: true, encoding: .utf8)
        #expect(throws: (any Error).self) { try Connect.connect(.cursor, helper: helper) }
        #expect(AgentKeys.app(with: k) == .cursor)
        #expect(throws: (any Error).self) { try Connect.disconnect(.cursor) }
        #expect(AgentKeys.app(with: k) == nil)                                    // Remove ends it even then
    }

    @MainActor @Test func appsConnectedBeforeKeysAreToldApart() async throws {
        Connect.home = try home()
        func write(_ c: Connect.Client, _ s: String) throws {
            try FileManager.default.createDirectory(at: Connect.url(c).deletingLastPathComponent(), withIntermediateDirectories: true)
            try s.write(to: Connect.url(c), atomically: true, encoding: .utf8)
        }
        try Connect.connect(.vsCode, helper: helper)
        try write(.cursor, #"{"mcpServers":{"lordmouse":{"command":"x","args":[]}}}"#)
        try write(.codex, "[mcp_servers.lordmouse]\ncommand = \"x\"\n\n[mcp_servers.other]\nenv = { LORDMOUSE_AGENT_KEY = \"\(try key(.vsCode))\" }\n")      // not in LordMouse's own part
        try write(.windsurf, #"{"mcpServers":{"lordmouse":{"command":"x","env":{"LORDMOUSE_AGENT_KEY":"\#(try key(.vsCode))"}}}}"#)                       // another app's
        let links = Links()
        #expect(links.linked == [.vsCode, .cursor, .codex, .windsurf] && links.keyless == [.cursor, .codex, .windsurf])
        await links.change(.cursor, true, helper: helper)?.value
        #expect(links.linked.contains(.cursor) && links.keyless == [.codex, .windsurf])
        await links.change(.codex, false, helper: helper)?.value
        #expect(!links.linked.contains(.codex) && links.keyless == [.windsurf])
        // Codex may write the same thing as a part of its own.
        try FileManager.default.removeItem(at: Connect.url(.codex))
        try Connect.connect(.codex, helper: helper)
        try write(.codex, "[mcp_servers.lordmouse]\ncommand = \"x\"\n\n[mcp_servers.lordmouse.env]\nLORDMOUSE_AGENT_KEY = \"\(try key(.codex))\"\n")
        #expect(Connect.link(.codex) == .keyed)
        try Connect.disconnect(.codex)
        #expect(try !String(contentsOf: Connect.url(.codex), encoding: .utf8).contains("LORDMOUSE"))
    }

    @Test func aKeyDecidesWhoItIsAndANameDoesNot() throws {
        Connect.home = try home()
        try Connect.connect(.cursor, helper: helper); let k = try key(.cursor)
        var line = Visitors()
        let cursor = line.who(1, calls: "Codex", key: k)
        #expect(cursor == .init(id: "cursor", name: "Cursor", known: true))
        #expect(line.who(2, calls: nil, key: k) == cursor)                        // after a restart too
        for wrong in [nil, "", "wrong", AgentKeys.fingerprint(k), k + "x"] {
            let v = line.who(3, calls: "Cursor", key: wrong)
            #expect(!v.known && v.id != "cursor" && v.name == "Cursor")
        }
        // Taken away while it's connected: the yes was for Cursor, so whoever this is now asks again.
        line.letIn(1, cursor); #expect(line.isIn(1, line.who(1, calls: "Codex", key: k)))
        try Connect.disconnect(.cursor)
        #expect(!line.isIn(1, line.who(1, calls: "Cursor", key: k)))
    }

    @Test func withoutAKeyItIsOnlyThisConnection() {
        var line = Visitors()
        let a = line.who(1, calls: "Cursor", key: nil)
        #expect(line.who(1, calls: "Cursor", key: nil).id == a.id && !line.isIn(1, a))
        line.letIn(1, a)
        let renamed = line.who(1, calls: "Codex", key: nil)
        #expect(renamed == a && line.isIn(1, renamed))                            // it keeps the name the person said yes to
        #expect(line.who(2, calls: "Cursor", key: nil).id != a.id && !line.isIn(2, line.who(2, calls: "Cursor", key: nil)))
        line.left(1)
        let back = line.who(1, calls: "Cursor", key: nil)
        #expect(back.id != a.id && !line.isIn(1, back))                           // the same number again is somebody new
        #expect(line.who(4, calls: "typed", key: nil).name == nil)
    }

    @Test func anAgentStopsOnlyItsOwn() throws {
        Connect.home = try home()
        try Connect.connect(.cursor, helper: helper); let k = try key(.cursor)
        var line = Visitors()
        let cursor = line.who(1, calls: nil, key: k), other = line.who(2, calls: "Codex", key: nil), terminal = line.who(3, calls: "Terminal", key: nil)
        let theirs = Run(agent: 1, agentID: cursor.id), its = Run(agent: 2, agentID: other.id), command = Run(agent: 4, agentID: "gone")
        #expect(line.mayStop(theirs, cursor, on: 1) && line.mayStop(its, other, on: 2))
        #expect(line.mayStop(theirs, line.who(5, calls: nil, key: k), on: 5))                 // the same app, connected again
        #expect(!line.mayStop(theirs, other, on: 2) && !line.mayStop(its, cursor, on: 1) && !line.mayStop(command, other, on: 2))
        #expect(!line.mayStop(its, line.who(6, calls: "Codex", key: nil), on: 6))             // only the same name
        #expect(!line.mayStop(theirs, line.who(7, calls: "Cursor", key: nil), on: 7))
        // The person types `lordmouse stop`, and that is a new connection every time.
        #expect([theirs, its, command].allSatisfy { line.mayStop($0, terminal, on: 3) })
        for v in [cursor, other, terminal] {
            #expect(!line.mayStop(nil, v, on: 1) && !line.mayStop(Run(), v, on: 1))           // never the person's own request
            #expect(!line.mayStop(Run(phone: "iPhone"), v, on: 1) && !line.mayStop(Run(scheduled: true), v, on: 1))
        }
    }
}
