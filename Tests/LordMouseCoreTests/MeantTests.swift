import Foundation
import Testing
@testable import LordMouseCore

/// Fixtures/heard-in-a-room.json: what was said, by whom it was meant for.
private let phrases: [String: [String]] = {
    let u = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Fixtures/heard-in-a-room.json")
    return try! JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: u))
}()
private func wrong(_ list: String, _ ok: (Meant) -> Bool) -> [String] { phrases[list]!.filter { !ok(Meant.byWords($0)) }.map { "\($0) -> \(Meant.byWords($0))" } }

/// One after another: all at once they take the whole processor, and tests that watch the clock beside them fail.
@Suite(.serialized) struct MeantTests {
    @Test func whatIsAskedOfAMacGetsThrough() { #expect(wrong("pc") { $0 >= .likely } == []) }
    @Test func whatPeopleSayToEachOtherDoesNot() { #expect(wrong("people") { $0 <= .about } == []) }
    @Test func whatCanBeEitherIsAskedAbout() { #expect(wrong("either") { $0 == .unsure } == []) }
    @Test func thanksAreLetGo() {
        for s in ["Oh no", "Well, okay", "Thank you.", "Thanks a lot", "Oh, nice", "Okay, great, thanks", "Very good", "Perfect", "please", "so, anyway"] { #expect(Meant.byWords(s) == .nothing, "\(s)") }
        for s in ["How old is she?", "Where was he born?", "When does she arrive?", "Who is his wife?"] { #expect(Meant.byWords(s) == .about, "\(s)") }
    }

    /// 230 phrases written down before the rules were tried on them.
    @Test func phrasesFromARoomFullOfPeople() {
        func of(_ l: String) -> (n: Int, done: Int, asked: Int) { let m = phrases["room_" + l]!.map { Meant.byWords($0) }; return (m.count, m.filter { $0 >= .likely }.count, m.filter { $0 == .unsure }.count) }
        let a = of("to_lordmouse"), b = of("between_people"), c = of("could_be_either")
        #expect(a.n == 100 && a.done >= 88 && a.done + a.asked >= 98, "\(a)")
        #expect(b.n == 100 && b.done <= 3 && b.done + b.asked <= 21, "\(b)")
        #expect(c.n == 30 && c.done <= 18 && c.done + c.asked >= 29, "\(c)")
    }

    @Test func anotherRequestIsToldFromAChange() {
        #expect(phrases["anew"]!.filter { !Meant.beginsAnew($0) } == [])
        #expect(phrases["change"]!.filter { Meant.beginsAnew($0) } == [])
        // Whatever is asked for can be taken back in the same breath, and what only adds to it takes nothing back.
        var taken: [String] = [], lost: [String] = []
        for a in phrases["asked"]! {
            taken += phrases["back"]!.map { "\(a). \($0)" }.filter { Meant.beginsAnew($0) }
            lost += phrases["more"]!.map { "\(a). \($0)" }.filter { !Meant.beginsAnew($0) }
        }
        #expect(taken == [] && lost == [])
        #expect(Meant.withNow("write a message to Rosa", heard: "can you now write a message to Rosa") == "now write a message to Rosa")
        #expect(Meant.holds("Open YouTube and find a video about baking bread", "Okay, open YouTube!") && !Meant.holds("open YouTube", "open Calculator") && !Meant.holds("open YouTube", "okay"))
    }

    @Test func theMomentTellsWhatIsDoubtful() {
        var m = Meant.Moment()
        #expect(Meant.weigh(.sure, m) == .act && Meant.weigh(.likely, m) == .act && Meant.weigh(.unsure, m) == .ask && Meant.weigh(.people, m) == .leave && Meant.weigh(.nothing, m) == .pass)
        m.justNow = true; m.more = true
        #expect(Meant.weigh(.unsure, m) == .act)
        m.people = true; m.among = true
        #expect(Meant.weigh(.unsure, m) == .leave && Meant.weigh(.likely, m) == .press && Meant.weigh(.sure, m) == .act)
        // The answer to its question can be any words. Not while others talk.
        m = .init(); m.asked = true; m.justNow = true
        #expect(Meant.weigh(.people, m) == .act)
        // Hardly heard: only a plain command.
        m = .init(); m.sure = 0.3
        #expect(Meant.weigh(.likely, m) == .ask && Meant.weigh(.sure, m) == .act)
        m = .init(); m.atWork = true; m.waits = true
        #expect(Meant.weigh(.likely, m) == .ask)
    }
}
