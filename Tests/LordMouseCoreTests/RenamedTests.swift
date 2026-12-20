import Foundation
import Testing
@testable import LordMouseCore

/// A page can turn "Continue" into "Pay now" while a question waits or the AI thinks. The rules have to see the new name.
private final class Seen: @unchecked Sendable { var asked: [String] = [], pressed: [String] = [], details: [String] = [] }

private func thing(_ label: String, _ role: String = "Button") -> Control { Control(role: role, label: label) }

/// Presses like the real one, for a button whose name goes through these.
private func changing(_ names: [String], _ seen: Seen) -> (Control, String, pid_t) async throws -> Outcome {
    let left = Seen(); left.asked = names
    return { c, _, _ in
        if let next = left.asked.first { left.asked.removeFirst(); if let now = c.renamed(to: next) { throw Hands.Renamed(now: now) } }
        seen.pressed.append(c.label)
        return .worked("Pressed \(c.named)")
    }
}

@Test func aNewNameIsNoticedAndTheSameNameIsNot() {
    #expect(thing("Continue").renamed(to: "Pay now")?.label == "Pay now")
    #expect(thing("Continue").renamed(to: "Continue") == nil && thing("Reply #2").renamed(to: "Reply") == nil && thing("Issue #2").renamed(to: "Issue #2") == nil)
    #expect(thing("Issue #2").renamed(to: "Issue #3")?.label == "Issue #3")
    #expect(thing("File > Close Tab", "MenuItem").renamed(to: "Close Tab") == nil && thing("File > A > B", "MenuItem").renamed(to: "A > B") == nil)
    #expect(thing("File > Close Tab", "MenuItem").renamed(to: "Close Window")?.label == "File > Close Window")
    // A button without a name of its own gets a made-up one, and one that loses its name has to ask.
    #expect(thing("(no name) by Sam").renamed(to: "") == nil && thing("(no name) by Sam").renamed(to: "Delete")?.label == "Delete")
    #expect(thing("Continue").renamed(to: "")?.label == Screen.noName)
    #expect(thing("Message Sam", "TextField").renamed(to: "Hello") == nil)
    // A name that has settled isn't new a second time.
    for (from, to) in [("Continue", "Pay now"), ("Continue", ""), ("(no name)", "Pay")] { #expect(thing(from).renamed(to: to)!.renamed(to: to) == nil) }
}

/// Here because they depend on when LordMouse asks, which the other tests in PolicyTests change for a moment.
extension PolicyTests {
    @Test func aButtonThatBecomesPayAsksFirst() async {
        for yes in [false, true] {
            let e = Engine(), seen = Seen()
            e.confirm = { q in seen.asked.append(q.said.english); seen.details.append(q.detail ?? ""); return yes }
            e.hands = changing(["Pay now"], seen)
            let o = await e.act(thing("Continue"), step: "press Continue", pid: -1, how: "").0
            #expect(seen.asked == ["Press Pay now"] && seen.details[0].contains("Continue") && o.ok == yes && seen.pressed == (yes ? ["Pay now"] : []))
        }
        // The yes was for "Send". It doesn't count for what the button turned into.
        let e = Engine(), seen = Seen()
        e.confirm = { q in seen.asked.append(q.said.english); return seen.asked.count == 1 }
        e.hands = changing(["Delete everything"], seen)
        #expect(await !e.act(thing("Send"), step: "press Send", pid: -1, how: "").0.ok && seen.asked == ["Press Send", "Press Delete everything"] && seen.pressed.isEmpty)
    }

    @Test func aHarmlessNewNameIsPressedAndNamedRight() async {
        let e = Engine(), seen = Seen()
        e.confirm = { _ in seen.asked.append("asked"); return false }
        e.hands = changing(["Next step"], seen)
        let o = await e.act(thing("Continue"), step: "press Continue", pid: -1, how: "").0
        #expect(o.english == "Pressed Next step" && seen.asked.isEmpty && seen.pressed == ["Next step"])
        // Never pressed: it became something LordMouse doesn't do, or never keeps a name.
        e.hands = changing(["Force Quit"], seen)
        #expect(await !e.act(thing("Continue"), step: "press Continue", pid: -1, how: "").0.ok)
        e.hands = changing(["1", "2", "3", "4", "5"], seen)
        #expect(await e.act(thing("Continue"), step: "press Continue", pid: -1, how: "").0.english.contains("keeps changing"))
        #expect(seen.pressed == ["Next step"])
    }

    @Test func theAIsPressIsCheckedTheSameWay() async {
        let cloud = Cloud(.init(provider: .claude, model: "claude-opus-5-6", key: "k"))
        for how in ["press", "double", "right"] {
            let a = Agent(cloud), seen = Seen()
            a.confirm = { q in seen.asked.append(q.said.english); return false }
            a.hands = changing(["Pay now"], seen)
            let d = await a.press(thing("Continue"), pid: -1, how: how)
            #expect(seen.asked.count == 1 && seen.asked[0].contains("Pay now") && d.stop && seen.pressed.isEmpty, "\(how)")
        }
    }
}
