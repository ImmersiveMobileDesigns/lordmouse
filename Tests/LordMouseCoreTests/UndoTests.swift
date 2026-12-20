import AppKit
import Testing
@testable import LordMouseCore

private let here = getpid()
private func own(_ before: Journal.Item?, _ after: Journal.Item?, risky: Bool = false) -> Journal.Own { .init(before: before, after: after, risky: risky) }
private func change(_ what: String, _ way: Journal.Way = .never(), minor: Bool = false) -> Journal.Change { .init(what: Said(verbatim: what), place: .init(here), way: way, minor: minor) }
private final class Log: @unchecked Sendable { var all: [String] = [], asked: [String] = [] }

/// One request of its own, in a journal of its own.
private func request(agent: String? = nil, unchecked: Bool = false, guide: Bool = false, _ body: () async -> Void) async {
    var r = Run(agent: agent == nil ? nil : 1, agentID: agent, unchecked: unchecked); r.guide = guide
    await Run.$current.withValue(r) { await body() }
}
private func undo(_ words: String = "undo that", _ log: Log = Log(), yes: Bool = true) async -> Outcome {
    let e = Engine(); e.confirm = { q in log.asked.append(q.said.english); return yes }
    return await e.perform(words, pid: here, controls: []).0
}
private func note(_ what: String, _ log: Log, works: Bool = true) { Journal.note(Said(verbatim: what)) { log.all.append(what); return works } }

