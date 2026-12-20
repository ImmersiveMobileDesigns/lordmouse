import Testing
@testable import LordMouseCore

/// Return in Terminal asks first. A new line typed as part of the text used to press it without asking.
@Test func newLinesAtTheEndAreTakenOff() {
    for t in ["git push\n", "git push\r\n", "git push\r", "git push\n\n\n", "git push\n  \n\t", "git push\u{2028}", "git push\u{85}"] { #expect(Typing.clean(t) == "git push", "\(t.debugDescription)") }
    #expect(Typing.clean("Dear Sam,\n\nThanks!\n") == "Dear Sam,\n\nThanks!" && Typing.clean("Sam ") == "Sam " && Typing.clean("\n  indented") == "\n  indented" && Typing.clean("a\tb") == "a\tb")
    #expect(Typing.clean("\n") == "" && Typing.clean("\r\n \n") == "" && Typing.clean("こんにちは\n") == "こんにちは" && Typing.clean("👩‍👩‍👧\n") == "👩‍👩‍👧")
    // Control keys hidden in the text: ⌃O and ⌃M run a command in a shell, Esc starts others.
    #expect(Typing.clean("rm -rf x\u{0F}") == "rm -rf x" && Typing.clean("a\u{1B}b\u{03}") == "ab")
}
@Test func knowsATerminal() {
    for id in ["com.apple.Terminal", "com.googlecode.iterm2", "dev.warp.Warp-Stable", "com.mitchellh.ghostty", "net.kovidgoyal.kitty"] { #expect(Typing.isTerminal(id, name: "", box: ""), "\(id)") }
    for box in ["Terminal 1, zsh", "Terminal input", "ターミナル 1", "터미널 1", "终端 1、zsh", "टर्मिनल 1"] { #expect(Typing.isTerminal("com.microsoft.VSCode", name: "Code", box: box), "\(box)") }
    for (name, box) in [("Notes", "Note body"), ("Mail", "Message body"), ("Code", "Editor content"), ("Slack", "Message Sam")] { #expect(!Typing.isTerminal("com.example.app", name: name, box: box), "\(name)") }
}

/// Here because they depend on when LordMouse asks, which the other tests in PolicyTests change for a moment.
extension PolicyTests {
    @Test func aNewLineInsideTextIsReturnInATerminal() async {
        let e = Engine(), a = Agent(Cloud(.init(provider: .claude, model: "claude-opus-5-6", key: "k")))
        nonisolated(unsafe) var asked: [String] = []
        e.confirm = { q in asked.append(q.said.english); return false }
        a.confirm = { q in asked.append(q.said.english); return false }
        let shell = Control(role: "TextArea", label: "Terminal 1, zsh"), note = Control(role: "TextArea", label: "Note body")
        _ = await e.fill(shell, "cd site\ngit push\n", pid: -1, how: "")
        #expect(asked == ["Type in Terminal 1, zsh and press Return"])
        // Nothing presses Return here, so there is nothing to ask: one line, or a box that isn't a terminal.
        asked = []
        _ = await e.fill(shell, "git push\n", pid: -1, how: "")
        _ = await e.fill(note, "one\ntwo\n", pid: -1, how: "")
        #expect(asked.isEmpty)

        a.controls = [1: shell, 2: note]
        for tool in ["type", "paste"] {
            asked = []
            _ = await a.perform(.init(id: "1", name: tool, input: ["id": 1, "text": "cd site\ngit push\n"]), pid: -1)
            _ = await a.perform(.init(id: "2", name: tool, input: ["id": 1, "text": "git push\n"]), pid: -1)
            _ = await a.perform(.init(id: "3", name: tool, input: ["id": 2, "text": "one\ntwo"]), pid: -1)
            #expect(asked.count == 3 && asked[0] == "Type this in Terminal 1, zsh and press Return" && !asked[1].contains("Return") && !asked[2].contains("Return"), "\(asked)")
            let d = await a.perform(.init(id: "4", name: tool, input: ["id": 1, "text": "\n"]), pid: -1)
            #expect(d.error && asked.count == 3)
        }
    }
}
