import Foundation
import Testing
@testable import LordMouseCore

private func q(_ action: String.LocalizationValue, _ app: String = "Mail", detail: String? = nil, risky: Bool = true) -> Engine.Question { .init(action: action, app: app, frame: .zero, detail: detail, risky: risky) }

@Test func aLongQuestionCannotBeApprovedUnseen() {
    let send = "Type in Message and press Enter"
    #expect(q("\(send)").shownWholeOnPhone && q("\(send)", detail: String(repeating: "x", count: 4000)).shownWholeOnPhone)
    #expect(!q("\(send)", detail: String(repeating: "x", count: 4001)).shownWholeOnPhone)
    #expect(!q("\(String(repeating: "x", count: 1500))").shownWholeOnPhone, "with the app's name it is too long")
    // One letter with thousands of accents on it is no short text.
    #expect(!q("\(send)", detail: "a" + String(repeating: "\u{301}", count: 5000)).shownWholeOnPhone)
    let long = q("\(send)", detail: String(repeating: "日", count: 9000)).forPhone(id: 7)["detail"] as? String
    #expect(long?.count == 4000 && long?.hasSuffix("日…") == true)
    #expect(PhoneTalk.cut("abc", 3) == "abc" && PhoneTalk.cut("abcd", 3) == "ab…")
}

@Test func aPhoneIsToldWhoseTaskAsksAndWhatIsHardToUndo() {
    #expect(q("Press Send").forPhone(id: 7)["text"] as? String == "This may be hard to undo. Press Send in Mail")
    #expect(q("Open Safari", "Finder", risky: false).forPhone(id: 7)["text"] as? String == "Open Safari in Finder")
    let agents = q("Press Send").forPhone(id: 7, agent: "Claude Code", request: String(repeating: "x", count: 400))["text"] as? String
    #expect(agents == "Claude Code asked: \(String(repeating: "x", count: 299))…. This may be hard to undo. Press Send in Mail")
    // The iPhone app reads the number as a number, and gives it back.
    #expect(q("Press Send").forPhone(id: 7)["id"] as? Int == 7 && q("Press Send").forPhone(id: 7)["detail"] == nil)
}

