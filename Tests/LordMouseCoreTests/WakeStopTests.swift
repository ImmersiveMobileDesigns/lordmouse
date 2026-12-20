import Testing
@testable import LordMouseCore


@Test func aStopGetsThroughWhileOthersTalkOn() {
    /// What is heard of one phrase, bit by bit: "|" is a breath.
    func stops(_ said: String) -> Bool {
        var m = Wake.Minding(), all = "", hit = false
        for part in said.components(separatedBy: "|") {
            all += (all.isEmpty ? "" : " ") + part.trimmingCharacters(in: .whitespaces)
            if m.hears(all, quiet: false) || m.hears(all, quiet: true) { hit = true }
        }
        #expect(m.stopped == hit)
        return hit
    }
    for said in ["Stop!", "stop it now", "Stop, stop, stop!", "stop, LordMouse", "Hey LordMouse, stop", "And then he went home | hey lord mouse stop | and bought some milk", "He went home. | Stop! | And bought some milk."] { #expect(stops(said), "\(said)") }
    for said in ["yes", "stop the music", "He told me to stop", "open Notepad", "the bus stop", "I told her to stop at the shop", "And then he went home | the bus stop was closed", "And then he went home | he said, stop!",
                 "I told him to | stop.", "And then he went home | to the store and bought some milk", ""] { #expect(!stops(said), "\(said)") }
}
@Test func onePhraseIsOneStop() {
    var m = Wake.Minding()
    #expect(m.hears("Stop!", quiet: true) && !m.hears("Stop! He left.", quiet: true) && !m.hears("Stop! He left. Stop!", quiet: true))
}

@Test func whatToDoInsteadCanFollowAStopWithoutTheName() {
    #expect(Wake.instead("Open Calculator.", afterStop: true) == "Open Calculator")
    #expect(Wake.instead("Press Add to basket.", afterStop: true) == "Press Add to basket")
    #expect(Wake.instead("Open the second one instead.", afterStop: true) == "Open the second one instead")
    // In one breath with the stop.
    #expect(Wake.instead("Stop! Open Calculator.", afterStop: false) == "Open Calculator")
    for said in ["Stop, stop, stop!", "Stop it now.", "Stop! Thank you.", "Stop! Never mind.", "Stop! And then he went home"] { #expect(Wake.instead(said, afterStop: false) == nil, "\(said)") }
    // What they say to somebody else, or nothing to do. And only a stop opens it for that.
    for next in ["And then we all went home.", "He told me about it yesterday.", "Thanks.", "Okay.", "No.", "So nobody wanted to go out again.", "What a day.", "Stop."] { #expect(Wake.instead(next, afterStop: true) == nil, "\(next)") }
    #expect(Wake.instead("Open Calculator.", afterStop: false) == nil)
}