@Test func undoInEveryLanguage() throws {
    let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../Resources/Localizable.xcstrings")
    let texts = try #require((try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])?["strings"] as? [String: Any])
    let ours = try #require((texts["Undo that"] as? [String: Any])?["localizations"] as? [String: [String: [String: String]]])
    #expect(ours.count >= 10)
    // The buttons ask in these words, so they have to be understood, and mean what LordMouse did.
    for (code, t) in ours where code != "en" {
        let s = try #require(t["stringUnit"]?["value"])
        Words.$ownCodes.withValue([String(code.prefix(2))]) { #expect(Language.instant(s) == .undo(that: true), "\(code): \(s)") }
    }
    for s in ["undo that", "Undo it.", "take that back", "please undo what you did", "put it back"] { #expect(Language.instant(s) == .undo(that: true), "\(s)") }
    #expect(Language.instant("undo") == .undo(that: false))
    // The person's own doing is for the app's own Undo.
    #expect(Language.instant("undo what I just did") == .key("cmd+z"))
    let plain = ["de": "rückgängig machen", "es": "deshacer", "fr": "annule ce que je viens de faire", "it": "disfa", "nl": "herstel", "pt": "desfazer", "hi": "पूर्ववत करो", "ja": "取り消して", "ko": "실행 취소", "zh": "撤销"]
    for (code, s) in plain { Words.$ownCodes.withValue([code]) { #expect(Language.instant(s) == .undo(that: false), "\(code): \(s)") } }
}

@Test func whatTheAppsUndoWouldTakeBack() {
    let none = Journal.Item(title: "Undo", on: false), typing = Journal.Item(title: "Undo Typing", on: true), move = Journal.Item(title: "Undo Move of “a.txt”", on: true)
    #expect(own(none, move).verdict(now: move) == .sure)
    #expect(own(typing, move).verdict(now: move) == .sure)
    // The person typed on: it would take that back instead.
    #expect(own(none, move).verdict(now: typing) == .changed)
    // It says the same as before, so nothing shows that this step is in it.
    #expect(own(typing, typing).verdict(now: typing) == .unsure)
    #expect(own(nil, move).verdict(now: move) == .unsure)
    #expect(own(none, none).verdict(now: none) == .no)
    #expect(own(none, move).verdict(now: nil) == .no)
    // A deletion the command says nothing about can't be undone. One it names can.
    #expect(own(typing, typing, risky: true).verdict(now: typing) == .no)
    #expect(own(typing, move, risky: true).verdict(now: move) == .sure)
    // The step closed a window, so this Undo may be an older one of the person's, from the window behind it.
    let a = AXUIElementCreateApplication(1), b = AXUIElementCreateApplication(2)
    var o = own(typing, move); o.from.window = a; o.to = o.from
    #expect(o.verdict(now: move, in: a) == .sure)
    #expect(o.verdict(now: move, in: b) == .changed)
    o.to?.window = b
    #expect(o.verdict(now: move, in: b) == .unsure)
    o.to = o.from; o.to?.box = b
    #expect(o.verdict(now: move, in: a) == .unsure)
}

@Test func undoButtonsOnScreen() {
    for s in ["Undo", "UNDO", "Undo send", "Rückgängig", "Annuler", "取り消す", "실행 취소", "撤销"] { #expect(Engine.saysUndo(s), "\(s)") }
    for s in ["Undo is not possible for this message", "Undone", "Send", "Redo", ""] { #expect(!Engine.saysUndo(s), "\(s)") }
}

@Suite(.asksAsUsual) struct Undoing {
    @Test func takesBackTheLastRequestOnlyLastStepFirst() async {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            await request { note("one", log); note("two", log) }
            await request { note("three", log); note("four", log); Journal.shared.add(change("Scrolled down", minor: true)) }
            await request { #expect(await undo() == .worked("Took back: four; three")) }
            #expect(log.all == ["four", "three"])
            await request { #expect(await undo() == .worked("Took back: two; one")) }
            #expect(log.all == ["four", "three", "two", "one"] && Journal.shared.recent().isEmpty)
        }
    }

    @Test func saysWhatItCannotTakeBack() async { await Policy.$me.withValue(0) {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            await request { note("note", log) }
            await request { note("a", log); Journal.shared.add(change("Typed “hi” in Message", .never("It has been sent.".said))) }
            await request { #expect(await undo() == .nothingChanged("Took back: a. Not taken back: Typed “hi” in Message. It has been sent.")) }
            await request { Journal.shared.add(change("Typed “hi” in Message", .never("It has been sent.".said))) }
            await request {
                let o = await undo()
                #expect(o.english == "I can’t take this back: Typed “hi” in Message. It has been sent. Before that: note. Say “undo that” again to take that back." && !o.ok)
            }
            // Said again, it is the one before.
            await request { #expect(await undo() == .worked("Took back: note")) }
            await request { note("gone", log, works: false) }
            await request { #expect(await undo().english == "I can’t take this back: gone. It’s gone already.") }
        }
    } }

    @Test func anAgentTakesBackOnlyItsOwn() async {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            await request { note("mine", log) }
            await request(agent: "a") { note("a's", log) }
            await request(agent: "b") { #expect(await undo() == .failed("There’s nothing of yours to take back.")) }
            // A link nobody saw takes back nothing at all.
            await request(unchecked: true) { #expect(await undo() == .failed("There’s nothing of yours to take back.")) }
            await request(agent: "a") { #expect(await undo() == .worked("Took back: a's")) }
            await request(agent: "a") { #expect(await undo() == .failed("There’s nothing of yours to take back.")) }
            #expect(log.all == ["a's"])
            // The person can take back what an agent did.
            await request(agent: "b") { note("b's", log) }
            await request { #expect(await undo() == .worked("Took back: b's")) }
        }
    }

    @Test func notesOnlyWhatReallyHappened() async {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            await request(guide: true) { note("shown", log) }
            await request { await Journal.$off.withValue(true) { note("inside", log) } }
            await request { _ = await Journal.own("Pressed X".said, pid: here) { .failed("no") } }
            #expect(Journal.shared.recent().isEmpty)
            // A press inside a click by position is one step, not two.
            await request { _ = await Journal.own("Clicked A".said, pid: here) { note("inside", log); return .worked("x") } }
            #expect(Journal.shared.recent().first?.changes.map(\.what.english) == ["Clicked A"])
        }
        for k in ["cmd+c", "tab", "down", "cmd+z", "cmd+shift+z", "cmd+a", "pagedown"] { #expect(Journal.quiet.contains(KeyCombo.canonical(k)!), "\(k)") }
        for k in ["cmd+v", "cmd+b", "return", "delete", "cmd+delete", "cmd+x"] { #expect(!Journal.quiet.contains(KeyCombo.canonical(k)!), "\(k)") }
    }

    @Test func stepsTooFastToTellApartAreOne() async {
        await Journal.$shared.withValue(Journal()) {
            await request {
                for w in ["Pressed Bold", "Pressed Bold", "Pressed Italic"] { Journal.shared.add(change(w, .own(own(.init(title: "Undo", on: false), nil)))) }
                var late = change("Pressed Center", .own(own(nil, nil))); late.at = Date().addingTimeInterval(5); Journal.shared.add(late)
            }
            let all = Journal.shared.recent()[0].changes
            #expect(all.map(\.what.english) == ["Pressed Bold; Pressed Italic", "Pressed Center"])
            if case .own(let o) = all[0].way { #expect(o.count == 3 && o.before?.title == "Undo") } else { Issue.record("not one") }
        }
    }

    @Test func forgets() async {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            for i in 0..<25 { await request { note("\(i)", log) } }
            #expect(Journal.shared.recent().count == 20 && Journal.shared.recent().first?.changes[0].what.english == "24")
            Journal.shared.clear(); #expect(Journal.shared.recent().isEmpty)
            await request { var old = change("old"); old.at = Date().addingTimeInterval(-3700); Journal.shared.add(old) }
            #expect(Journal.shared.recent().isEmpty)
        }
    }

    @Test func theButton() async {
        let log = Log()
        await Journal.$shared.withValue(Journal()) {
            #expect(await Journal.shared.offers() == nil)
            await request { note("Remembered: tea", log) }
            #expect(await Journal.shared.offers()?.what == "Remembered: tea")
            // Only for the newest request: the button never means an older one.
            await request { Journal.shared.add(change("Pressed Send", .never())) }
            #expect(await Journal.shared.offers() == nil)
        }
    }

    @Test func manyAreShortened() {
        let all = (1...6).map { Said(verbatim: "\($0)") }
        #expect(Engine.list(Array(all.prefix(4))).english == "1; 2; 3; 4")
        #expect(Engine.list(all).english == "1; 2; 3; and 3 more")
    }
}

private extension String { var said: Said { Said(verbatim: self) } }
