import Foundation
import Testing
@testable import LordMouseCore

private func seen(_ change: (inout PressTest.Seen) -> Void) -> PressTest.Seen {
    var s = PressTest.Seen()
    (s.trusted, s.opened, s.blocked, s.readable, s.button) = (true, true, false, true, true)
    s.press = .worked("Pressed 7"); s.before = "0"; s.after = "7"
    change(&s)
    return s
}

@Test func aTickNeedsAPressThatReallyWorked() {
    func verdict(_ change: (inout PressTest.Seen) -> Void) -> PressTest.Result? { PressTest.verdict(seen(change), picksApps: true) }
    #expect(verdict { _ in } == .worked)
    #expect(verdict { $0.press = nil } == nil)                                   // not pressed yet
    #expect(verdict { $0.press = .nothingChanged("") } == .unchanged)
    #expect(verdict { $0.press = .failed("") } == .broken)
    #expect(verdict { $0.press = .answer("7") } == .broken)
    // Something changed, but Calculator shows no new 7: that proves nothing.
    #expect(verdict { $0.after = "0" } == .unchanged)
    #expect(verdict { $0.after = "8" } == .unchanged)
    #expect(verdict { $0.before = "7"; $0.after = "7" } == .unchanged)
    // A number that was already there, a new one after a result, and other digits.
    #expect(verdict { $0.before = "77"; $0.after = "777" } == .worked)
    #expect(verdict { $0.before = "777"; $0.after = "7" } == .worked)
    #expect(verdict { $0.before = "०"; $0.after = "७" } == .worked)
}

@Test func eachFailureIsToldApart() {
    func verdict(picksApps: Bool = true, _ change: (inout PressTest.Seen) -> Void) -> PressTest.Result? { PressTest.verdict(seen(change), picksApps: picksApps) }
    #expect(verdict { $0.trusted = false } == .notAllowed)
    #expect(verdict { $0.refusal = "LordMouse stays out of Calculator." } == .refused("LordMouse stays out of Calculator."))
    #expect(verdict { $0.opened = false } == .wouldntOpen)
    // Kept out of Calculator: not picked where people pick apps. Before macOS 27.3 there is nothing to pick, so the permission is broken.
    #expect(verdict { $0.blocked = true } == .notPicked)
    #expect(verdict(picksApps: false) { $0.blocked = true } == .broken)
    #expect(verdict { $0.readable = false; $0.button = false } == .broken)
    #expect(verdict { $0.button = false } == .noButton)
    // The first thing that went wrong counts, whatever was seen after it.
    #expect(verdict { $0.trusted = false; $0.opened = false; $0.blocked = true } == .notAllowed)
    #expect(PressTest.verdict(.init(), picksApps: true) == nil)
}

@Test func aPressThatChangesNothingTwiceIsBroken() {
    #expect(PressTest.next(after: nil, .unchanged) == .unchanged)
    #expect(PressTest.next(after: .notPicked, .unchanged) == .unchanged)
    #expect(PressTest.next(after: .unchanged, .unchanged) == .broken)
    #expect(PressTest.next(after: .unchanged, .worked) == .worked)
}

