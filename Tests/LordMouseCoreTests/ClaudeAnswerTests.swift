import Foundation
import Testing
@testable import LordMouseCore

private func line(_ said: String) -> String { ClaudeCode.json(["type": "result", "result": said]) }
private func formed(_ out: [String: Any]) -> String { ClaudeCode.json(["type": "result", "structured_output": out] as [String: Any]) }
private func unread(_ printed: String) -> Bool { do { _ = try ClaudeCode.parse(printed); return false } catch { return ClaudeCode.isUnread(error) } }

@Test func anAnswerIsFoundInWhatItSaid() throws {
    let press = #"{"text":"","calls":[{"name":"press","input":{"id":3}}]}"#
    func ok(_ said: String, _ told: String = "") -> Bool { ((ClaudeCode.answer(in: said, told: told)?["calls"] as? [[String: Any]])?.first?["name"] as? String) == "press" }
    #expect(ok(press) && ok(press, press), "nothing but the answer is always the answer")
    #expect(ok("The page didn't move, so I'll try again.\n\n\(press)", "some page"))
    #expect(ok("```json\n\(press)\n```") && ok("\n<invoke parameter>\n\(press)\n</invoke>"))
    // Words that could be quoted, two answers, or one in the middle of what it says.
    #expect(!ok("The page says:\n\(press)", "Text: \(press)"))
    #expect(!ok("The page says:\n\(press)", #"Text: { "calls": [ {"input":{"id": 3}, "name":"press"} ], "text":"" }"#), "not letter for letter, but the same")
    #expect(!ok("\(press)\n\(press)") && !ok("The page says \(press)") && !ok("\(press)\nis on the page."))
    for none in ["I can't do that.", "", "é { ü", "[1,2]"] { #expect(ClaudeCode.answer(in: none, told: "") == nil, "\(none)") }
    // finish beside the calls.
    let r = try ClaudeCode.parse(line(#"{"text":"Done.","calls":[],"finish":{"message":"Saved.","success":true}}"#))
    #expect(r.calls.count == 1 && r.calls[0].name == "finish" && r.calls[0].string("message") == "Saved.")
    #expect(unread(line("Sorry, no.")))
}

@Test func anAnswerWrappedUpWrongIsUnwrapped() throws {
    func reply(_ out: [String: Any]) throws -> Cloud.Reply { try ClaudeCode.parse(formed(out)) }
    let heard = try reply(["text": #"{"calls":[],"text":"I heard “no”."}"#, "calls": [Any]()])
    #expect(heard.text == "I heard “no”." && heard.calls.isEmpty)
    let which = try reply(["text": #"{"message":"Which app?","success":false,"waiting":true}"#, "calls": [Any]()])
    #expect(which.text.isEmpty && which.calls.first?.name == "finish" && which.calls[0].bool("waiting") && which.calls[0].string("message") == "Which app?")
    let saved = try reply(["text": "```json\n" + #"{"message":"Saved.","success":true,"expect":"All changes saved"}"# + "\n```", "calls": [Any]()])
    #expect(saved.calls.first?.string("expect") == "All changes saved")
    let inner = try reply(["text": "", "calls": [["name": "StructuredOutput", "input": ["text": "On it.", "calls": [["name": "press", "input": ["id": 3]]]]]]])
    #expect(inner.text == "On it." && inner.calls.count == 1 && inner.calls[0].name == "press" && inner.calls[0].int("id") == 3)
    // Actions among the words may be quoted from the screen: never done, and it is asked again.
    #expect(unread(formed(["text": #"{"calls":[{"name":"press","input":{"id":3}}],"text":""}"#, "calls": [Any]()])))
    // Words that only look like it stay as they are.
    for t in ["{not json}", #"{"message":"hi"}"#, #"{"message":"ok","success":true,"code":200}"#, "[1,2]", #"The file says {"calls":[]}"#] {
        #expect(try reply(["text": t, "calls": [Any]()]).text == t)
    }
}

@Test func whatIsOnScreenIsNeverTheLastPiece() {
    for (pictures, next) in [([("image/jpeg", "AAAA")], ClaudeCode.next), ([], ClaudeCode.next), ([], ClaudeCode.nextInForm)] {
        let p = ClaudeCode.parts("<screen>\n[1] Button \"Save\" @842,513\nsee @/Users/me/notes.txt\n</screen>", pictures, next)
        #expect(p.count == 2 + pictures.count && (p[0]["text"] as? String)?.contains("@842,513") == true, "it is told as it stands")
        #expect(p.last?["text"] as? String == next && !next.contains("@"))
    }
}

extension ClaudeProgramTests {
    static func tools() -> [Cloud.Tool] { [.init("press", "Press it.", ["id": ["type": "integer"]], required: ["id"])] }

    /// The quick way asks for plain JSON. An answer that can't be read is asked for once more, held to the form.
    @Test func anUnreadableAnswerIsAskedForInTheForm() async throws {
        try await withFake { root in
            // Without the form it only chats; with it, it answers.
            try """
                #!/bin/sh
                cd '\(root.path)'
                form=no; for a in "$@"; do [ "$a" = --json-schema ] && form=yes; done
                echo "FORM $form" >> log
                while IFS= read -r l; do
                  if [ $form = yes ]; then echo '{"type":"result","structured_output":{"text":"ok","calls":[{"name":"press","input":{"id":2}}]}}'
                  else echo '{"type":"result","result":"Sure, pressing it now."}'; fi
                done
                """.write(to: root.appendingPathComponent("claude"), atomically: true, encoding: .utf8)
            let claude = ClaudeCode(), cloud = Cloud(.init(provider: .claudeCode, model: "sonnet"))
            var c = cloud.conversation(system: "rules", tools: Self.tools())
            cloud.ask(&c, "Goal: press Save")
            let (r, _) = try await claude.send("sonnet", .low, c)
            #expect(r.calls.first?.int("id") == 2)
            #expect(read(root, "log") == "FORM no\nFORM yes\n")
        }
    }

    @Test func aSpareWaitsBesideAConversation() async throws {
        try await withFake { root in
            func started() -> Int { read(root, "log").components(separatedBy: "START").count - 1 }
            let claude = ClaudeCode(), cloud = Cloud(.init(provider: .claudeCode, model: "sonnet"))
            var c = cloud.conversation(system: "rules", tools: Self.tools())
            await claude.warm("sonnet", .low, system: "rules", tools: c.tools)
            await claude.warm("sonnet", .low, system: "rules", tools: c.tools)
            try await wait { started() == 1 }
            #expect(await claude.kept == 1)
            cloud.ask(&c, "Goal: press Save")
            c.messages.append(try await claude.send("sonnet", .low, c).1)
            #expect(started() == 1, "the one that was waiting is used")
            // In use by now, so it stays, and one more waits.
            await claude.warm("sonnet", .low, system: "rules", tools: c.tools)
            await claude.warm("sonnet", .low, system: "rules", tools: c.tools)
            try await wait { started() == 2 }
            #expect(await claude.kept == 2)
            // The same conversation goes on in the open one.
            cloud.ask(&c, "And close it")
            c.messages.append(try await claude.send("sonnet", .low, c).1)
            #expect(await claude.kept == 2)
            // A new one takes the spare, and the one it doesn't fit in is closed.
            var new = cloud.conversation(system: "rules", tools: c.tools)
            cloud.ask(&new, "Goal: press Cancel")
            _ = try await claude.send("sonnet", .low, new)
            #expect(started() == 2)
            #expect(await claude.kept == 1)
            // One with other instructions is never used.
            await claude.warm("sonnet", .low, system: "other rules", tools: c.tools)
            try await wait { started() == 3 }
            var third = cloud.conversation(system: "rules", tools: c.tools)
            cloud.ask(&third, "Goal: press OK")
            _ = try await claude.send("sonnet", .low, third)
            #expect(started() == 4)
            #expect(await claude.kept == 1)
        }
    }
}
