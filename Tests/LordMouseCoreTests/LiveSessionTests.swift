import Foundation
import Testing
@testable import LordMouseCore

/// A live conversation with its clock in the test's hand.
private struct Talking {
    typealias Do = Live.Do
    var s: Live.Session, now = 100.0, n = 0
    static func limits(steps: Int = 3) -> Live.Limits { var l = Live.Limits(); l.steps = steps; l.minute = (0.01, 0.024); l.answer = 0.002; return l }
    init(_ l: Live.Limits = limits()) { s = Live.Session(l, now: 100); _ = e(.ready) }

    mutating func e(_ e: Live.Event) -> [Do] { s.event(e, now: now) }
    mutating func wait(_ seconds: Double, sounding: Bool = false) -> [Do] {
        var o: [Do] = []; let end = now + seconds
        while now < end { now += 0.05; o += s.tick(sounding: sounding, now: now) }
        return o
    }
    /// The person says something, and it is written down.
    @discardableResult mutating func says(_ text: String) -> [Do] {
        n += 1
        return e(.personStarts("p\(n)")) + e(.personStops) + e(.heard(item: "p\(n)", text: text))
    }
    @discardableResult mutating func answers(_ id: String, _ calls: Cloud.Call...) -> [Do] { e(.began(id)) + done(id, calls) }
    @discardableResult mutating func done(_ id: String, _ calls: [Cloud.Call] = []) -> [Do] { e(.ended(reply: id, calls: calls, how: .whole, spent: .init(tokens: 10, dollars: 0.001))) }
    @discardableResult mutating func stepped(_ text: String, screen: String? = nil, halted: Bool = false, missed: Bool = false) -> [Do] {
        s.stepped(.init(text: text, screen: screen, halted: halted, missed: missed, outcome: missed ? .nothingChanged("x") : nil), now: now)
    }
}
private func call(_ id: String, _ name: String = "press") -> Cloud.Call { .init(id: id, name: name, input: ["id": 1]) }

private extension [Live.Do] {
    var sent: [Live.Ask] { compactMap { if case .send(let a) = $0 { return a }; return nil } }
    var steps: [String] { compactMap { if case .step(let c, _) = $0 { return c.id }; return nil } }
    var refused: [String] { sent.compactMap { if case .result(let c, let t) = $0, t.hasPrefix("Not done") { return c }; return nil } }
    var replies: Int { sent.filter { if case .reply = $0 { return true }; return false }.count }
    var ended: Live.Why? { compactMap { if case .end(let w) = $0 { return w }; return nil }.first }
    var heldBack: Bool { contains { if case .holdBack = $0 { return true }; return false } }
    var silent: Bool { contains { if case .quiet = $0 { return true }; return false } }
    var echo: Bool { contains { if case .echo = $0 { return true }; return false } }
    var plays: Bool { contains { if case .play = $0 { return true }; return false } }
}

@Test func liveAStepIsDoneAndTheAIGoesOn() {
    var t = Talking()
    t.says("press five")
    #expect(t.wait(0.1).replies == 0, "the server starts the first answer by itself")
    var o = t.answers("r1", call("c1"))
    #expect(o.steps == ["c1"])
    #expect(o.contains { if case .step(_, "press five") = $0 { return true }; return false })
    o = t.stepped("Pressed Five", screen: "<screen>1</screen>")
    #expect(o.sent == [.result(call: "c1", text: "Pressed Five"), .screen(item: "look_1", text: "<screen>1</screen>", pictures: []), .reply(talk: false)])
    // The next look takes the place of this one.
    #expect(t.answers("r2", call("c2", "look")).steps == ["c2"])
    o = t.stepped("Here it is", screen: "<screen>2</screen>")
    #expect(o.sent == [.result(call: "c2", text: "Here it is"), .forget("look_1"), .screen(item: "look_2", text: "<screen>2</screen>", pictures: []), .reply(talk: false)])
}

