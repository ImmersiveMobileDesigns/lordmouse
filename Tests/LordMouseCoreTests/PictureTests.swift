import AppKit
import Testing
@testable import LordMouseCore

/// What goes in a picture, and what never does. None of these looks at the real screen.
@Suite(.serialized) struct PictureTests {
    typealias P = Eyes.Placed
    let win = CGRect(x: 100, y: 100, width: 800, height: 600), display = CGRect(x: 0, y: 0, width: 1440, height: 900)
    func placed(_ id: CGWindowID, _ r: CGRect, pid: pid_t = 7, layer: Int = 0) -> P { .init(id: id, pid: pid, layer: layer, frame: r) }

    @Test func whatIsOpenOnTopOfAWindowIsInThePicture() {
        let menu = placed(2, CGRect(x: 850, y: 300, width: 200, height: 400), layer: Eyes.menuLayer), popover = placed(3, CGRect(x: 300, y: 80, width: 200, height: 100))
        let other = placed(4, CGRect(x: 200, y: 200, width: 100, height: 100), pid: 8), second = placed(5, CGRect(x: 150, y: 150, width: 800, height: 600))
        let behind = placed(6, CGRect(x: 120, y: 120, width: 300, height: 300)), beside = placed(7, CGRect(x: 1000, y: 0, width: 100, height: 60))
        let clear = placed(8, display)
        let all = [clear, menu, popover, other, second, beside, placed(1, win), behind]
        #expect(Eyes.onTop(of: 1, all, documents: [second.frame]).map(\.id) == [2, 3], "not another app's, not its other window, not what is behind, beside or see-through")
        #expect(Eyes.onTop(of: 99, all, documents: []).isEmpty)
    }

    @Test func thePictureReachesAsFarAsTheMenuDoes() {
        let menu = CGRect(x: 850, y: 300, width: 200, height: 400)
        #expect(Eyes.together(win, [menu], display: display) == CGRect(x: 100, y: 100, width: 950, height: 600))
        #expect(Eyes.together(win, [], display: display) == nil, "nothing on top: the window by itself, as before")
        // Cut off at the edge of the display, and not tried for a window on two of them.
        #expect(Eyes.together(win, [CGRect(x: 850, y: 300, width: 900, height: 100)], display: display)?.maxX == 1440)
        #expect(Eyes.together(CGRect(x: 1300, y: 100, width: 800, height: 600), [menu], display: display) == nil)
        // On a second display, left of and above the first.
        let left = CGRect(x: -1920, y: -200, width: 1920, height: 1080), its = CGRect(x: -1800, y: -100, width: 600, height: 400)
        let both = Eyes.together(its, [CGRect(x: -1250, y: 200, width: 200, height: 300)], display: left)
        #expect(both == CGRect(x: -1800, y: -100, width: 750, height: 600))
        // A click in the picture lands on the thing in it, wherever the picture begins.
        let shot = Eyes.Shot(jpeg: Data(), pixels: CGSize(width: 1500, height: 1200), frame: both!)
        #expect(shot.screenPoint(x: 1300, y: 900) == CGPoint(x: -1150, y: 350) && shot.inPicture(CGRect(x: -1160, y: 340, width: 20, height: 20)) == CGPoint(x: 1300, y: 900))
        #expect(shot.box(its) == CGRect(x: 0, y: 0, width: 1200, height: 800) && shot.box(display) == nil)
    }

    /// Off limits and password apps are never in a picture of the whole screen, and neither is LordMouse.
    @Test func whatMayBeInAPictureOfTheWholeScreen() {
        let was = (Preferences.onlyListed, Preferences.allowedApps, Preferences.blockedApps)
        defer { (Preferences.onlyListed, Preferences.allowedApps, Preferences.blockedApps) = was }
        Preferences.onlyListed = false; Preferences.blockedApps = ["com.example.diary"]
        #expect(Eyes.mayShow("com.apple.Notes", pid: 1) && Eyes.mayShow(nil, pid: 1))
        #expect(!Eyes.mayShow("com.example.diary", pid: 1) && !Eyes.mayShow("app.lordmouse.mac", pid: 1) && !Eyes.mayShow("com.apple.Notes", pid: getpid()))
        #expect(!Eyes.mayShow("com.apple.Passwords", pid: 1), "also when it was taken off the list")
        Preferences.onlyListed = true; Preferences.allowedApps = ["com.apple.Notes", "com.apple.Passwords"]
        #expect(Eyes.mayShow("com.apple.Notes", pid: 1) && !Eyes.mayShow("com.apple.mail", pid: 1) && !Eyes.mayShow(nil, pid: 1) && !Eyes.mayShow("com.apple.Passwords", pid: 1))
    }

