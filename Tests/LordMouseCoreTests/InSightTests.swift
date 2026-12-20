import CoreGraphics
import Foundation
import Testing
@testable import LordMouseCore

/// "It's open" is only said when the person can see it.
@Suite struct OpenAndInSight {
    typealias P = Pretend
    final class App: @unchecked Sendable { var now: InSight.Now, brought = 0, comesUp = true; init(_ n: InSight.Now) { now = n } }

    /// The AI says at once that it is open, and says so again if it is asked. `goal`: about the app the task is in, pid -1.
    private func say(_ goal: String, _ app: App, front: pid_t? = nil, set: (P) -> Void = { _ in }) async -> (P, Outcome?) {
        let p = P { _ in P.reply(P.finish("It’s open.")) }
        p.agent.sight = InSight(now: { _ in app.now }, bring: { _ in app.brought += 1; if app.comesUp { app.now = .seen } }, front: { front }, running: { _ in -1 }, patience: 0.05)
        set(p)
        return (p, await p.run(goal).last)
    }

    @Test func whatIsOutOfSightIsBroughtUpFirst() async {
        for now in [InSight.Now.minimized, .behind, .noWindow] {
            let app = App(now), (p, out) = await say("open the shop", app)
            #expect(app.brought == 1 && p.sent.count == 1 && out == .worked("It’s open."))
        }
        // In view already, or nothing known: it is believed, and nothing is touched.
        for now in [InSight.Now.seen, .unknown] { let app = App(now); #expect(await say("open the shop", app).1 == .worked("It’s open.") && app.brought == 0) }
    }

    @Test func whatStaysOutOfSightIsSentBackOnceAndThenSaid() async {
        let app = App(.minimized); app.comesUp = false
        let (p, out) = await say("open the shop", app)
        #expect(p.sent.count == 2 && p.told(1).contains("minimized in the Dock") && p.told(1).contains("hasn't seen that message"))
        #expect(out?.english.contains("isn’t on your screen") == true && out?.ok != true)
        // With more asked for than opening, what came of the rest isn't lost.
        #expect(await say("open the shop, then press Save", app).1 == .worked("It’s open."))
    }

    @Test func nothingIsTakenFromThePersonForIt() async {
        // They went to another app meanwhile, it is only being shown, it wasn't about opening anything, or that app is off limits.
        let app = App(.minimized)
        #expect(await say("open the shop", app, front: 4242).1 == .worked("It’s open."))
        _ = await say("open the shop", app) { $0.agent.dryRun = true }
        _ = await say("save the map", app)
        _ = await say("open the shop", app) { p in p.agent.offLimits = { _ in Said("Off limits.") } }
        #expect(app.brought == 0)
    }

    @Test func whatIsCoveredIsNotSeen() {
        typealias W = Drawing.Window
        let shop = W(pid: 7, frame: CGRect(x: 100, y: 100, width: 800, height: 600))
        #expect(InSight.seen(7, [shop]) && !InSight.seen(8, [shop]))
        #expect(!InSight.seen(7, [W(pid: 8, frame: CGRect(x: 0, y: 0, width: 1500, height: 900)), shop]))
        // Half of it still shows, a clear layer and LordMouse's own bar hide nothing, and one window over another of the same app is still that app.
        #expect(InSight.seen(7, [W(pid: 8, frame: CGRect(x: 0, y: 0, width: 500, height: 900)), shop]))
        #expect(InSight.seen(7, [W(pid: 8, frame: CGRect(x: 0, y: 0, width: 1500, height: 900), alpha: 0), W(pid: 9, frame: CGRect(x: 0, y: 0, width: 1500, height: 900), layer: 25), shop]))
        #expect(InSight.seen(7, [W(pid: 7, frame: CGRect(x: 0, y: 0, width: 1500, height: 900)), shop]))
        // Two that leave a sliver between them.
        #expect(!InSight.seen(7, [W(pid: 8, frame: CGRect(x: 0, y: 0, width: 480, height: 900)), W(pid: 9, frame: CGRect(x: 520, y: 0, width: 900, height: 900)), shop]))
        #expect(Language.toOpen("open Notes, then press New Note") == ["Notes"] && Language.toOpen("save the map").isEmpty)
    }
}

extension PolicyTests {
    @Test func anEmailIsOnlySentAfterAYes() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        let form = [Control(role: "Button", label: "Send"), Control(role: "Button", label: Screen.noName + " by Subject"), Control(role: "Button", label: "Bold")]
        for (how, asks) in [(("press", ["id": 1]) as Pretend.Call, true), (("keys", ["keys": "shift+cmd+d"]), true), (("keys", ["keys": "cmd+return"]), true), (("keys", ["keys": "return"]), true), (("press", ["id": 2]), true), (("press", ["id": 3]), false), (("keys", ["keys": "cmd+b"]), false)] {
            for drafted in [true, false] {
                // At "Never, except paying…" a draft of LordMouse's own still asks.
                Preferences.ask = .never
                let p = Pretend([form]) { n in n == 0 ? Pretend.reply(("email", ["to": "sam@example.com", "subject": "Hi", "body": "On my way"])) : n == 1 ? Pretend.reply(how) : Pretend.reply(Pretend.finish("Sent.")) }
                var links: [URL] = []
                p.yes = false
                p.agent.drafts = { u in links.append(u); return drafted ? -1 : nil }
                _ = await p.run("send an email to sam@example.com saying on my way")
                #expect(links.map(\.scheme) == ["mailto"])
                #expect(p.questions.count == (drafted && asks ? 1 : 0), "\(how) \(drafted)")
                if drafted { #expect(p.told(1).contains("It isn't sent") && p.pressed.isEmpty == asks) }
            }
        }
    }
}

@Test func aPictureAloneCanBeTheFile() {
    #expect(Attach.grew([2, 40], [3, 12]) && Attach.grew([2, 40], [2, 41]) && !Attach.grew([2, 40], [2, 38]))
    let grew = Attach.report("harbor-lights.heic", [], read: true, grew: true)
    #expect(!grew.failed && grew.told.contains("without words") && grew.told.contains("Check in the next look"))
    // A page that took nothing is never called attached, and one that couldn't be read proves nothing either way.
    #expect(Attach.report("harbor-lights.heic", [], read: true).failed && !Attach.report("harbor-lights.heic", [], read: false, grew: true).told.contains("without words"))
    let no = Attach.report("harbor-lights.heic", ["Unable to upload harbor-lights.heic"], read: true, grew: true)
    #expect(no.screen == "Unable to upload harbor-lights.heic" && no.told.contains("it isn't attached"))
    let before: Set = ["Ask the Studio", "12:04", "Add files and more", "IMG_7001.png"]
    #expect(Attach.news(before, ["Ask the Studio", "12:05", "Add files and more", "IMG_7001.png", "IMG_7002.png", "Remove file 2", "Remove file 2"], "IMG_7002") == ["IMG_7002.png", "Remove file 2"])
    #expect(Attach.names("Remove file 1: harbor-lights.heic", "harbor-lights") && Attach.names("harbor-lights", "harbor-lights.heic") && !Attach.names("What shall we make?", "harbor-lights"))
}