@Test func theSevenButtonIsFoundInAnyLanguage() {
    func b(_ label: String, role: String = "Button") -> Control { Control(role: role, label: label) }
    func find(_ c: [Control], ids: [String: String] = [:]) -> String? { PressTest.seven(in: c) { ids[$0.label] ?? "" }?.label }
    #expect(find([b("6"), b("7"), b("8")]) == "7")
    #expect(find([b("six"), b("seven")]) == "seven")
    #expect(find([b("sechs"), b("sieben")], ids: ["sieben": "Seven", "sechs": "Six"]) == "sieben")
    // An old sum in the history list isn't the button.
    #expect(find([b("7", role: "Row"), b("7 #2")], ids: ["7 #2": "Seven"]) == "7 #2")
    #expect(find([b("Convert"), b("77")]) == nil)
    // Whatever it's called, the request names it exactly, so no AI is asked.
    for n in ["7", "seven", "sieben", "7 #2"] { #expect(Language.exact("press " + n, in: [b("6"), b(n)])?.label == n, "\(n)") }
}

@Test func setupWaitsForWhatIsMissing() {
    // What macOS and Calculator say each second, and whether Setup can go on after it.
    func over(_ need: PermissionWait.Need, _ looks: [(trusted: Bool, calculator: Bool)]) -> [Bool] {
        var w = PermissionWait(need)
        return looks.map { w.isOver(trusted: $0.trusted, calculator: $0.calculator) }
    }
    #expect(over(.permission, [(false, false), (true, false)]) == [false, true])
    #expect(over(.calculator, [(true, false), (true, true)]) == [false, true])
    // Taken off the list and put back: still saying yes isn't enough.
    #expect(over(.again, [(true, true), (true, true), (false, false), (true, false)]) == [false, false, false, true])
    #expect(over(.calculator, [(true, false), (false, false), (true, false)]) == [false, false, true])
    let t = Date(), w = PermissionWait(.permission, since: t)
    #expect(!w.needsHelp(at: t.addingTimeInterval(44)) && w.needsHelp(at: t.addingTimeInterval(45)))
}

@Test func setupStandsBesideTheOtherApp() {
    let big = CGRect(x: 0, y: 0, width: 1920, height: 1050), small = CGRect(x: 0, y: 0, width: 1440, height: 870)
    let setup = CGRect(x: 430, y: 150, width: 580, height: 660)
    func put(_ other: CGRect, _ screen: CGRect, spare: CGFloat = 0, keep: SetupPlace.Side = .right) -> CGRect {
        CGRect(origin: SetupPlace.beside(other, window: setup, screen: screen, spare: spare, keep: keep), size: setup.size)
    }
    // It covers nothing, so it stays.
    #expect(put(CGRect(x: 1100, y: 200, width: 230, height: 400), big) == setup)
    for other in [CGRect(x: 600, y: 200, width: 740, height: 700), CGRect(x: 1000, y: 200, width: 740, height: 700), CGRect(x: 500, y: 700, width: 230, height: 400)] {
        let r = put(other, big)
        #expect(!r.intersects(other) && big.contains(r), "\(other)")
    }
    // System Settings in the middle of a small screen leaves no room: only its sidebar is covered, whichever side matters.
    let middle = CGRect(x: 350, y: 100, width: 740, height: 700)
    for side in [SetupPlace.Side.left, .right] {
        let r = put(middle, small, spare: SetupPlace.sidebar, keep: side)
        #expect(r.maxX <= middle.minX + SetupPlace.sidebar && small.contains(r))
    }
    // Further to the left more than the sidebar would go, so the side with the button they need stays in view.
    let aside = CGRect(x: 280, y: 100, width: 740, height: 625)
    #expect(put(aside, small, spare: SetupPlace.sidebar, keep: .left).minX > aside.minX + SetupPlace.sidebar + 60)      // + and −
    #expect(put(aside, small, spare: SetupPlace.sidebar, keep: .right).maxX < aside.maxX - 100)                         // the switches
    #expect(SetupPlace.side(for: .permission, picksApps: true) == .left && SetupPlace.side(for: .permission, picksApps: false) == .right)
    #expect(SetupPlace.side(for: .again, picksApps: false) == .left && SetupPlace.side(for: .calculator, picksApps: true) == .right)
}

@Test func theScreenGoesBackToTheirOwnApp() {
    let finder = (pid: pid_t(1), id: "com.apple.finder"), settings = (pid: pid_t(2), id: SetupPlace.systemSettings)
    let calculator = (pid: pid_t(3), id: PressTest.calculator), safari = (pid: pid_t(4), id: "com.apple.Safari")
    #expect(SetupPlace.handBack([finder, calculator, settings]) == 1)
    #expect(SetupPlace.handBack([finder, calculator, safari, settings]) == 4)
    #expect(SetupPlace.handBack([calculator, settings]) == 3)      // they came from Calculator
    #expect(SetupPlace.handBack([settings]) == nil && SetupPlace.handBack([]) == nil)
}