    @Test func readingWordsGoesAlongWithSeeingUntilItIsSetByItself() {
        let d = UserDefaults.standard, was = (Preferences.sees, d.object(forKey: "sight.reads"))
        defer { Preferences.sees = was.0; d.set(was.1, forKey: "sight.reads") }
        d.removeObject(forKey: "sight.reads")
        Preferences.sees = false; #expect(!Preferences.readsWords)
        Preferences.sees = true; #expect(Preferences.readsWords)
        Preferences.readsWords = false; #expect(!Preferences.readsWords)
        Preferences.sees = false; Preferences.readsWords = true; #expect(Preferences.readsWords && !Preferences.sees)
    }

    // MARK: off limits

    func call(_ name: String, _ input: [String: Any]) -> Cloud.Call { .init(id: "1", name: name, input: input) }
    func agent() -> Agent {
        let a = Agent(Cloud(.init(provider: .claude, model: "m", key: "k")))
        a.controls = [1: Control(role: "Button", label: "Pay", frame: CGRect(x: 10, y: 10, width: 40, height: 20)), 2: Control(role: "Button", label: "Save", frame: CGRect(x: 90, y: 10, width: 40, height: 20))]
        a.sees = true; a.shot = .init(jpeg: Data(), pixels: CGSize(width: 200, height: 200), frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        return a
    }

    @Test func nothingIsDoneInAPartOfAPageThatIsOffLimits() {
        let a = agent(), part = CGRect(x: 0, y: 0, width: 60, height: 60)
        a.anyBlocked = { true }
        a.blockedPart = { c, p, _ in p.map(part.contains) ?? c.map { part.intersects($0.frame) } ?? true }
        for c in [call("press", ["id": 1]), call("type", ["id": 1, "text": "4111"]), call("click", ["x": 20, "y": 20, "what": "Pay"]), call("hover", ["x": 20, "y": 20]),
                  call("drag", ["from": 2, "to": 1]), call("drag", ["from": 2, "to_x": 20, "to_y": 20]), call("click", ["x": 100, "y": 20, "to_x": 20, "to_y": 20])] {
            #expect(a.inBlockedPart(c, -1)?.text == Agent.offLimitsHere.text, "\(c.name)")
        }
        for c in [call("press", ["id": 2]), call("type", ["id": 2, "text": "hi"]), call("click", ["x": 100, "y": 20]), call("open", ["what": "Notes"]), call("finish", [:])] { #expect(a.inBlockedPart(c, -1) == nil, "\(c.name)") }
        // The keyboard is in it: only out of it again.
        for c in [call("keys", ["keys": "cmd+a"]), call("copy", [:]), call("type", ["text": "4111"]), call("paste", ["text": "4111"])] { #expect(a.inBlockedPart(c, -1)?.text == Agent.cursorOffLimits.text, "\(c.name)") }
        for k in ["tab", "shift+tab", "escape"] { #expect(a.inBlockedPart(call("keys", ["keys": k]), -1) == nil, "\(k)") }
        // Nobody walks through a page for it while no website is blocked.
        a.anyBlocked = { false }; a.blockedPart = { _, _, _ in Issue.record("looked"); return true }
        #expect(a.inBlockedPart(call("press", ["id": 1]), -1) == nil)
    }
    @Test func aLongPageInASmallFrameIsOnlyWhereItShows() {
        let frame = CGRect(x: 100, y: 100, width: 300, height: 200)
        #expect(Screen.shown(CGRect(x: 100, y: 100, width: 300, height: 5000), in: frame) == frame)
        #expect(Screen.shown(CGRect(x: 100, y: 900, width: 300, height: 50), in: frame) == CGRect(x: 100, y: 900, width: 300, height: 50))
    }

    /// The person turned to something off limits while the window was being read: nothing of it goes out.
    @Test func whatTurnsOffLimitsWhileItIsReadIsNotSent() async {
        let a = agent(); a.sees = false
        var asked = 0
        a.offLimits = { _ in asked += 1; return asked > 1 ? Said("LordMouse stays out of Bank.") : nil }
        a.read = { _ in var v = Screen.View(); v.controls = [Control(role: "Text", label: "Balance 12,345", frame: CGRect(x: 0, y: 0, width: 50, height: 20))]; return v }
        let (text, pictures) = await a.look(-1)
        #expect(asked == 2 && !text.contains("Balance") && text.contains("Off limits") && pictures.isEmpty && a.controls.keys.allSatisfy { $0 >= 1000 })
    }

    // MARK: a picked part

    @Test func aPickedPartIsReadOnceAsItWasAndThenAsItIs() async {
        var area = Area(CGRect(x: 0, y: 0, width: 100, height: 100), in: -1, window: nil, frame: .zero)
        area.first = .init { "Flight 12 leaves at 9" }
        let e = Engine()
        e.region = area.rect; e.area = area; e.wordsIn = { _, _, _ in "Flight 12 has left" }
        #expect(await e.inPicked("translate this", -1) == .answer("The words in that area:\n\("Flight 12 leaves at 9")"))
        #expect(await e.inPicked("translate this", -1) == .answer("The words in that area:\n\("Flight 12 has left")"))
        e.region = nil; e.area = nil
        #expect(await e.inPicked("translate this", -1) == nil)
    }
}
