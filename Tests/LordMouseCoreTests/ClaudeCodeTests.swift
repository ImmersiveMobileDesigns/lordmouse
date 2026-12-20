import AppKit
import Testing
@testable import LordMouseCore

@Test func readsAReplyWithCalls() throws {
    let r = try ClaudeCode.parse(#"{"type":"result","is_error":false,"result":"","structured_output":{"text":"On it.","calls":[{"name":"press","input":{"id":3}},{"name":"finish","message":"Saved.","success":true}]},"usage":{"input_tokens":120,"output_tokens":30,"cache_read_input_tokens":1000}}"#)
    #expect(r.text == "On it." && r.calls.map(\.name) == ["press", "finish"] && r.calls[0].int("id") == 3 && r.calls[0].id != r.calls[1].id)
    #expect(r.calls[1].string("message") == "Saved." && r.calls[1].bool("success"), "inputs beside the name count too")
    #expect(r.tokens == .init(input: 120, output: 30, cacheRead: 1000))
    let stream = "{\"type\":\"system\"}\n{\"type\":\"result\",\"structured_output\":{\"text\":\"Send is the arrow\",\"calls\":[]}}\n"
    #expect(try ClaudeCode.parse(stream).text == "Send is the arrow")
}
@Test func saysHowToFixALapsedSignIn() {
    #expect { try ClaudeCode.parse(#"{"type":"result","is_error":true,"result":"Failed to authenticate: OAuth session expired"}"#) } throws: { $0.localizedDescription == ClaudeCode.signedOut.text }
    #expect { try ClaudeCode.parse("") } throws: { $0.localizedDescription.contains("didn't answer") }
}
@Test func showsWhoIsSignedIn() {
    let a = ClaudeCode.describe(account: #"{"loggedIn":true,"email":"me@example.com","subscriptionType":"max"}"#)
    #expect(a.signedIn && !a.charged && a.words.english == "Claude Code is signed in with your Claude Max plan as me@example.com.")
    #expect(!ClaudeCode.describe(account: #"{"loggedIn":false}"#).signedIn && !ClaudeCode.describe(account: "not json").signedIn)
}
@Test func aRecordThatCannotBeReadIsNotSignedOut() {
    for unread in ["not json", "", "{}", #"{"loggedIn":"yes"}"#] { #expect(ClaudeCode.describe(account: unread).standing == .unsure, "\(unread)") }
    #expect(ClaudeCode.describe(account: #"{"loggedIn":false}"#, refused: true).standing == .signedOut)
    // A sign-in that has run out still reads as signed in: the refusal is what tells.
    let a = ClaudeCode.describe(account: #"{"loggedIn":true,"subscriptionType":"max"}"#, refused: true)
    #expect(a.standing == .unsure && !a.signedIn && a.words.english.contains("Check connection"))
}
@Test func theDoctorTicksClaudeCodeOnlyWhenItAnswers() async {
    let on = ClaudeCode.describe(account: #"{"loggedIn":true,"email":"me@example.com","subscriptionType":"max"}"#), unsure = ClaudeCode.describe(account: "")
    let good = await ClaudeCode.checkup(on) {}
    #expect(good.ok && !good.words.contains("example.com"), "an agent reads this")
    let bad = await ClaudeCode.checkup(on) { throw Cloud.Problem.http(ClaudeCode.signedOut) }
    #expect(!bad.ok && bad.words == ClaudeCode.signedOut.english)
    #expect(await ClaudeCode.checkup(unsure) {}.ok)
    let out = await ClaudeCode.checkup(ClaudeCode.describe(account: #"{"loggedIn":false}"#)) { Issue.record("asked Claude with no sign-in") }
    #expect(!out.ok)
}
@Test func saysItForTheBackupsPlace() {
    for said in [ClaudeCode.notFound, ClaudeCode.signedOut] {
        let e = ClaudeCode.asBackup(Cloud.Problem.http(said)).localizedDescription
        #expect(e.contains("backup") && e.contains("Use my Claude plan"))
    }
    #expect(ClaudeCode.asBackup(Cloud.Problem.http(Said("Other."))).localizedDescription == "Other.")
}
/// Anthropic's terms: an app that runs Claude Code may not take away any of the ways it can sign in.
@Test func leavesThePersonsOwnKeyAlone() {
    let e = ClaudeCode.environment(URL(fileURLWithPath: "/opt/tools/claude"), from: ["ANTHROPIC_API_KEY": "k", "ANTHROPIC_AUTH_TOKEN": "t", "CLAUDE_CODE_OAUTH_TOKEN": "o", "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "HOME": "/h"])
    #expect(e["ANTHROPIC_API_KEY"] == "k" && e["ANTHROPIC_AUTH_TOKEN"] == "t" && e["CLAUDE_CODE_OAUTH_TOKEN"] == "o" && e["HOME"] == "/h")
    #expect(e["CLAUDECODE"] == nil && e["CLAUDE_CODE_ENTRYPOINT"] == nil && e["PATH"]!.hasPrefix("/opt/tools:"))
    #expect(ClaudeCode.hasKey(["ANTHROPIC_API_KEY": "k"]) && !ClaudeCode.hasKey(["ANTHROPIC_API_KEY": ""]) && !ClaudeCode.hasKey(["CLAUDE_CODE_OAUTH_TOKEN": "o"]))
}
@Test func saysWhenRequestsAreChargedToAKey() {
    for s in [#"{"loggedIn":true,"authMethod":"api_key","apiKeySource":"ANTHROPIC_API_KEY"}"#, #"{"loggedIn":true,"authMethod":"claude.ai","apiKeySource":"/login managed key"}"#, #"{"loggedIn":true,"authMethod":"api_key_helper"}"#, #"{"loggedIn":true,"authMethod":"third_party"}"#] {
        let a = ClaudeCode.describe(account: s)
        #expect(a.signedIn && a.charged && a.words.english.contains("charged"), "\(s)")
    }
    for s in [#"{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"pro"}"#, #"{"loggedIn":true,"authMethod":"oauth_token","apiKeySource":"none"}"#, #"{"loggedIn":false,"authMethod":"none"}"#] {
        #expect(!ClaudeCode.describe(account: s).charged, "\(s)")
    }
    #expect(Spend.price(.claudeCode, "opus", charged: false) == Spend.Price(input: 0, output: 0, cacheRead: 0))
    #expect(Spend.price(.claudeCode, "opus", charged: true) == Spend.price(.claude, "claude-opus-5-6"))
    #expect(Spend.price(.claudeCode, "claude-haiku-5-5", charged: true)?.output == 0.5 && Spend.price(.claudeCode, "default", charged: true) == nil)
}
@Test func findsClaudeHoweverItWasInstalled() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-find-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    func put(_ p: String, _ mode: Int = 0o755) throws -> String {
        let f = root.appendingPathComponent(p)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: f); try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: f.path)
        return f.path
    }
    func look(_ path: [String] = []) -> String? { ClaudeCode.find(path: path, home: root.path, shared: [])?.path }
    #expect(look() == nil)
    _ = try put(".bun/bin/claude", 0o644); #expect(look() == nil, "not a program")
    _ = try put(".nvm/versions/node/v9.1.0/bin/claude"); let new = try put(".nvm/versions/node/v22.0.0/bin/claude"); #expect(look() == new)
    let native = try put(".local/bin/claude"); #expect(look() == native)
    let first = try put("tools/claude"); #expect(look([root.path + "/tools"]) == first)
}
@Test func theModelMenuStartsWithTheNamesThatStayNewest() {
    let m = ClaudeCode.menu(["claude-sonnet-6"])
    #expect(Array(m.prefix(4)) == ["default", "opus", "sonnet", "haiku"] && m.contains("claude-sonnet-6"))
    #expect(m.firstIndex(of: "claude-fable-5-2")! < m.firstIndex(of: "claude-opus-5-6")! && m.firstIndex(of: "claude-sonnet-6")! < m.firstIndex(of: "claude-sonnet-5-6")!)
    #expect(!ClaudeCode.arguments(model: "default", effort: nil, stream: true).contains("--model"))
}

/// These run a stand-in for the claude program, found through PATH, so one at a time.
@Suite(.serialized) struct ClaudeProgramTests {
    /// It notes how the Mac's list of running programs shows it, its settings, its instructions and what it is sent, and answers every message.
    func withFake(_ body: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-fake-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fake = root.appendingPathComponent("claude")
        try """
            #!/bin/sh
            cd '\(root.path)'
            ps -ww -o args= -p $$ >> list; env >> settings
            while [ $# -gt 0 ]; do [ "$1" = --system-prompt-file ] && f=$2; shift; done
            cat "$f" >> told; stat -f %Lp "$f" >> modes; echo START >> log
            while IFS= read -r l; do
              printf 'GOT %s\\n' "$l" >> log
              printf '%s\\n' '{"type":"system"}' '{"type":"result","structured_output":{"text":"ok","calls":[{"name":"press","input":{"id":2}}]}}'
            done
            """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        let was = ProcessInfo.processInfo.environment["PATH"] ?? ""
        setenv("PATH", root.path + ":" + was, 1)
        defer { setenv("PATH", was, 1); try? FileManager.default.removeItem(at: root) }
        try await body(root)
    }
    func read(_ root: URL, _ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
    /// The last piece of a message it was sent.
    static func lastPiece(_ got: String) -> String? {
        ((ClaudeCode.object(String(got.dropFirst(4)))?["message"] as? [String: Any])?["content"] as? [[String: Any]])?.last?["text"] as? String
    }
    /// The instruction files that are there now.
    func files() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: ClaudeCode.folder(ClaudeCode.Told.place).path).filter { $0.hasPrefix("\(getpid())-") } }
    func wait(_ until: () throws -> Bool) async throws { for _ in 0..<500 where try !until() { try await Task.sleep(for: .milliseconds(10)) }; #expect(try until()) }

    @Test func aRefusedSignInIsRememberedUntilOneWorks() async throws {
        defer { ClaudeCode.refused = false }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-lapsed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        // Signed in on its own record, but it answers only once there is a file called "good".
        try """
            #!/bin/sh
            [ "$1" = auth ] && { echo '{"loggedIn":true,"subscriptionType":"max"}'; exit 0; }
            if [ -f '\(root.path)/good' ]; then echo '{"type":"result","structured_output":{"text":"OK","calls":[]}}'
            else echo '{"type":"result","is_error":true,"result":"Failed to authenticate: OAuth session expired"}'; fi
            """.write(to: root.appendingPathComponent("claude"), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path + "/claude")
        let was = ProcessInfo.processInfo.environment["PATH"] ?? "", kept = UserDefaults.standard.object(forKey: "claudeCode.charged")
        setenv("PATH", root.path + ":" + was, 1)
        defer { setenv("PATH", was, 1); UserDefaults.standard.set(kept, forKey: "claudeCode.charged"); try? FileManager.default.removeItem(at: root) }
        #expect(await ClaudeCode.account().standing == .signedIn)
        await #expect(throws: (any Error).self) { try await ClaudeCode.answers("sonnet") }
        #expect(await ClaudeCode.account().standing == .unsure)
        await #expect(throws: (any Error).self) { try await ClaudeCode.noted { throw Cloud.Problem.offline(Said("Slow.")) } }
        #expect(ClaudeCode.refused, "another problem says nothing about the sign-in")
        try Data().write(to: root.appendingPathComponent("good"))
        try await ClaudeCode.answers("sonnet")
        #expect(await ClaudeCode.account().standing == .signedIn)
    }

    @Test func nothingPrivateIsInTheListOfRunningPrograms() async throws {
        try await withFake { root in
            let rules = "Rules.\nThe person's notes: my door code is 4417, ünïcode too."
            let cloud = Cloud(.init(provider: .claudeCode, model: "sonnet"))
            // A question of its own, then a task with tools.
            var one = cloud.conversation(system: rules, tools: [])
            cloud.ask(&one, "Has the parcel for Priya come?")
            _ = try await cloud.send(&one)
            var c = cloud.conversation(system: rules, tools: [.init("press", "Press it.")])
            cloud.ask(&c, "Goal: write to Priya")
            _ = try await cloud.send(&c)
            #expect(try files().isEmpty, "deleted once it has answered")

            let list = read(root, "list"), settings = read(root, "settings"), told = read(root, "told")
            #expect(list.contains("--system-prompt-file") && list.contains("--strict-mcp-config") && list.contains("sonnet"))
            for secret in ["4417", "door", "notes", "Rules", "Priya", "parcel"] { #expect(!list.contains(secret) && !settings.contains(secret), "\(secret)") }
            #expect(told.contains(rules + "\n\n" + ClaudeCode.rules) && told.contains(ClaudeCode.rules + "\n\nLordMouse's tools") && told.contains(rules + ClaudeCode.plain), "both were told everything, word for word")
            #expect(settings.components(separatedBy: "CLAUDE_CODE_DISABLE_ATTACHMENTS=1").count == 3 && settings.components(separatedBy: "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1").count == 3)
            #expect(read(root, "modes") == "600\n600\n", "only the person can read it")
            #expect(read(root, "log").contains("Priya"))
        }
    }

    @Test func instructionsAreDeletedHoweverItEnds() async throws {
        try await withFake { root in
            let claude = ClaudeCode()
            await claude.warm("sonnet", .low, system: "First")
            try await wait { read(root, "modes") == "600\n" }
            let first = try files(); #expect(first.count == 1)
            await claude.warm("sonnet", .low, system: "Second")             // never asked anything, and closed for another
            try await wait { read(root, "modes") == "600\n600\n" }
            let second = try files(); #expect(second.count == 1 && second != first)
            NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: nil)      // LordMouse quits
            #expect(try files().isEmpty)

            // One that crashed can't tidy up, so the next one does. What belongs to a LordMouse still running stays.
            let gone = Process(); gone.executableURL = URL(fileURLWithPath: "/usr/bin/true"); try gone.run(); gone.waitUntilExit()
            let d = try ClaudeCode.folder(ClaudeCode.Told.place), left = d.appendingPathComponent("\(gone.processIdentifier)-left"), other = d.appendingPathComponent("\(getppid())-other")
            defer { try? FileManager.default.removeItem(at: other) }
            for f in [left, other] { try Data("notes".utf8).write(to: f) }
            let next = try ClaudeCode.Told("Third")
            #expect(!FileManager.default.fileExists(atPath: left.path) && FileManager.default.fileExists(atPath: other.path))
            next.delete()
        }
        // It can't be started: nothing stays behind.
        let was = ProcessInfo.processInfo.environment["PATH"] ?? "", root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-broken-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data([0, 1, 2]).write(to: root.appendingPathComponent("claude")); try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: root.path + "/claude")
        setenv("PATH", root.path + ":" + was, 1); defer { setenv("PATH", was, 1); try? FileManager.default.removeItem(at: root) }
        #expect(throws: (any Error).self) { try ClaudeCode.Running([], system: "Fourth") }
        #expect(try files().isEmpty)
    }

    @Test func oneProcessStaysOpenForATask() async throws {
        try await withFake { root in
            let cloud = Cloud(.init(provider: .claudeCode, model: "sonnet"))
            var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.", ["id": ["type": "integer"]], required: ["id"])])
            cloud.ask(&c, "Goal: press Save", pictures: [Data([1, 2, 3])])
            let r = try await cloud.send(&c)
            #expect(r.text == "ok" && r.calls.first?.int("id") == 2)
            cloud.answer(&c, [.init(id: r.calls[0].id, text: "Pressed Save")], then: "Now")
            _ = try await cloud.send(&c)
            #expect(c.messages.map { $0["role"] as! String } == ["user", "assistant", "tool", "user", "assistant"])
            // Another conversation gets a process of its own.
            var other = cloud.conversation(system: "rules", tools: c.tools)
            cloud.ask(&other, "Goal: press Cancel")
            _ = try await cloud.send(&other)

            let lines = read(root, "log").split(separator: "\n").map(String.init)
            #expect(lines.filter { $0.hasPrefix("START") }.count == 2)
            let got = lines.filter { $0.hasPrefix("GOT") }
            #expect(got.count == 3)
            #expect(got[0].contains("Goal: press Save") && got[0].contains("image/jpeg") && got[0].contains("AQID"))
            #expect(read(root, "told").contains("- press: Press it.") && !got[0].contains("- press:"), "the tools are part of the instructions")
            #expect(got.allSatisfy { Self.lastPiece($0) == ClaudeCode.next }, "what is on screen is never the last piece")
            #expect(got[1].contains("Pressed Save") && !got[1].contains("Goal:") && !got[1].contains("- press:"), "only what is new is sent")
            #expect(got[2].contains("press Cancel") && !got[2].contains("Pressed Save"))
        }
    }
}
