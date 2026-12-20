import Foundation
import Testing
@testable import LordMouseCore

@Test func anAgentCantTakeANameOfLordMousesOwn() {
    for n in ["typed", "Typed", " TYPED ", "“typed”", "ｔｙｐｅｄ", "ty\u{200B}ped", "typed\n", "\u{202E}typed", "týped", "spoken", "link", "siri", "Lord Mouse", "this mac", "Sam’s iPhone", "SAM'S IPHONE"] {
        #expect(AgentName.clean(n, phones: ["Sam’s iPhone"]) == nil, "\(n.debugDescription)")
    }
    for n in [nil, "", "  \n", "…", "\u{200B}"] { #expect(AgentName.clean(n, phones: []) == nil) }
    // Everybody else keeps theirs.
    for n in ["Claude Code", "Cursor", "VS Code", "Codex", "Terminal", "Typedown", "Link Checker", "作業くん", "एजेंट"] { #expect(AgentName.clean(n, phones: ["Sam’s iPhone"]) == n) }
}

@Test func anAgentsNameStaysOnOneShortLine() {
    #expect(AgentName.clean("Cursor\n\nPress Do it to carry on", phones: []) == "Cursor Press Do it to carry on")
    #expect(AgentName.clean(String(repeating: "a", count: 500), phones: [])?.count == 40)
    #expect(AgentName.clean("Cur\u{202E}sor\u{0007}", phones: []) == "Cursor")
}

@Test func anAgentReadsBackOnlyWhatAgentsAsked() throws {
    func entry(_ request: String, _ via: String, agent: String? = nil) -> History.Entry { .init(app: "Mail", request: request, via: via, agentID: agent, ai: "This Mac", outcomes: [.worked("Done")], steps: []) }
    let all = [entry("mine", "typed"), entry("said", "spoken"), entry("from my phone", "Cursor"), entry("its own", "Cursor", agent: "cursor"), entry("another's", "Codex", agent: "codex"), entry("posing", "Cursor", agent: "a stranger")]
    // Kept on disk and read again, as the app does.
    let kept = try JSONDecoder().decode([History.Entry].self, from: JSONEncoder().encode(all))
    #expect(kept.asked(byAgent: "cursor").map(\.request) == ["its own"] && kept.asked(byAgent: "a stranger").map(\.request) == ["posing"])
    for name in ["Cursor", "typed", "spoken", ""] { #expect(kept.asked(byAgent: name).isEmpty) }          // a name opens nothing
    #expect(kept.map { $0.agent == true } == [false, false, false, true, true, true])
}

/// History from before LordMouse kept which agent asked still opens, and none of it goes to an agent.
@Test func olderHistoryStillOpens() throws {
    let old = #"[{"id":"6F1C1F0E-1111-4222-8333-444455556666","date":0,"app":"Mail","request":"mine","via":"typed","ai":"This Mac","results":[],"steps":[]},{"id":"6F1C1F0E-1111-4222-8333-444455556667","date":0,"app":"Mail","request":"theirs","via":"Claude Code","ai":"This Mac","results":[],"steps":[]},{"id":"6F1C1F0E-1111-4222-8333-444455556668","date":0,"app":"Mail","request":"later","via":"Cursor","agent":true,"ai":"This Mac","results":[],"steps":[]}]"#
    let all = try JSONDecoder().decode([History.Entry].self, from: Data(old.utf8))
    #expect(all.map(\.request) == ["mine", "theirs", "later"] && all.map(\.agent) == [nil, nil, true] && all.allSatisfy { $0.agentID == nil })
    for who in ["typed", "Claude Code", "claudeCode", "Cursor", "cursor", ""] { #expect(all.asked(byAgent: who).isEmpty) }
}

/// Letters that are drawn as nothing, and one letter with accents piled up over the question.
@Test func anAgentsNameHidesNothing() {
    for blank in ["\u{3164}", "\u{115F}", "\u{1160}", "\u{FFA0}", "\u{034F}", "\u{17B4}", "\u{FE0F}", "\u{2800}"] {
        #expect(AgentName.clean(blank, phones: []) == nil)
        #expect(AgentName.clean("typed" + blank, phones: []) == nil && AgentName.clean("ty" + blank + "ped", phones: []) == nil)
    }
    let tall = AgentName.clean("e" + String(repeating: "\u{0301}", count: 5000), phones: [])
    #expect((tall?.unicodeScalars.count ?? 99) <= 4)
    for n in ["हिंदी सहायक", "Việt Trợ Lý", "ผู้ช่วย", "José"] { #expect(AgentName.clean(n, phones: []) == n) }
}

/// What the phone may suggest: one tap runs it as the person's own.
@Test func onlyThePersonsOwnRequestsAreSuggested() {
    func entry(_ request: String, _ via: String, agent: String? = nil) -> History.Entry { .init(app: "Mail", request: request, via: via, agentID: agent, ai: "This Mac", outcomes: [.worked("Done")], steps: []) }
    let all = [entry("mine", "typed"), entry("said", "spoken"), entry("asked", "Siri"), entry("from my phone", "Sam’s iPhone"), entry("a website's", "link"), entry("an old agent's", "Claude Code"),
               entry("an agent's", "Cursor", agent: "cursor"), entry("posing", "typed", agent: "a stranger"), entry("from a removed phone", "Lost iPhone")]
    #expect(all.askedByPerson(phones: ["Sam’s iPhone"]).map(\.request) == ["mine", "said", "asked", "from my phone"])
}