@Test func liveDoesOneStepAtATime() {
    var t = Talking()
    t.says("do both")
    #expect(t.answers("r1", call("c1"), call("c2")).steps == ["c1"])
    // Asked for more while the first is still going on.
    var o = t.answers("r2", call("c3", "keys"))
    #expect(o.steps.isEmpty && o.refused == ["c3"])
    // The second was chosen from a look that is old now.
    o = t.stepped("Pressed", screen: "x")
    #expect(o.steps.isEmpty && o.refused == ["c2"] && o.replies == 1)
}

@Test func afterStopLiveDoesNothingUntilThePersonAsksAgain() {
    var t = Talking()
    t.says("delete these")
    t.answers("r1", call("c1"))
    // An answer that began before the stop comes in after it.
    _ = t.e(.began("r2"))
    var o = t.s.hold()
    #expect(o.silent && o.sent.contains(.cancel))
    #expect(t.stepped("Stopped.", halted: true).replies == 0, "the AI isn't asked to go on")
    o = t.done("r2", [call("c2")])
    #expect(o.steps.isEmpty && o.refused == ["c2"])
    #expect(t.wait(5).isEmpty)
    // An answer that begins by itself is called off, and does nothing.
    o = t.answers("r3", call("c3"))
    #expect(o.sent.contains(.cancel) && o.steps.isEmpty && o.refused == ["c3"])
    // Something new from the person, and it works again.
    t.says("open the report")
    #expect(t.answers("r4", call("c4", "open")).steps == ["c4"])
}

@Test(arguments: [("open the report", true), ("stop", false), ("", false)])
func afterStopALiveStepWaitsUntilTheWordsAreKnown(_ words: String, _ goes: Bool) {
    var t = Talking()
    _ = t.s.hold()
    _ = t.e(.personStarts("p")); _ = t.e(.personStops)
    // The step is here before the words are.
    var o = t.answers("r", call("c", "open"))
    #expect(o.steps.isEmpty && o.refused.isEmpty)
    o = t.e(.heard(item: "p", text: words))
    #expect(o.steps == (goes ? ["c"] : []) && o.refused == (goes ? [] : ["c"]))
}

@Test func afterStopALiveStepWhoseWordsNeverComeIsRefused() {
    var t = Talking()
    _ = t.s.hold()
    _ = t.e(.personStarts("p")); _ = t.e(.personStops)
    t.answers("r", call("c", "open"))
    #expect(t.wait(6).refused == ["c"])
}

@Test(arguments: ["stop", "Stop!", "wait", "detente", "रुको", "停止", "arrête"])
func stopInWordsEndsALiveStepInAnyLanguage(_ word: String) {
    var t = Talking()
    t.says("press five")
    t.answers("r1", call("c1"))
    #expect(t.says(word).heldBack)
    // The answer the server starts to those words says and does nothing.
    let o = t.answers("r2", call("c2"))
    #expect(o.steps.isEmpty && o.refused == ["c2"])
}

@Test func noStopsALiveStepButNotTheTalk() {
    var t = Talking()
    t.says("press five")
    t.answers("r1", call("c1"))
    #expect(t.says("no").heldBack)
    // "Is this the right one?" "No."
    t = Talking()
    #expect(!t.says("no").heldBack)
    #expect(t.answers("r1", call("c1", "look")).steps == ["c1"])
}

@Test func noSpokenWordsSayYesInLiveVoice() {
    var t = Talking()
    t.says("send it")
    t.answers("r1", call("c1"))
    var o = t.s.asks(now: t.now)
    #expect(o.sent.contains { if case .tell(let x) = $0 { return x.contains("press “Do it” or “Don’t do it” on the screen") }; return false } && o.sent.contains(.reply(talk: true)))
    // Said by the person, a video, or the AI itself: nothing comes of it.
    _ = t.e(.began("r2")); _ = t.e(.words("Yes. Yes, go ahead."))
    t.done("r2")
    for w in ["yes", "yes, send it", "go ahead"] {
        o = t.says(w)
        #expect(o.allSatisfy { if case .quiet = $0 { return true }; if case .send(.cancel) = $0 { return true }; return false }, "\(w)")
    }
    // Nor can the AI press something else meanwhile.
    o = t.answers("r3", call("c3", "keys"))
    #expect(o.steps.isEmpty && o.refused == ["c3"])
}

