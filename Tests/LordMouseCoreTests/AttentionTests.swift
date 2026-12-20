import Foundation
import Testing
@testable import LordMouseCore

/// When LordMouse stops listening by itself.
@Suite struct AttentionTests {
    private let t = Date(timeIntervalSinceReferenceDate: 1000)
    private func at(_ s: TimeInterval) -> Date { t.addingTimeInterval(s) }

    @Test func aConversationEndsThoughOthersTalkOn() {
        let a = Attention(t)
        #expect(a.over(.waiting, hearing: false, at(59)) == nil && a.over(.waiting, hearing: false, at(61)) == .nobody)
        // Somebody is in the middle of saying something: it may be for LordMouse. But not for ever.
        #expect(a.over(.waiting, hearing: true, at(61)) == nil && a.over(.waiting, hearing: true, at(91)) == .nobody)
        // Longer for the answer to its own question, and never while a task works.
        #expect(a.over(.answering, hearing: false, at(61)) == nil && a.over(.answering, hearing: false, at(121)) == .nobody && a.over(.busy, hearing: false, at(9999)) == nil)
        var b = a; b.heed(at(50))
        #expect(b.over(.waiting, hearing: false, at(100)) == nil && b.over(.waiting, hearing: false, at(111)) == .nobody)
        // Others talking is no reason to go on.
        b.peopleSpoke(at(105)); #expect(b.over(.waiting, hearing: false, at(111)) == .nobody)
    }
    @Test func afterWordsItCouldMakeNothingOfItStaysAMoment() {
        var a = Attention(t); a.stay(at(300))
        #expect(a.over(.waiting, hearing: false, at(319)) == nil && a.over(.waiting, hearing: false, at(321)) == .nobody && at(300).timeIntervalSince(a.heeded) > 15)
        a.heed(at(320)); a.stay(at(321)); #expect(a.heeded == at(320))
    }
    @Test func threePhrasesThatWereNotForItEndIt() {
        var a = Attention(t)
        a.stray(asks: false, at(1)); a.stray(asks: true, at(2)); #expect(a.over(.waiting, hearing: false, at(20)) == nil)
        a.stray(asks: false, at(3))
        #expect(a.over(.waiting, hearing: false, at(6)) == nil && a.over(.waiting, hearing: false, at(8)) == .notForMe && a.over(.waiting, hearing: true, at(8)) == nil && a.over(.busy, hearing: false, at(8)) == nil)
        // With a question there is time to answer it, and the answer keeps it going.
        var b = Attention(t); for s in 1...3 { b.stray(asks: s == 3, at(Double(s))) }
        #expect(b.over(.waiting, hearing: false, at(14)) == nil && b.over(.waiting, hearing: false, at(16)) == .notForMe)
        b.heed(surely: true, at(10)); #expect(b.over(.waiting, hearing: false, at(16)) == nil)
        b.stray(asks: false, at(17)); #expect(b.over(.waiting, hearing: false, at(30)) == nil)
        var c = Attention(t); for _ in 1...2 { c.stray(asks: false, at(1)) }; c.took(); c.stray(asks: false, at(2))
        #expect(c.over(.waiting, hearing: false, at(20)) == nil)
    }
    @Test func whatItAsksOutLoudGetsTheWholeTimeToAnswer() {
        var a = Attention(t); a.asksAloud(at(58))
        #expect(a.over(.waiting, hearing: false, at(61)) == nil && a.over(.waiting, hearing: false, at(72)) == nil && a.over(.waiting, hearing: false, at(74)) == .nobody)
        // That it asked doesn't count as something that was for it: the next words are looked at as closely as before.
        #expect(a.heeded == t)
        // The third phrase that wasn't for it: the time to answer begins once it has been said.
        var b = Attention(t); for s in 1...3 { b.stray(asks: true, at(Double(s))) }; b.asksAloud(at(10))
        #expect(b.over(.waiting, hearing: false, at(16)) == nil && b.over(.waiting, hearing: false, at(26)) == .notForMe)
        // Something for it in between, and all of that is over.
        a.heed(at(60)); #expect(a.over(.waiting, hearing: false, at(119)) == nil && a.over(.waiting, hearing: false, at(121)) == .nobody)
        var c = Attention(t); c.asksAloud(at(1)); #expect(c.over(.waiting, hearing: false, at(20)) == nil && c.over(.paused(since: t), hearing: false, at(301)) == .stillPaused)
    }
    @Test func aTaskThatWaitsDoesNotKeepTheMicrophoneOn() {
        let a = Attention(t)
        #expect(a.over(.paused(since: at(1000)), hearing: false, at(1299)) == nil && a.over(.paused(since: at(1000)), hearing: false, at(1301)) == .stillPaused)
        var b = a; b.heed(at(1200)); #expect(b.over(.paused(since: at(1000)), hearing: false, at(1301)) == nil)
    }
    @Test func peopleAreAboutForAMoment() {
        var a = Attention(t)
        #expect(!a.peopleAbout(t) && !a.among(t))
        a.peopleSpoke(t); #expect(a.peopleAbout(at(9)) && !a.peopleAbout(at(11)) && !a.among(at(1)))
        a.peopleSpoke(at(20)); #expect(a.among(at(21)) && !a.among(at(66)))
        a.peopleSpoke(at(100)); #expect(!a.among(at(101)))
        a.heed(at(101)); #expect(a.peopleAbout(at(102))); a.heed(surely: true, at(102)); #expect(!a.peopleAbout(at(102)))
    }
    @Test func aStopSaidInOneBreathIsOneStop() {
        var a = Attention(t); a.stopped(t)
        #expect(a.sameBreath(at(-1)) && a.sameBreath(at(0.5)) && !a.sameBreath(at(1)))
        #expect(a.justCut(ending: false, at(29)) && !a.justCut(ending: false, at(31)) && a.justCut(ending: true, at(31)))
        a.took(); #expect(!a.justCut(ending: true, at(1)))
    }
    @Test func theSoundTellsWhenTheyBeganToSpeak() {
        var h = Hush()
        func hear(_ loud: Bool, _ seconds: Double) { for _ in 0..<Int((seconds * 20).rounded()) { h.hear(loud ? 0.2 : 0.001, for: 0.05) } }
        func about(_ s: Double) -> Bool { abs(h.since - s) < 0.01 }
        hear(false, 2); #expect(h.since == 0)
        // "Stop … stop": one breath. The words for it may come long after.
        hear(true, 0.4); hear(false, 0.3); hear(true, 0.4); #expect(about(1.1)); hear(false, 1); #expect(about(2.1))
        hear(true, 0.2); #expect(about(0.2))
        #expect(abs(Voice().began().timeIntervalSinceNow + 0.5) < 0.1)
    }
    @Test func lettingSomethingInTakesAButton() {
        #expect(Engine.Question.link("open Notes").needsButton && Engine.Question.link(workflow: "Morning").needsButton)
        #expect(Engine.Question.connect(Visitors.Visitor(id: "x", name: nil, known: false)).needsButton)
        #expect(!Engine.Question(action: "Press Send", app: "Mail", frame: .zero).needsButton)
    }
}