@Test func whoMayUseLordMouseIsAnsweredOnTheMac() {
    let phone = Engine.Question.phone(name: "Sam’s iPhone", check: "0427")
    for own in [phone, .connect(.init(id: "x", name: "Claude Code", known: false)), .connect(.init(id: "claudeCode", name: "Claude Code", known: true)), .link("open Notes"), .link(workflow: "Morning")] { #expect(own.hereOnly, "\(own.action)") }
    for others in [q("Press Send"), q("Let Mail use LordMouse until it disconnects"), q("Remember “x”", "LordMouse")] { #expect(!others.hereOnly && !others.needsButton, "\(others.action)") }
    #expect(phone.needsButton && phone.action == "Let “Sam’s iPhone” control this Mac" && phone.detail == "0427")
    #expect(phone.note?.hasPrefix("Only say yes if your phone shows this number.") == true)
}

@Test func aYesFromBeforeARestartIsForNoQuestion() {
    let was = PhoneTalk.firstQuestion(Date(timeIntervalSince1970: 1_800_000_000)), then = PhoneTalk.firstQuestion(Date(timeIntervalSince1970: 1_800_000_010))
    #expect(then - was == 10_000 && Double(then) < pow(2, 53), "a phone page's numbers go that far")
}

@Test func aPhonesRequestIsOneLine() {
    #expect(PhoneTalk.oneLine("type hi\r\n\u{2028}now\n") == "type hi   now")
    #expect(PhoneTalk.oneLine("メモを開いて 👩‍👩‍👧") == "メモを開いて 👩‍👩‍👧")
}

@Test func aPhoneIsOfferedOnlyWhatThePersonAsked() {
    func e(_ via: String, _ request: String, agent: String? = nil, secret: Bool = false) -> History.Entry {
        let e = History.Entry(app: "Notes", request: request, via: via, agentID: agent, ai: "This Mac", outcomes: [.worked("Done")], steps: [])
        return secret ? e.without(.secret) : e
    }
    let past = [e("Some agent", "read my mail", agent: "x"), e("link", "open Notes"), e("iPhone", "play some jazz"), e("typed", "undo"), e("spoken", "Undo"),
                e("typed", String(repeating: "long ", count: 30)), e("typed", "one\ntwo"), e("typed", "x", secret: true), e("workflow", " morning ")]
    #expect(PhoneTalk.chips(flows: ["Morning"], past: past, phones: ["iPhone"]) == ["Morning", "play some jazz", "undo"])
    #expect(PhoneTalk.chips(flows: (0..<9).map { "flow \($0)" }, past: [], phones: []).count == 6)
}

@Test func aPhoneWaitsTenMinutesAtMost() {
    var line = PhoneLine(); let now = Date()
    func p(_ id: String) -> Relay.Phone { .init(id: id, name: id, pub: Data()) }
    line.add(p("a"), now: now); line.add(p("b"), now: now.addingTimeInterval(300)); line.add(p("b"), now: now.addingTimeInterval(400))
    #expect(line.tired(now: now.addingTimeInterval(599)).isEmpty && line.first?.id == "a")
    #expect(line.tired(now: now.addingTimeInterval(601)).map(\.id) == ["a"] && line.next()?.id == "b" && line.next() == nil)
    line.add(p("c")); line.clear(); #expect(line.first == nil)
}

@Test func anAppsNameKeepsItsPlusSigns() throws {
    #expect(AppName.same("Notepad", "notepad") && AppName.same("Microsoft Edge", "microsoft-edge") && AppName.same("Notes", "Notes.app") && AppName.same("Café", "cafe"))
    #expect(!AppName.same("Notepad++", "Notepad") && !AppName.same("C#", "C") && !AppName.same("C++ Tool", "C Tool") && !AppName.same("Notepad", "") && !AppName.same("++", "."))
    // Both are there, but the list of apps has one place for the two.
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    for n in ["C Tool.app", "C++ Tool.app"] { try FileManager.default.createDirectory(at: dir.appendingPathComponent(n), withIntermediateDirectories: true) }
    defer { try? FileManager.default.removeItem(at: dir) }
    let list = ["c tool": dir.appendingPathComponent("C Tool.app")]
    #expect(AppName.installed("C Tool", apps: list)?.name == "C Tool" && AppName.installed("c++ tool", apps: list)?.name == "C++ Tool")
    #expect(AppName.installed("C# Tool", apps: list) == nil)
    #expect(AppName.ends("Report - Word", with: "word") && AppName.ends("Report — Word", with: "Word") && !AppName.ends("Report - Notepad++", with: "Notepad") && !AppName.ends("Word", with: "Word") && !AppName.ends("My sword", with: "word"))
}

@Test func aNoToAnAgentLastsForTwoMinutes() {
    var v = Visitors(); let now = Date()
    #expect(!v.rests())
    v.refused(now: now)
    #expect(v.rests(now: now) && v.rests(now: now.addingTimeInterval(119)) && !v.rests(now: now.addingTimeInterval(120)))
    #expect(!Visitors().rests(), "turned off and on again")
}

@Test func theDailyCheckTriesOnceAnHour() {
    let now = Date(), never = Date.distantPast
    func due(_ last: Date?, _ tried: Date, on: Bool? = true) -> Bool { Update.isDue(on, last: last, tried: tried, now: now) }
    #expect(due(nil, never) && due(now.addingTimeInterval(-21 * 3600), never) && !due(now.addingTimeInterval(-19 * 3600), never))
    #expect(!due(nil, now.addingTimeInterval(-20)) && due(nil, now.addingTimeInterval(-3601)))
    #expect(!due(nil, never, on: false) && !due(nil, never, on: nil))
    #expect(due(now.addingTimeInterval(400 * 86400), never), "written while the clock was wrong")
}

@Test func theDoctorAsksThePlanThreeTimesAtMost() async {
    let lately = ClaudeCode.Lately(), now = Date()
    actor Count { var n = 0; func up() { n += 1 } }
    let c = Count()
    for _ in 0..<5 { #expect(await lately.ask(now: now) { await c.up() } == nil) }
    #expect(await c.n == 3)
    _ = await lately.ask(now: now.addingTimeInterval(301)) { await c.up() }
    #expect(await c.n == 4)
    // A refusal is no answer to go by.
    let no = ClaudeCode.Lately()
    for _ in 0..<5 { #expect(await no.ask(now: now) { await c.up(); throw Cloud.Problem.http(ClaudeCode.signedOut) } == ClaudeCode.signedOut.english) }
    #expect(await c.n == 9)
    // Many at once share one answer.
    let many = ClaudeCode.Lately()
    await withTaskGroup(of: Void.self) { g in for _ in 0..<20 { g.addTask { _ = await many.ask(now: now) { await c.up(); try await Task.sleep(for: .milliseconds(200)) } } } }
    #expect(await c.n <= 12)
}

/// Here because the other tests in PolicyTests change when LordMouse asks.
extension PolicyTests {
    @Test func aTaskFromAfarAlwaysAsksBeforeWhatIsRisky() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        for (chosen, used) in [(Policy.Ask.never, Policy.Ask.risky), (.sending, .risky), (.risky, .risky), (.everything, .everything)] {
            Preferences.ask = chosen
            #expect(Policy.level == chosen)
            await Run.$current.withValue(Run(phone: "p1")) {
                #expect(Policy.level == used && Policy.mustAsk("send") && Policy.mustAsk(keys: "cmd+return"))
                #expect(await Task { Policy.level }.value == used, "also in what it starts")
            }
        }
    }
}