@Test func talkingOverLiveVoiceSilencesItAtOnce() {
    var t = Talking()
    t.says("tell me about this")
    _ = t.e(.began("r1")); _ = t.e(.words("This is a long story about files"))
    func sound(_ r: String) -> Live.Event { .sound(reply: r, item: "i", pcm: Array(repeating: 1, count: 2400)) }
    #expect(t.e(sound("r1")).plays)
    let o = t.s.interrupted()
    #expect(o.count == 2 && o.silent && o.sent == [.cancel])
    #expect(!t.e(sound("r1")).plays, "the rest of that answer isn't heard")
    t.says("shorter please")
    _ = t.e(.began("r2"))
    #expect(t.e(sound("r2")).plays)
}

@Test func liveVoicesOwnVoiceAsksForNothing() {
    let own = "You can press the delete button now", back = "press the delete button"
    var t = Talking()
    _ = t.s.hold()
    t.says("what is this")
    _ = t.e(.began("r1")); _ = t.e(.words(own))
    _ = t.s.hold(); _ = t.s.interrupted()
    #expect(t.says(back).echo)
    // The answer to it is called off, and a stop before it still holds.
    var o = t.answers("r2", call("c"))
    #expect(o.sent.contains(.cancel) && o.steps.isEmpty && o.refused == ["c"])
    // The same without a stop, while the answer before is still being called off.
    t = Talking()
    _ = t.e(.began("r1")); _ = t.e(.words(own))
    _ = t.s.interrupted()
    t.says(back)
    o = t.answers("r2", call("c"))
    #expect(o.sent.contains(.cancel) && o.steps.isEmpty)
    // What the person says next is theirs again.
    t.says("press five")
    #expect(t.answers("r3", call("c")).steps == ["c"])
    // A cough after a stop is no request.
    t = Talking()
    _ = t.s.hold()
    t.says("")
    #expect(t.answers("r", call("c")).refused == ["c"])
    // The same words said when it wasn't talking are the person's.
    t = Talking()
    _ = t.e(.began("r1")); _ = t.e(.words(own))
    t.done("r1")
    #expect(!t.says(back).echo)
}

@Test func liveVoiceEndsByItself() {
    var t = Talking()
    #expect(t.wait(59).ended == nil)
    #expect(t.wait(2).ended == .quiet)
    #expect(!t.s.listens)
    // Not in the middle of a step or while it talks.
    t = Talking()
    t.says("press five")
    t.answers("r", call("c"))
    #expect(t.wait(100).ended == nil)
    // But a step that hangs doesn't keep the microphone on, and neither does a question nobody answers.
    #expect(t.wait(150).ended == .quiet)
    t = Talking()
    t.says("press send")
    t.answers("r", call("c"))
    _ = t.s.asks(now: t.now)
    t.answers("ask")
    #expect(t.wait(50).ended == nil)
    #expect(t.wait(15).ended == .quiet)
    t = Talking()
    #expect(t.wait(100, sounding: true).ended == nil)
    // However much is said, half an hour is enough.
    t = Talking()
    var end: Live.Why?
    for i in 0..<70 { t.says("and then"); t.answers("r\(i)"); end = end ?? t.wait(30).ended }
    #expect(end == .long && t.now > 1900)
}

