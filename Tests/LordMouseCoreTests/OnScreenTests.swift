import CoreGraphics
import Testing
@testable import LordMouseCore

@Suite struct OnScreenTests {
    private let room = CGRect(x: 0, y: 40, width: 1440, height: 835)

    @Test func thePanelStaysWhereItWasPutAndInSight() {
        let seat = CGPoint(x: 500, y: 160)
        #expect(PanelPlace.settled(seat, size: CGSize(width: 440, height: 200), in: room) == seat)
        // Higher than the room above its place: it moves down as far as it must, and back up again once it is short.
        #expect(PanelPlace.settled(seat, size: CGSize(width: 440, height: 780), in: room) == CGPoint(x: 500, y: 95))
        #expect(PanelPlace.settled(seat, size: CGSize(width: 440, height: 300), in: room) == seat)
        // Wider than what is left beside it.
        #expect(PanelPlace.settled(CGPoint(x: 1200, y: 160), size: CGSize(width: 440, height: 200), in: room).x == 1000)
        #expect(PanelPlace.settled(CGPoint(x: -300, y: -20), size: CGSize(width: 440, height: 200), in: room) == CGPoint(x: 0, y: 40))
        // At its highest it fits, on a small screen too.
        for h in [560.0, 835, 1400] {
            let r = CGRect(x: -1440, y: 0, width: 1440, height: h), size = CGSize(width: 680, height: PanelPlace.highest(in: r))
            #expect(r.contains(CGRect(origin: PanelPlace.settled(CGPoint(x: -900, y: 120), size: size, in: r), size: size)))
        }
    }

    @Test func itsScreenIsTheOneItIsOn() {
        let left = CGRect(x: -1920, y: 0, width: 1920, height: 1055)
        #expect(PanelPlace.room(for: CGPoint(x: 5, y: 100), of: [left, room]) == room)
        #expect(PanelPlace.room(for: CGPoint(x: -500, y: 100), of: [left, room]) == left)
        // Put a little over the edge, or on a screen that is gone.
        #expect(PanelPlace.room(for: CGPoint(x: 700, y: -30), of: [left, room]) == room)
        #expect(PanelPlace.room(for: CGPoint(x: 3000, y: 500), of: [left, room]) == room)
        #expect(PanelPlace.room(for: .zero, of: []) == nil)
    }

