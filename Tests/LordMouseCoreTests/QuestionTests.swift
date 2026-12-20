import Foundation
import Testing
@testable import LordMouseCore

private let rememberLine = "LordMouse will follow this from now on. You can remove it in Settings > Memory."
private let agentLine = "It can then see and use the apps you allowed. “Ask me first” in Settings > Control applies to what it asks for."

@Test func onlyAnAgentsQuestionSaysItCanUseYourApps() {
    let known = Engine.Question.connect(.init(id: "claudeCode", name: "Claude Code", known: true))
    #expect(known.note == agentLine && known.action == "Let Claude Code use LordMouse until it disconnects")
    // Without a key, the person reads that the name is only what it says.
    let stranger = Engine.Question.connect(.init(id: "x", name: "Claude Code", known: false))
    #expect(stranger.note == agentLine + "\nIt calls itself Claude Code. LordMouse can’t check that." && stranger.action == known.action)
    let nameless = Engine.Question.connect(.init(id: "x", name: nil, known: false))
    #expect(nameless.note == agentLine + "\nLordMouse can’t tell which app this is." && nameless.action == "Let an AI agent use LordMouse until it disconnects")
    let link = Engine.Question.link("open Notes"), flow = Engine.Question.link(workflow: "Morning")
    for q in [link, flow] { #expect(q.note == "A website or another app can open a link like this. Only go on if you expected it.") }
    #expect(link.detail == "open Notes" && flow.action == "A link asks LordMouse to run “Morning”")
    // A link can't borrow another question's line with the words in it.
    #expect(Engine.Question.link(workflow: "Let it use LordMouse until it disconnects").note == flow.note)
}

@Test func aQuestionInAnAppStillSaysWhere() {
    #expect(Engine.Question(action: "Press Send", app: "Mail", frame: .zero).note == "In Mail. This may be hard to undo.")
    #expect(Engine.Question(action: "Open Safari", app: "Finder", frame: .zero, risky: false).note == "In Finder.")
    // One of LordMouse's own that has no line yet says nothing, not something wrong.
    #expect(Engine.Question(action: "Something new", app: "LordMouse", frame: .zero).note == nil)
}

@Test func thePhoneIsNotToldInLordMouse() {
    #expect(Engine.Question(action: "Press Send", app: "Mail", frame: .zero).onPhone == "Press Send in Mail")
    #expect(Engine.Question.link("open Notes").onPhone == "A link asks LordMouse to do this")
    #expect(Engine.Question(action: "Press Send", app: "", frame: .zero).onPhone == "Press Send")
}

@Test func theWaitOnScreenIsTheRealOne() {
    #expect(Run().minutesToAnswer == 1 && Run(agent: 1).minutesToAnswer == 1 && Run(phone: "p1").minutesToAnswer == 2)
    #expect(Engine.Question.noAnswer(minutes: 1) == "No answer in a minute means no.")
    #expect(Engine.Question.noAnswer(minutes: 2) == "No answer in two minutes means no.")
}

/// Every question of LordMouse's own, as it stands in the code, has a line that belongs to it.
@Test func noQuestionOfItsOwnGoesWithoutALine() throws {
    let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Sources").standardizedFileURL
    let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)).compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
    let found = try files.flatMap { try String(contentsOf: $0, encoding: .utf8).matches(of: #/action: "([^"]+)", app: "LordMouse"/#).map { String($0.1) } }
    #expect(found.count >= 6, "\(found)")
    for words in found {
        let note = Engine.Question(action: "\(words)", app: "LordMouse", frame: .zero).note
        #expect(note != nil && (note == agentLine) == words.hasPrefix("Let ") && (note == rememberLine) == words.hasPrefix("Remember"), "\(words)")
    }
}

/// Here because it really asks, and the other tests in PolicyTests change when that happens. Every answer is no, so nothing is saved or forgotten.
extension PolicyTests {
    @Test func rememberAndForgetSayWhatAYesDoes() async {
        let e = Engine()
        nonisolated(unsafe) var notes: [String] = []
        e.confirm = { q in notes.append(q.note ?? "none"); return false }
        _ = await e.run("forget everything you remember", pid: -1)
        #expect(notes == ["This clears what you asked LordMouse to remember and your instructions. It can’t be undone."])
        notes = []; e.fromPerson = false
        _ = await e.run("remember that my team is called Design", pid: -1)
        #expect(notes == [rememberLine])
    }
}
