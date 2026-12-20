import Foundation
import Testing
@testable import LordMouseCore

/// "Was that for me?" while a task runs: what is no to that, and what is for the task.
@Test func aNoToTheQuestionLeavesTheTaskAlone() {
    for said in ["No.", "Never mind.", "Oh, never mind", "No, that was for Mira.", "Not you!", "Forget it", "It's nothing.", "No, it's fine, keep going.", "No, carry on.", "Never mind, I was talking to Mira.", "I changed my mind", "No, no."] {
        #expect(Talk.turnsAway(said) == "", "\(said)")
    }
    // What comes after it is heard by itself.
    #expect(Talk.turnsAway("Never mind. Open Calculator.") == "Open Calculator.")
    #expect(Talk.turnsAway("No, that was for Mira. Cancel the task.") == "Cancel the task.")
    #expect(Talk.turnsAway("Never mind. Stop!") == "Stop!")
    for said in ["Stop", "Stop it", "Cancel", "Cancel that", "Don't do it", "No, don't do it!", "Wait, no!", "Don't", "Open Calculator", "Yes", "Carry on", "Wait", ""] { #expect(Talk.turnsAway(said) == nil, "\(said)") }
    #expect(Talk.saysGoOn("No, carry on.") && Talk.saysGoOn("No, it's fine, keep going") && !Talk.saysGoOn("No, that was for Mira"))
    #expect(Talk.corrects("not that one") && Talk.corrects("skip it") && !Talk.corrects("never mind") && !Talk.corrects("no"))
    #expect(Talk.waitsAndRefuses("Wait, not that one") && Talk.waitsAndRefuses("Wait, don't send it") && !Talk.waitsAndRefuses("Wait, the blue one"))
}

@Test func theyAnswerWhileItStillTalks() {
    let asks = "I found two folders called Trips. Should I open the newer one now or leave them both closed?", near = "Should I open the newer one"
    func over(_ s: String, _ n: String = near) -> String? { Talk.answerOver(s, over: asks, near: n) }
    #expect(over("yes") == "yes" && over("Yeah.") == "yes" && over("No") == "No" && over("LordMouse, yes") == "yes")
    #expect(over("yes, the older one please") == "yes, the older one please" && over("no, open the older one") == "no, open the older one")
    // Its own words first, and then theirs.
    #expect(over("should I open the newer one yes") == "yes" && over("should I open the newer no") == "no")
    // Its own words alone, somebody telling a story, and a stop, which has its own way.
    for s in ["should I open the newer one", "I told him no", "she said yes to me", "stop", "open Calculator", ""] { #expect(over(s) == nil, "\(s)") }
    // What it is reading just then can be its own.
    let says = "Press No to keep the file. Do you know where it is?"
    #expect(Talk.answerOver("no", over: says, near: "Press No to keep") == nil && Talk.answerOver("press no to keep", over: says, near: says) == nil)
    #expect(Talk.answerOver("no", over: says, near: "Do you know where it is?") != nil)
    #expect(Talk.cutsIn("yes", over: asks, near: near) && !Talk.cutsIn("the newer one", over: asks, near: near))
    #expect(Talk.beginsWithAnAnswer("yes, that one") && Talk.beginsWithAnAnswer("not yet") && !Talk.beginsWithAnAnswer("open Notes"))
    #expect(Talk.unsureAnswer("yes", sure: 0.4) && !Talk.unsureAnswer("yes", sure: 0.8) && !Talk.unsureAnswer("yes", sure: 0) && !Talk.unsureAnswer("no", sure: 0.4))
}

@Test func whatItReadsIsCutToTheMoment() {
    #expect(Mouth.piece("one two three four five six seven", 4, 13) == "two three four five six")
    #expect(Mouth.piece("one two", 0, 99) == "one two" && Mouth.piece("", 0, 3) == "")
}

@Test func whatWasTakenBackIsNotDone() {
    let a = Agent(Cloud(.init(provider: .onDevice, model: "")))
    a.steer("use the blue one"); a.takeBack("use the blue one"); #expect(a.toldTooLate() == nil)
    // Read by then: the AI is told, and that word itself is no request once it has ended.
    a.takeBack("use the blue one"); #expect(a.toldMore)
    a.steer("and save it"); #expect(a.toldTooLate() == "and save it")
}

@Test func answersAreReadOutUnlessThatIsOff() {
    let d = UserDefaults.standard, was = d.object(forKey: "ai.speaks")
    defer { d.set(was, forKey: "ai.speaks") }
    d.removeObject(forKey: "ai.speaks"); #expect(Preferences.speaks)
    Preferences.speaks = false; #expect(!Preferences.speaks)
}
