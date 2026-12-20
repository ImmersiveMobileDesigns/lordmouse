import Foundation
import Testing
@testable import LordMouseCore

private let folders = ["/Applications", "/Users/me/Applications"]
private let target = "/Applications/LordMouse.app"
private func here(_ path: String? = "/Users/me/Downloads/LordMouse.app", _ version: String = "0.2.0", build: String = "9", randomised: Bool = false, notarized: Bool = false, readOnly: Bool = false, mayWrite: Bool = true) -> Move.Here {
    .init(path: path, version: version, build: build, randomised: randomised, notarized: notarized, readOnly: readOnly, mayWrite: mayWrite)
}
private func there(_ version: String, build: String = "9", ours: Bool = true, running: Bool = false, runsInPlace: Bool = true) -> Move.Copy {
    .init(path: target, version: version, build: build, ours: ours, running: running, runsInPlace: runsInPlace)
}
private func plan(_ h: Move.Here, _ t: Move.Copy? = nil) -> Move.Plan { Move.plan(h, there: t, folders: folders) }

@Test func movingIsOfferedOnlyOutsideApplications() {
    for p in [target, "/Applications/Utilities/LordMouse.app", "/Users/me/Applications/LordMouse.app"] { #expect(plan(here(p)) == .stay, "\(p)") }
    #expect(plan(here()) == .go(trash: true, over: nil))                                        // Downloads: moved
    #expect(plan(here("/Volumes/LordMouse/LordMouse.app", readOnly: true)) == .go(trash: false, over: nil))      // a disk image: copied
    #expect(plan(here("/ApplicationsOld/LordMouse.app")) == .go(trash: true, over: nil))        // only the name looks alike
}

@Test func aNotarizedDownloadTakesOneClick() {
    let dmg = here("/Volumes/LordMouse/LordMouse.app", randomised: true, notarized: true, readOnly: true)
    #expect(plan(dmg) == .go(trash: false, over: nil))                                          // straight from the disk image
    #expect(plan(dmg, there("0.1.0")) == .go(trash: false, over: there("0.1.0")))               // still asks before replacing
    #expect(plan(dmg, there("0.3.0")) == .open(there("0.3.0"), newer: true))                    // and never replaces a newer one
    #expect(plan(here(randomised: true, notarized: true)) == .go(trash: true, over: nil))       // from Downloads
    #expect(plan(here(nil, randomised: true, notarized: true)) == .go(trash: false, over: nil)) // nobody knows where the old one is, so it stays
    // Notarized or not, some things only a person can do.
    #expect(plan(here(randomised: true, notarized: true, mayWrite: false)) == .drag(.notAllowed, quit: false))
    #expect(plan(dmg, there("0.1.0", ours: false)) == .drag(.somethingElse, quit: false))
    #expect(plan(here(target, randomised: true, notarized: true), there("0.2.0", runsInPlace: false)) == .drag(.again, quit: false))
}

@Test func anAppAppleDidNotCheckNeedsADrag() {
    let dmg = here("/Volumes/LordMouse/LordMouse.app", randomised: true, readOnly: true)
    #expect(plan(dmg) == .drag(.randomised, quit: false))
    #expect(plan(here(nil, randomised: true)) == .drag(.randomised, quit: false))               // macOS doesn't say where it came from
    #expect(plan(dmg, there("0.1.0")) == .drag(.randomised, quit: false))                       // Finder asks before replacing
    #expect(plan(dmg, there("0.1.0", running: true)) == .drag(.randomised, quit: true))
    // Copied to Applications by something other than Finder.
    #expect(plan(here(target, randomised: true), there("0.2.0", runsInPlace: false)) == .drag(.again, quit: false))
    #expect(plan(here(target, randomised: true), nil) == .drag(.again, quit: false))            // dragged out, not back in yet
    #expect(plan(here(target, randomised: true), there("0.2.0")) == .open(there("0.2.0"), newer: false))
}

@Test func aNewerCopyIsNeverReplaced() {
    #expect(plan(here(), there("0.1.0")) == .go(trash: true, over: there("0.1.0")))
    #expect(plan(here(), there("0.2.0", build: "8")) == .go(trash: true, over: there("0.2.0", build: "8")))
    #expect(plan(here(), there("0.2.0")) == .open(there("0.2.0"), newer: false))
    #expect(plan(here(), there("0.2.0", build: "10")) == .open(there("0.2.0", build: "10"), newer: true))
    #expect(plan(here(), there("0.10.0", build: "1")) == .open(there("0.10.0", build: "1"), newer: true))
    // Whatever else is true, the newer one is the one to open.
    for h in [here(randomised: true), here(mayWrite: false), here(readOnly: true)] { #expect(plan(h, there("0.3.0")) == .open(there("0.3.0"), newer: true)) }
    // Two with the same version are told apart by their builds.
    #expect(Move.names(there("0.1.0"), here()) == ("0.1.0", "0.2.0"))
    #expect(Move.names(there("0.2.0", build: "8"), here()) == ("0.2.0 (8)", "0.2.0 (9)"))
}

@Test func otherAppsAndLockedFoldersAreLeftToFinder() {
    #expect(plan(here(), there("9.9", ours: false)) == .drag(.somethingElse, quit: false))
    #expect(plan(here(), there("0.1.0", ours: false, running: true)) == .drag(.somethingElse, quit: true))
    #expect(plan(here(mayWrite: false)) == .drag(.notAllowed, quit: false))
    #expect(plan(here(mayWrite: false), there("0.1.0", running: true)) == .drag(.notAllowed, quit: true))
}

@Test func lordMouseGoesOnOnlyAfterADrag() {
    let arrived = Move.Plan.open(there("0.2.0"), newer: false)
    #expect(Move.landed(before: .drag(.randomised, quit: false), now: arrived) == there("0.2.0"))
    #expect(Move.landed(before: .drag(.somethingElse, quit: false), now: arrived) == there("0.2.0"))      // Finder was still copying
    // Finder marks it last, and a copy made some other way never gets that far.
    #expect(Move.landed(before: .drag(.randomised, quit: false), now: .open(there("0.2.0", runsInPlace: false), newer: false)) == nil)
    #expect(Move.landed(before: arrived, now: arrived) == nil)                                             // it was there all along
    #expect(Move.landed(before: .go(trash: true, over: nil), now: arrived) == nil)
    #expect(Move.landed(before: .drag(.randomised, quit: false), now: .drag(.randomised, quit: false)) == nil)
}

@Test func theMarkOnADownloadSaysWhereItRuns() {
    #expect(Move.runsInPlace(mark: nil))
    for m in ["0181;66a00000;Safari;1", "01c1;0;;", "03c1", "0001;0;curl;"] { #expect(Move.runsInPlace(mark: m), "\(m)") }
    for m in ["0081;66a00000;Safari;1", "0083;6b2ac4b1;;2", "00c1;0;Chrome;", "", "odd"] { #expect(!Move.runsInPlace(mark: m), "\(m)") }
}
