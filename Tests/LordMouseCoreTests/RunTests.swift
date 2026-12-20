import Foundation
import Testing
@testable import LordMouseCore

@Test func nothingStartsWhileATaskRunsOrAQuestionWaits() {
    for from in Turn.From.allCases {
        #expect(Turn().allows(from), "\(from)")
        #expect(!Turn(working: true).allows(from), "\(from)")
        #expect(!Turn(asking: true).allows(from), "\(from)")
    }
}

@Test func onlyThePersonMayInterruptThePerson() {
    // Talking to LordMouse, or typing to it, is the person's own next request on its way.
    #expect(Turn(listening: true).allows(.person) && Turn(typing: true).allows(.person))
    #expect(!Turn(listening: true).allows(.outside) && Turn(typing: true).allows(.outside))
    #expect(!Turn(listening: true).allows(.background) && !Turn(typing: true).allows(.background))
}

@Test func everyRequestKeepsItsOwnDetails() async {
    // A task that really presses things asks its question while one that only shows is running beside it.
    @Sendable func question(_ r: Run) async -> (guide: Bool, agent: Int?, phone: String?, mine: Bool) {
        await Run.$current.withValue(r) {
            await Task { try? await Task.sleep(for: .milliseconds(20)); let c = Run.current; return (c.guide, c.agent, c.phone, c.fromPerson) }.value
        }
    }
    let shown = { var r = Run(agent: 7, shows: true); r.guide = true; return r }()
    async let real = question(Run(phone: "p1")), guide = question(shown)
    let (a, b) = await (real, guide)
    #expect(!a.guide && a.agent == nil && a.phone == "p1" && a.mine)
    #expect(b.guide && b.agent == 7 && b.phone == nil && !b.mine)
    #expect(!Run.current.guide && Run.current.fromPerson)      // and nothing is left behind
}

@Test func onlyThePersonsOwnWordsCountAsTheirs() {
    #expect(Run().fromPerson && Run(phone: "p1").fromPerson && Run(scheduled: true).fromPerson && Run(shows: true).fromPerson)
    #expect(!Run(agent: 1).fromPerson && !Run(unchecked: true).fromPerson)
    #expect(Run().id != Run().id)
}