    @Test func theArrowsLabelIsOnTheScreenAndOffTheTip() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), size = CGSize(width: 110, height: 22)
        for x in stride(from: 0.0, through: 1440, by: 60) { for y in stride(from: 0.0, through: 900, by: 50) {
            let tip = CGPoint(x: x, y: y), r = CGRect(origin: ArrowLabel.place(tip, size: size, screen: screen), size: size)
            #expect(screen.contains(r) && !r.contains(tip), "\(tip) \(r)")
        } }
        // To the lower right, and to the left where the screen ends.
        #expect(ArrowLabel.place(CGPoint(x: 700, y: 400), size: size, screen: screen).x > 700)
        #expect(ArrowLabel.place(CGPoint(x: 1400, y: 400), size: size, screen: screen).x + size.width < 1400)
    }

    @Test func theLabelLeavesTheThingAskedAboutFree() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900), size = CGSize(width: 110, height: 22)
        for thing in [CGRect(x: 600, y: 400, width: 160, height: 34), CGRect(x: 1300, y: 860, width: 120, height: 30), CGRect(x: 20, y: 4, width: 200, height: 40)] {
            let r = CGRect(origin: ArrowLabel.place(CGPoint(x: thing.midX, y: thing.midY), size: size, thing: thing, screen: screen), size: size)
            #expect(!r.intersects(thing) && screen.contains(r), "\(thing) \(r)")
        }
    }

    // MARK: a picked part of the screen

    typealias W = PickedArea.Window
    private let app = W(id: 7, pid: 50, frame: CGRect(x: 100, y: 200, width: 800, height: 600))

    @Test func thePickedPartMovesWithItsWindow() throws {
        let r = CGRect(x: 150, y: 250, width: 40, height: 30), a = try #require(PickedArea(r, in: [app], not: 1))
        #expect(a.pid == 50 && a.now([app]) == r)
        #expect(a.now([W(id: 7, pid: 50, frame: CGRect(x: -1900, y: 210, width: 800, height: 600))]) == CGRect(x: -1850, y: 260, width: 40, height: 30))
        // In the Dock, or closed: as it was.
        #expect(a.now([]) == r && a.now([W(id: 8, pid: 50, frame: .zero)]) == r)
    }
    @Test func aSlipOfTheHandIsNoBox() {
        #expect(PickedArea.meant(CGRect(x: 0, y: 0, width: 20, height: 20)))
        #expect(!PickedArea.meant(CGRect(x: 0, y: 0, width: 3, height: 2)) && !PickedArea.meant(CGRect(x: 0, y: 0, width: 500, height: 3)))
    }
    @Test func aBoxIsTheSameWhicheverWayItIsDragged() {
        let r = CGRect(x: -200, y: -50, width: 500, height: 300)
        for (a, b) in [((-200, -50), (300, 250)), ((300, 250), (-200, -50)), ((300, -50), (-200, 250)), ((-200, 250), (300, -50))] {
            #expect(PickedArea.between(CGPoint(x: a.0, y: a.1), CGPoint(x: b.0, y: b.1)) == r)
        }
    }
    @Test func onlyWhatIsInAnAppsWindowCounts() {
        #expect(PickedArea(CGRect(x: 2000, y: 10, width: 200, height: 200), in: [app], not: 1) == nil)
        #expect(PickedArea(CGRect(x: 200, y: 300, width: 100, height: 100), in: [W(id: 1, pid: 1, frame: app.frame)], not: 1) == nil)      // LordMouse's own
        #expect(PickedArea(CGRect(x: 0, y: 300, width: 400, height: 100), in: [app], not: 1)?.rect == CGRect(x: 100, y: 300, width: 300, height: 100))
        // The one in front, when two are there.
        #expect(PickedArea(CGRect(x: 200, y: 300, width: 100, height: 100), in: [W(id: 9, pid: 60, frame: app.frame), app], not: 1)?.pid == 60)
    }

    @Test func nothingPointsAtAWindowThatIsInTheWay() {
        typealias D = Drawing.Window
        let mail = D(pid: 5, frame: CGRect(x: 0, y: 0, width: 800, height: 600)), over = CGRect(x: 50, y: 50, width: 300, height: 300), r = CGRect(x: 100, y: 100, width: 80, height: 24)
        func covered(_ w: [D]) -> Bool { Drawing.isCovered(r, 5, by: w) }
        #expect(!covered([mail]) && !covered([]))
        #expect(covered([D(pid: 7, frame: over), mail]) && !covered([mail, D(pid: 7, frame: over)]))
        #expect(!covered([D(pid: 7, frame: over, layer: 25), mail]) && !covered([D(pid: 7, frame: over, alpha: 0), mail]))      // LordMouse's own bar, and what can't be seen
        #expect(!covered([D(pid: 5, frame: over), mail]))                      // the app's own dialog
        #expect(covered([D(pid: 7, frame: over)]))                             // in the Dock, or on another desktop
        #expect(!covered([D(pid: 7, frame: CGRect(x: 400, y: 400, width: 100, height: 100)), mail]))
    }

    @Test func aDoubleClickGoesOnOnlyOnce() {
        var c = SecondClick()
        #expect(c.goesOn(at: 10) && !c.goesOn(at: 10.2) && !c.goesOn(at: 10.39) && c.goesOn(at: 10.5) && !c.goesOn(at: 10.6))
    }

    @Test func howItEndedInWords() {
        #expect(Ending([.worked("Pressed Save")]) == .done && Ending([]) == .done && Ending([.answer("42")]) == .done)
        #expect(Ending([.answer("Which one?")], waiting: true) == .asked)
        #expect(Ending([.worked("Pressed Save"), .stopped]) == .stopped && Ending([.failed("Cancelled. Nothing was clicked.")]) == .stopped)
        #expect(Ending([.worked("Pressed Save"), .failed("I can't find Send.")]) == .failed)
        #expect(Ending([.nothingChanged("I pressed Save, but I didn't see anything change.")]) == .unsure)
        #expect(Ending([.here("Save")]) == .done)
        #expect(Set([Ending.asked, .stopped, .failed, .unsure, .done].map(\.words)).count == 5)
    }
}

/// What was asked of the panel, for the test below.
private final class Moves: @unchecked Sendable { var all: [Bool] = [] }
@Test func itsOwnPanelMakesRoomOnlyWhereItLies() async {
    // A spot that is on no screen, so no other test is about it.
    let spot = CGPoint(x: -54321, y: -12345), moves = Moves(), was = (Hands.ownPanelAt, Hands.aside)
    defer { (Hands.ownPanelAt, Hands.aside) = was }
    Hands.ownPanelAt = { $0 == spot }; Hands.aside = { moves.all.append($0) }
    let during = await Hands.clear(at: spot) { moves.all }
    #expect(during == [true] && moves.all == [true, false])
    let beside = await Hands.clear(at: .zero) { moves.all.count }
    #expect(beside == 2 && moves.all.count == 2)
    // It comes back as well when that goes wrong.
    struct Wrong: Error {}
    _ = try? await Hands.clear(at: spot) { () async throws -> Void in throw Wrong() }
    #expect(moves.all == [true, false, true, false])
}

@Test func aClickNeverGoesToTheWindowInTheWay() {
    let p = CGPoint(x: 50, y: 50), f = CGRect(x: 0, y: 0, width: 100, height: 100)
    func covers(_ all: [Drawing.Window]) -> Bool { Hands.covers(p, 1, all) { $0 != 9 } }
    #expect(covers([.init(pid: 2, frame: f), .init(pid: 1, frame: f)]) && covers([.init(pid: 2, frame: f)]))
    #expect(!covers([.init(pid: 1, frame: f), .init(pid: 2, frame: f)]) && !covers([]))
    // Beside the spot, see-through, floating over everything, or a helper of the app itself.
    #expect(!covers([.init(pid: 2, frame: f.offsetBy(dx: 90, dy: 0)), .init(pid: 1, frame: f)]) && !covers([.init(pid: 2, frame: f, alpha: 0), .init(pid: 1, frame: f)]))
    #expect(!covers([.init(pid: 2, frame: f, layer: 25), .init(pid: 1, frame: f)]) && !covers([.init(pid: 9, frame: f), .init(pid: 1, frame: f)]))
    // Its own menu lies over the other app.
    #expect(!covers([.init(pid: 1, frame: f, layer: 101), .init(pid: 2, frame: f)]))
}