@Test func aWordOrTheAICanEndLiveVoice() {
    for w in ["that's all", "goodbye"] { var t = Talking(); #expect(t.says(w).ended == .asked, "\(w)") }
    var t = Talking()
    t.says("thanks")
    #expect(t.answers("r", call("c", "end_conversation")).ended == nil)
    #expect(!t.s.listens, "nothing more is sent while it says goodbye")
    #expect(t.wait(2, sounding: true).ended == nil)
    #expect(t.wait(0.1).ended == .asked)
}

@Test func theMonthlyLimitEndsLiveVoiceWithoutAnotherRequest() {
    var t = Talking()
    t.s.left = 0.0015
    t.says("press five")
    #expect(t.answers("r1", call("c1")).steps == ["c1"])
    t.s.left = 0
    #expect(t.stepped("Pressed").replies == 0)
    var o = t.wait(0.2)
    #expect(o.replies == 0 && o.ended == .cap)
    // Sound that isn't billed yet counts too.
    t = Talking()
    t.s.left = 0.001
    _ = t.e(.personStarts("p"))
    o = []
    for _ in 0..<20 { o += t.s.sound(Array(repeating: 0, count: 24_000)); o += t.wait(1) }
    #expect(o.ended == .cap)
    #expect(o.contains { if case .spent(let s) = $0 { return s.dollars > 0.0009 }; return false }, "the last bit is written down")
}

@Test func liveVoiceNeverGoesOnForeverByItself() {
    var t = Talking(), done = 0, asked = 0, o: [Live.Do] = []
    t.says("keep going")
    for i in 0..<40 where i == 0 || o.replies > 0 {
        o = t.answers("r\(i)", call("c\(i)", "scroll"))
        if !o.steps.isEmpty { done += 1; o = t.stepped("Scrolled") }
        asked += o.replies
    }
    #expect(done == 3 && asked == 4, "three steps, and one last answer to say so")
}

@Test func failuresEndLiveVoiceWithAReason() {
    var t = Talking()
    func fail(_ t: inout Talking, _ id: String, _ why: Live.Why?) -> [Live.Do] { _ = t.e(.began(id)); return t.e(.ended(reply: id, calls: [call("c")], how: .failed(why), spent: .init())) }
    let o = fail(&t, "a", nil)
    #expect(o.steps.isEmpty && o.ended == nil)
    _ = fail(&t, "b", nil)
    #expect(fail(&t, "c", nil).ended == .company)
    t = Talking()
    #expect(fail(&t, "a", .credit).ended == .credit)
    // Nothing is said twice about the end.
    t = Talking()
    #expect(t.e(.over(.lost)).ended == .lost)
    #expect(t.e(.over(.key)).ended == nil)
}

@Test func aLiveAnswerWaitsItsTurn() {
    var t = Talking()
    t.says("press five")
    t.answers("r1", call("c1"))
    // The person talks while the step is done: the server answers them, and the result is told after that.
    _ = t.e(.personStarts("q"))
    #expect(t.stepped("Pressed").replies == 0)
    _ = t.e(.personStops)
    #expect(t.wait(0.5).replies == 0)
    _ = t.e(.began("r2"))
    #expect(t.done("r2").replies == 1)
}

@Test func liveStepsThatComeToNothingDontGoOnForever() {
    var t = Talking(Talking.limits(steps: 30))
    t.says("open the folder")
    for n in 0..<5 {
        #expect(t.answers("r\(n)", call("c\(n)")).steps.count == 1)
        t.stepped("Nothing changed.", missed: true)
    }
    let o = t.answers("r5", call("c5"))
    #expect(o.steps.isEmpty && o.refused == ["c5"] && o.sent.contains(.reply(talk: true)))
    // The person decides, and it may try again.
    t.answers("r6")
    t.says("try the other one")
    #expect(t.answers("r7", call("c7")).steps == ["c7"])
}

@Test func aLiveAnswerThatNeverFinishedIsCountedToo() {
    // The first one reads the rules and the tools. A later one reads about as much as the one before it.
    for (before, want) in [(false, 0.002), (true, 0.05)] {
        var t = Talking()
        if before { _ = t.e(.began("r0")); _ = t.e(.ended(reply: "r0", calls: [], how: .whole, spent: .init(tokens: 9, dollars: 0.05))) }
        let had = t.s.total.dollars
        _ = t.e(.began("r1"))
        _ = t.s.over(.asked)
        #expect(abs(t.s.total.dollars - had - want) < 1e-9)
    }
    var t = Talking()
    _ = t.s.over(.asked)
    #expect(t.s.total == .init())
}

@Test func anotherWindowMakesTheOldLookUseless() {
    var t = Talking()
    t.says("press five")
    t.answers("r1", call("c1"))
    t.stepped("Pressed", screen: "one")
    let o = t.s.moved()
    #expect(o.sent.first == .forget("look_1") && o.sent.count == 2)
    t.answers("r2", call("c2", "look"))
    #expect(!t.stepped("Here", screen: "two").sent.contains(.forget("look_1")), "it is gone already")
}
