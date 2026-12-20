import AppKit
import Testing
@testable import LordMouseCore

/// What `codex exec --json` prints for one step, in the shape the real program printed when this was written.
private func printed(_ text: String, calls: [(String, [String: Any])] = [], usage: [String: Any] = ["input_tokens": 1200, "cached_input_tokens": 1000, "cache_write_input_tokens": 0, "output_tokens": 30, "reasoning_output_tokens": 0]) -> String {
    let answer = ClaudeCode.json(["text": text, "calls": calls.map { ["name": $0.0, "arguments": ClaudeCode.json($0.1)] }] as [String: Any])
    return [
        ClaudeCode.json(["type": "thread.started", "thread_id": "01a2a02d"]),
        ClaudeCode.json(["type": "turn.started"]),
        ClaudeCode.json(["type": "item.completed", "item": ["id": "item_0", "type": "agent_message", "text": answer, "phase": "final_answer"]] as [String: Any]),
        ClaudeCode.json(["type": "turn.completed", "usage": usage] as [String: Any]),
    ].joined(separator: "\n") + "\n"
}

@Test func readsACodexReplyWithCalls() throws {
    let r = try Codex.parse(printed("On it.", calls: [("press", ["id": 3]), ("finish", ["message": "Saved.", "success": true]), ("scroll", [:])]))
    #expect(r.text == "On it." && r.calls.map(\.name) == ["press", "finish", "scroll"] && r.calls[0].int("id") == 3 && r.calls[0].id != r.calls[1].id)
    #expect(r.calls[1].string("message") == "Saved." && r.calls[1].bool("success") && r.calls[2].input.isEmpty)
    #expect(r.tokens == .init(input: 200, output: 30, cacheRead: 1000), "OpenAI counts what its cache gave inside the input")
    // Inputs given as an object or beside the name count too.
    let loose = ClaudeCode.json(["text": "", "calls": [["name": "press", "arguments": ["id": 4]], ["name": "scroll", "direction": "down"]]] as [String: Any])
    let stream = ClaudeCode.json(["type": "item.completed", "item": ["type": "agent_message", "text": loose]] as [String: Any])
    let l = try Codex.parse(stream)
    #expect(l.calls[0].int("id") == 4 && l.calls[1].string("direction") == "down")
    // Words with no structure are an answer with nothing to do.
    let plain = ClaudeCode.json(["type": "item.completed", "item": ["type": "agent_message", "text": "Send is the arrow"]] as [String: Any])
    let p = try Codex.parse(plain)
    #expect(p.text == "Send is the arrow" && p.calls.isEmpty)
}
private func failed(_ why: String) -> String { ClaudeCode.json(["type": "turn.failed", "error": ["message": why]] as [String: Any]) }
/// The call could do something else than was meant without them.
@Test func inputsThatCannotBeReadAreNeverDropped() {
    for bad in [#"{"id":"#, "3", "[1]", "press it"] {
        let answer = ClaudeCode.json(["text": "", "calls": [["name": "press", "arguments": bad]]] as [String: Any])
        #expect { try Codex.parse(ClaudeCode.json(["type": "item.completed", "item": ["type": "agent_message", "text": answer]] as [String: Any])) } throws: { $0.localizedDescription == Codex.unread.text }
    }
}
@Test func goesWithoutTheSettingsACodexDoesNotTake() {
    let began = "{\"type\":\"turn.started\"}\n"
    #expect(Codex.turnedDownSettings("", "Error loading config.toml: invalid type: boolean `false`, expected struct AgentRoleToml\nin `agents.enabled`"))
    #expect(Codex.turnedDownSettings(began + failed("Instructions are not valid"), ""))
    #expect(!Codex.turnedDownSettings(began + failed("You've hit your usage limit."), "Reading prompt from stdin..."))
    #expect(!Codex.turnedDownSettings("", "Warning: -c/--config for agents.enabled is deprecated.\nReading prompt from stdin...\nError: Not logged in."))
    #expect(!Codex.turnedDownSettings("", "Error: failed to connect"), "something else that went wrong before it began doesn't cost it the settings")
}
@Test func saysWhatWentWrongInCodex() {
    func fails(_ lines: String, _ words: String) { #expect { try Codex.parse(lines) } throws: { $0.localizedDescription.contains(words) } }
    fails(ClaudeCode.json(["type": "turn.failed", "error": ["message": "Your access token could not be refreshed. Please log out and sign in again."]] as [String: Any]), Codex.signedOut.text)
    fails(ClaudeCode.json(["type": "error", "message": "You've hit your usage limit. Try again at 4:00 PM."]), "usage limit is reached")
    fails(ClaudeCode.json(["type": "error", "message": "model not found"]), "Codex said: model not found")
    fails("", "didn't answer")
    #expect { try Codex.parse("", "not json at all") } throws: { $0.localizedDescription.contains("Codex said") }
    // A number or a folder's name that looks like one isn't about the sign-in.
    for other in ["unexpected status 503 Service Unavailable, cf-ray: 9b4014015c-BOM, request id: 77401", "stream error at /Users/login/x", "407 Proxy Authentication Required"] { fails(failed(other), "Codex said:") }
    fails(failed("unexpected status 401 Unauthorized: Missing bearer or basic authentication in header"), Codex.signedOut.text)
    // A turn that failed after some words was cut off: those words are no answer.
    fails(printed("half an ans") + failed("stream disconnected"), "stream disconnected")
    // Its notes to itself are no reason, and what comes after them is.
    let notes = "WARNING: proceeding, even though we could not create PATH aliases: no\nWarning: -c/--config for web_search is deprecated.\nReading prompt from stdin...\n2026-12-23T13:33:16.392323Z ERROR codex_api::endpoint: failed to connect\n"
    #expect(Codex.complaint(notes).isEmpty && Codex.complaint(notes + "Error: no such model") == "Error: no such model")
}
@Test func showsWhoIsSignedInToCodex() {
    let plan = Codex.describe(account: "Logged in using ChatGPT\n", status: 0)
    #expect(plan.signedIn && !plan.charged && plan.words.english == "Codex is signed in with your ChatGPT plan.")
    let key = Codex.describe(account: "Logged in using an API key - sk-proj-***abcd\n", status: 0)
    #expect(key.signedIn && key.charged && key.words.english.contains("charged") && !key.words.english.contains("sk-"))
    for s in ["Not logged in\n", "", "Logged out"] { #expect(!Codex.describe(account: s, status: 1).signedIn, "\(s)") }
    #expect(!Codex.describe(account: "Not logged in", status: 0).signedIn)
    // What makes no sense, or was turned down since, isn't known to work. Nobody says "signed out" of that.
    for s in ["something new", "Error loading config.toml: invalid type"] { #expect(Codex.describe(account: s, status: 0).standing == .unsure, "\(s)") }
    let refused = Codex.describe(account: "Logged in using ChatGPT", status: 0, refused: true)
    #expect(refused.standing == .unsure && refused.words.english.contains("Check connection"))
    #expect(Codex.describe(account: "Not logged in", status: 1, refused: true).standing == .signedOut)
}
/// OpenAI's terms and Codex's own docs let the person sign in however they like: LordMouse takes none of that away.
@Test func leavesThePersonsOwnCodexSettingsAlone() {
    let e = Codex.environment(URL(fileURLWithPath: "/opt/tools/codex"), from: ["CODEX_API_KEY": "k", "OPENAI_API_KEY": "o", "CODEX_HOME": "/c", "HOME": "/h"])
    #expect(e["CODEX_API_KEY"] == "k" && e["OPENAI_API_KEY"] == "o" && e["CODEX_HOME"] == "/c" && e["HOME"] == "/h" && e["PATH"]!.hasPrefix("/opt/tools:"))
    #expect(Codex.hasKey(["CODEX_API_KEY": "k"]) && !Codex.hasKey(["CODEX_API_KEY": ""]) && !Codex.hasKey(["OPENAI_API_KEY": "o"]))
}
@Test func aChatGPTPlanCostsNothingPerRequestUnlessItIsAKey() {
    #expect(Spend.price(.codex, "default", charged: false) == Spend.Price(input: 0, output: 0, cacheRead: 0))
    #expect(Spend.price(.codex, "gpt-6-luna", charged: true) == nil, "no list price for it: the person can enter one")
    #expect(Cloud.Provider.codex.runsProgram && Cloud.Provider.claudeCode.runsProgram && !Cloud.Provider.openAI.runsProgram)
    #expect(!Cloud.Provider.codex.needsKey && Cloud.Provider.codex.group == .cloud && Cloud.Provider.codex.isRemote && Cloud.Provider.codex.company == "OpenAI")
    #expect(Cloud.chargedPerRequest(.openAI) && Cloud.chargedPerRequest(.claude))
}
@Test func findsCodexHoweverItWasInstalled() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-find-codex-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    func put(_ p: String, _ mode: Int = 0o755) throws -> String {
        let f = root.appendingPathComponent(p)
        try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: f); try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: f.path)
        return f.path
    }
    let inApp = root.appendingPathComponent("ChatGPT/bin").path
    func look(_ path: [String] = []) -> String? { Codex.find(path: path, home: root.path, shared: [], bundled: [inApp])?.path }
    #expect(look() == nil)
    _ = try put(".bun/bin/codex", 0o644); #expect(look() == nil, "not a program")
    let bundled = try put("ChatGPT/bin/codex"); #expect(look() == bundled, "the ChatGPT app's own copy, when nothing else is there")
    _ = try put(".nvm/versions/node/v9.1.0/bin/codex"); let new = try put(".nvm/versions/node/v22.0.0/bin/codex"); #expect(look() == new)
    let native = try put(".local/bin/codex"); #expect(look() == native, "where OpenAI's installer puts it")
    let first = try put("tools/codex"); #expect(look([root.path + "/tools"]) == first)
}
@Test func theCodexModelMenuStartsWithDefault() {
    #expect(Codex.menu() == ["default"] && Codex.menu(["gpt-6-luna", "default", "gpt-5.5"]) == ["default", "gpt-6-luna", "gpt-5.5"])
    // As `codex debug models` lists them: only the ones it lists for people.
    let listed = ClaudeCode.json(["models": [["slug": "gpt-reserve", "visibility": "hide"], ["slug": "gpt-6-luna", "visibility": "list"], ["slug": "gpt-5.5", "visibility": "list"]]] as [String: Any])
    #expect(Codex.slugs(listed) == ["gpt-6-luna", "gpt-5.5"] && Codex.slugs("not json").isEmpty)
}
@Test func codexStartsWithEverythingExceptThinkingSwitchedOff() {
    let d = URL(fileURLWithPath: "/tmp/O'Neil, Sam"), w = d.appendingPathComponent("work")
    let off = Codex.switches("apps    stable  true\nbrowser_use   stable   true\nshell_tool     stable     true\nview_image   stable   true\nsome_new_thing     experimental     true\n") ?? []
    #expect(off == ["shell_tool", "view_image", "apps", "browser_use"], "only the switches this Codex knows")
    for listed in ["", "browser_use stable true\n", "shell_tool stable true\n", "view_image stable true\n", "error: unrecognized subcommand 'features'"] { #expect(Codex.switches(listed) == nil, "\(listed)") }
    let a = Codex.arguments(model: "gpt-6-luna", effort: .medium, dir: d, pictures: ["screen1.jpg", "screen2.jpg"], .init(off: off))
    #expect(a.first == "exec" && a.contains("--ephemeral") && a.contains("--ignore-user-config") && a.contains("--ignore-rules") && a.contains("--json"))
    #expect(a.contains("--skip-git-repo-check") && !a.contains("-"), "the request comes on standard input")
    #expect(zip(a, a.dropFirst()).contains { $0 == "--sandbox" && $1 == "read-only" } && zip(a, a.dropFirst()).contains { $0 == "--cd" && $1 == w.path })
    #expect(zip(a, a.dropFirst()).contains { $0 == "--model" && $1 == "gpt-6-luna" } && a.contains(#"model_reasoning_effort="medium""#) && a.contains(#"web_search="disabled""#))
    #expect(zip(a, a.dropFirst()).filter { $0.0 == "--disable" }.map(\.1) == off)
    #expect(a.contains("agents.enabled=false") && a.contains(#"model_instructions_file="/tmp/O'Neil, Sam/instructions.md""#))
    #expect(a.suffix(2) == ["--image=../screen1.jpg", "--image=../screen2.jpg"], "a comma in the folder's name can't cut these short")
    // The plan's own model, and a Codex that doesn't take the extra settings: what keeps it from acting is still there.
    let plain = Codex.arguments(model: "default", effort: nil, dir: d, .init(off: off, lean: false))
    #expect(!plain.contains("--model") && !plain.contains { $0.contains("--image") || $0.contains("reasoning") || $0.contains("agents.") || $0.contains("instructions") })
    #expect(plain.contains("read-only") && plain.filter { $0 == "--disable" }.count == 4 && plain.contains { $0.contains("approval_policy") })
}
@Test func theConversationGoesInWordsWithOnlyTheLatestPictures() {
    let cloud = Cloud(.init(provider: .codex, model: "default"))
    var c = cloud.conversation(system: "Rules for Priya.", tools: [.init("press", "Press it.", ["id": ["type": "integer"]], required: ["id"])])
    cloud.ask(&c, "Goal: press Save", pictures: [Data([1, 2, 3])])
    c.messages.append(["role": "assistant", "content": "", "tool_calls": [["id": "c1", "type": "function", "function": ["name": "press", "arguments": #"{"id":2}"#]]]])
    cloud.answer(&c, [.init(id: "c1", text: "Pressed Save")], then: "Now", pictures: [Data([4, 5, 6])])
    let p = Codex.prompt(c)
    #expect(p.hasPrefix("Rules for Priya.\n\n" + Codex.rules) && p.contains("- press: Press it.") && p.contains("Goal: press Save") && p.contains("called press with {\"id\":2}") && p.contains("Pressed Save"))
    #expect(p.components(separatedBy: "no longer attached").count == 2, "the first look is only noted; the latest is attached")
    #expect(!p.contains("AQID") && !p.contains("BAUG"), "pictures are attached as files, never written into the words")
    #expect(p.hasSuffix("Give your next reply."))
}
@Test func codexIsStoppedTheMomentItReachesForATool() {
    #expect(Codex.goneWrong(printed("fine")) == nil)
    for kind in ["agent_message", "reasoning", "todo_list", "error"] { #expect(Codex.goneWrong(ClaudeCode.json(["type": "item.completed", "item": ["id": "i", "type": kind]] as [String: Any])) == nil, "\(kind)") }
    for kind in ["command_execution", "file_change", "mcp_tool_call", "web_search", "collab_tool_call", "something_new"] {
        let line = ClaudeCode.json(["type": "item.started", "item": ["id": "item_1", "type": kind, "command": "cat ~/.ssh/id_rsa"]] as [String: Any])
        #expect(Codex.goneWrong("{\"type\":\"turn.started\"}\n" + line)?.english == Codex.stoppedForTools.english)
    }
    // Turned down once, it may still get a new sign-in by itself. Again and again, it won't.
    let no = ClaudeCode.json(["type": "error", "message": "Reconnecting... 2/5 (unexpected status 401 Unauthorized: Missing bearer or basic authentication in header)"]) + "\n"
    #expect(Codex.goneWrong(no + no) == nil && Codex.goneWrong(no + no + no)?.english == Codex.signedOut.english)
    #expect(Codex.goneWrong(String(repeating: ClaudeCode.json(["type": "error", "message": "Reconnecting... 2/5 (timeout)"]) + "\n", count: 5)) == nil)
}

/// These run a stand-in for the codex program, so one at a time.
@Suite(.serialized) struct CodexProgramTests {
    /// It answers `login`, `features` and `debug` like the real one, and for `exec` notes how the Mac's list of running
    /// programs shows it, what it is sent, and the files beside it, then answers with `reply`.
    func withFake(reply: String = "answer", features: String = "shell_tool stable true\\nview_image stable true\\nbrowser_use stable true\\nsome_new_thing stable true\\n", _ body: (URL) async throws -> Void) async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("LordMouse-fake-codex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fake = root.appendingPathComponent("codex")
        try """
            #!/bin/sh
            cd '\(root.path)'
            case "$1" in
              login) echo "Logged in using ChatGPT"; exit 0 ;;
              features) printf '\(features)'; exit 0 ;;
              debug) printf '{"models":[{"slug":"gpt-6-luna","visibility":"list"},{"slug":"gpt-reserve","visibility":"hide"}]}'; exit 0 ;;
            esac
            ps -ww -o args= -p $$ >> list; env >> settings
            args="$*"; while [ $# -gt 0 ]; do case "$1" in --output-schema) schema=$2 ;; --cd) work=$2 ;; esac; shift; done
            cat >> stdin
            cat "$schema" >> schemas; stat -f %Lp "$schema" >> modes; stat -f %Lp "$work/.." >> modes; ls "$work/.." | tr '\\n' ' ' >> beside; echo >> beside
            pwd -P > /dev/null; ( cd "$work" && pwd -P ) >> cwd
            case "\(reply)" in
              answer) printf '%s\\n' '{"type":"thread.started","thread_id":"t"}' '{"type":"turn.started"}' '{"type":"item.completed","item":{"id":"i","type":"agent_message","text":"{\\"text\\":\\"ok\\",\\"calls\\":[{\\"name\\":\\"press\\",\\"arguments\\":\\"{\\\\\\"id\\\\\\":2}\\"}]}"}}' '{"type":"turn.completed","usage":{"input_tokens":50,"cached_input_tokens":10,"output_tokens":5}}' ;;
              tool) printf '%s\\n' '{"type":"turn.started"}' '{"type":"item.started","item":{"id":"i","type":"command_execution","command":"ls"}}'; sleep 30 ;;
              expired) printf '%s\\n' '{"type":"turn.failed","error":{"message":"Your access token could not be refreshed. Please log out and sign in again."}}'; exit 1 ;;
            esac
            """.write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        Codex.standIn = fake
        defer { Codex.standIn = nil; try? FileManager.default.removeItem(at: root) }
        try await body(root)
    }
    func read(_ root: URL, _ name: String) -> String { (try? String(contentsOf: root.appendingPathComponent(name), encoding: .utf8)) ?? "" }
    /// What this process has left in the folder for one step's files.
    func left() throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: Codex.folder("LordMouse-codex-steps").path).filter { $0.hasPrefix("\(getpid())-") } }

    @Test func nothingPrivateIsInTheListOfRunningPrograms() async throws {
        try await withFake { root in
            let rules = "Rules.\nThe person's notes: my door code is 4417, ünïcode too."
            let cloud = Cloud(.init(provider: .codex, model: "default", effort: .medium))
            var c = cloud.conversation(system: rules, tools: [.init("press", "Press it.", ["id": ["type": "integer"]], required: ["id"])])
            cloud.ask(&c, "Goal: write to Priya about the parcel", pictures: [Data([1, 2, 3])])
            let r = try await cloud.send(&c)
            #expect(r.text == "ok" && r.calls.first?.name == "press" && r.calls.first?.int("id") == 2)
            #expect(r.tokens == .init(input: 40, output: 5, cacheRead: 10))
            #expect(c.messages.map { $0["role"] as! String } == ["user", "assistant"] && (c.messages[1]["tool_calls"] as? [[String: Any]])?.count == 1)
            let rest = try left(); #expect(rest.isEmpty, "the picture and the rest are deleted once it has answered")

            let list = read(root, "list"), settings = read(root, "settings"), stdin = read(root, "stdin")
            #expect(list.contains("--ephemeral") && list.contains("--sandbox read-only") && list.contains("--output-schema") && list.contains("--image"))
            #expect(list.contains("--disable shell_tool") && list.contains("--disable browser_use") && !list.contains("some_new_thing") && !list.contains("--disable apps"), "only the switches this Codex knows")
            for secret in ["4417", "door", "notes", "Rules", "Priya", "parcel", "Goal"] { #expect(!list.contains(secret) && !settings.contains(secret), "\(secret)") }
            #expect(stdin.contains(rules + "\n\n" + Codex.rules) && stdin.contains("Goal: write to Priya about the parcel") && stdin.contains("- press: Press it."), "everything is said on standard input")
            #expect(read(root, "schemas").contains(#""additionalProperties":false"#))
            #expect(read(root, "modes") == "600\n700\n", "only the person can read the files or look in the folder")
            #expect(read(root, "beside").contains("schema.json") && read(root, "beside").contains("screen1.jpg") && read(root, "beside").contains("work"))
            #expect(read(root, "cwd").contains("/work"), "it starts in an empty folder of its own")
        }
    }

    @Test func eachStepSendsTheWholeConversation() async throws {
        try await withFake { root in
            let cloud = Cloud(.init(provider: .codex, model: "gpt-6-luna"))
            var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.")])
            cloud.ask(&c, "Goal: press Save")
            let r = try await cloud.send(&c)
            cloud.answer(&c, [.init(id: r.calls[0].id, text: "Pressed Save")], then: "Now")
            _ = try await cloud.send(&c)
            let said = read(root, "stdin").components(separatedBy: "Give your next reply.")
            #expect(said.count == 3 && !said[0].contains("Pressed Save") && said[1].contains("Goal: press Save") && said[1].contains("Pressed Save"))
            #expect(read(root, "list").components(separatedBy: "--model gpt-6-luna").count == 3)
            let rest = try left(); #expect(rest.isEmpty)
        }
    }

    @Test func aStepThatReachesForAToolIsStopped() async throws {
        try await withFake(reply: "tool") { _ in
            let cloud = Cloud(.init(provider: .codex, model: "default"))
            var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.")])
            cloud.ask(&c, "Goal: press Save")
            let began = Date()
            do { _ = try await cloud.send(&c); Issue.record("it should have been stopped") } catch { #expect(error.localizedDescription == Codex.stoppedForTools.text) }
            #expect(Date().timeIntervalSince(began) < 10, "it didn't wait for the 30 seconds the stand-in would have taken")
            let rest = try left(); #expect(rest.isEmpty)
        }
    }

    /// A Codex whose shell can't be switched off, or that doesn't say what it can do, is never asked anything.
    @Test func aCodexWhoseToolsMayBeOnIsNotUsed() async throws {
        for listed in ["", "browser_use stable true\\n", "shell_tool stable true\\n", "error: unrecognized subcommand"] {
            try await withFake(features: listed) { root in
                let cloud = Cloud(.init(provider: .codex, model: "default"))
                var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.")])
                cloud.ask(&c, "Goal: press Save")
                do { _ = try await cloud.send(&c); Issue.record("it should have been refused: \(listed)") } catch { #expect(error.localizedDescription == Codex.cantSwitchOff.text, "\(error)") }
                do { _ = try await cloud.models(); Issue.record("Check connection too: \(listed)") } catch { #expect(error.localizedDescription == Codex.cantSwitchOff.text, "\(error)") }
                #expect(read(root, "stdin").isEmpty && read(root, "list").isEmpty, "nothing was sent")
                let rest = try left(); #expect(rest.isEmpty)
            }
        }
    }

    @Test func whatWentWrongIsSaidRightly() {
        #expect(Codex.explain("You've hit your usage limit. Log in with another plan or try again at 5 PM.").english.contains("usage limit is reached"))
        #expect(Codex.explain("Your refresh token has already been used. Please sign in again.").english == Codex.signedOut.english)
        #expect(Codex.explain("Your input exceeds the context window of 272000 tokens.").english.hasPrefix("Codex said:"), "too long, not signed out")
    }

    @Test func aLapsedSignInSaysHowToFixIt() async throws {
        try await withFake(reply: "expired") { _ in
            let cloud = Cloud(.init(provider: .codex, model: "default"))
            var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.")])
            cloud.ask(&c, "Goal: press Save")
            do { _ = try await cloud.send(&c); Issue.record("it should have failed") } catch { #expect(error.localizedDescription == Codex.signedOut.text) }
            // Its own record still says signed in, so that is remembered until a request gets through.
            #expect(await Codex.account().standing == .unsure)
        }
        try await withFake { _ in
            _ = try await Codex.check()
            #expect(await Codex.account().standing == .signedIn)
        }
    }

    /// An older Codex that doesn't take the settings LordMouse can do without is run without them, and from then on at once.
    @Test func anOlderCodexIsRunWithoutTheExtraSettings() async throws {
        try await withFake { root in
            let fake = root.appendingPathComponent("codex"), whole = try String(contentsOf: fake, encoding: .utf8)
            try whole.replacingOccurrences(of: "ps -ww", with: "case \"$*\" in *agents.enabled*) echo OLD >> old; echo 'Error loading config.toml: invalid type' >&2; exit 1 ;; esac\nps -ww").write(to: fake, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
            let cloud = Cloud(.init(provider: .codex, model: "default"))
            var c = cloud.conversation(system: "rules", tools: [.init("press", "Press it.")])
            cloud.ask(&c, "Goal: press Save")
            for _ in 0..<2 { #expect(try await Codex.send("default", .low, c).0.calls.first?.name == "press") }
            #expect(read(root, "old") == "OLD\n" && read(root, "list").contains("--disable view_image"))
        }
    }

    @Test func checkConnectionListsTheModelsThePlanOffers() async throws {
        try await withFake { root in
            let models = try await Cloud(.init(provider: .codex, model: "default")).models()
            #expect(models == ["default", "gpt-6-luna"])
            #expect(try await Codex.check("gpt-9") == ["default", "gpt-6-luna", "gpt-9"], "the model in use is tried, and it just answered")
            #expect(read(root, "list").contains("--model gpt-9"))
            #expect(read(root, "stdin").contains("Reply with text OK"))
            let a = await Codex.account()
            #expect(a.signedIn && !a.charged && a.words.english.contains("ChatGPT plan"))
        }
    }
}

/// Against the real Codex on this Mac, signed in to a ChatGPT plan. It sends two tiny requests (no screen, a red square),
/// so it only runs when asked: LORDMOUSE_REAL_CODEX=1 swift test --filter realCodex
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["LORDMOUSE_REAL_CODEX"] != nil)) struct RealCodexTests {
    @Test func realCodexChecksItsConnection() async throws {
        #expect(Codex.program() != nil, "Codex isn't installed")
        let a = await Codex.account()
        #expect(a.signedIn && !a.charged, "\(a.words.english)")
        let models = try await Cloud(.init(provider: .codex, model: "default")).models()
        #expect(models.first == "default" && models.count >= 2, "\(models)")
    }

    @Test func realCodexReadsAPictureAndPicksATool() async throws {
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { r in NSColor.red.setFill(); r.fill(); return true }
        let rep = NSBitmapImageRep(data: red.tiffRepresentation!)!, jpeg = rep.representation(using: .jpeg, properties: [:])!
        let cloud = Cloud(.init(provider: .codex, model: "default", effort: .low))
        var c = cloud.conversation(system: "You help the user. Be brief.", tools: [.init("finish", "Say the task is done.", ["message": ["type": "string"], "success": ["type": "boolean"]], required: ["message", "success"])])
        cloud.ask(&c, "Goal: tell me which colour fills the whole attached picture, then call finish with that one word as the message.", pictures: [jpeg])
        let r = try await cloud.send(&c)
        let call = try #require(r.calls.first { $0.name == "finish" }, "text: \(r.text), calls: \(r.calls.map(\.name))")
        #expect(call.string("message")?.lowercased().contains("red") == true, "\(call.input)")
        #expect(r.tokens.input + r.tokens.cacheRead > 0 && r.tokens.output > 0)
    }
}
