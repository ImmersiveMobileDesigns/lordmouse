import CoreGraphics
import Foundation
import Testing
@testable import LordMouseCore

/// Working behind the person's other windows. Nothing here comes to the front: the world is a made-up one.
extension PolicyTests {
    /// A Mac with two apps, 1 the person's and 2 the one that is worked in.
    private final class Desk: @unchecked Sendable {
        private let lock = NSLock()
        private var _front: pid_t = 1, _brought: [pid_t] = [], _asked: [Engine.Question] = [], _idle = 5.0, _yes = true, _menu = false
        private func at<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
        var front: pid_t { get { at { _front } } set { at { _front = newValue } } }
        var idle: Double { get { at { _idle } } set { at { _idle = newValue } } }
        var yes: Bool { get { at { _yes } } set { at { _yes = newValue } } }
        var menu: Bool { get { at { _menu } } set { at { _menu = newValue } } }
        var brought: [pid_t] { at { _brought } }
        var asked: [Engine.Question] { at { _asked } }
        func bring(_ p: pid_t) { at { _front = p; _brought.append(p) } }
        func ask(_ q: Engine.Question) -> Bool { at { _asked.append(q); return _yes } }
        var world: Behind.World {
            .init(front: { self.front }, bring: { self.bring($0) }, insist: { self.bring($0) }, idle: { self.idle }, menuOpen: { _ in self.menu }, name: { "App \($0)" }, patience: 0.3, still: 0.8)
        }
    }
    private func at(_ desk: Desk, behind: Bool = true, guide: Bool = false, _ body: () async -> Void) async {
        let was = Behind.world, asks = Behind.asks
        Behind.world = desk.world; Behind.asks = { desk.ask($0) }
        defer { Behind.end(); Behind.world = was; Behind.asks = asks }
        var run = Run(); run.behind = behind; run.guide = guide
        await Run.$current.withValue(run) { await body() }
    }
    private func step(_ front: @escaping () -> Void = {}) async -> Outcome { await Behind.inFront(2, Said("Drag Cat")) { front(); return .worked("Dragged Cat") } }

    @Test func offUntilThePersonTurnsItOn() async {
        let was = UserDefaults.standard.object(forKey: "behind"); defer { UserDefaults.standard.set(was, forKey: "behind") }
        UserDefaults.standard.removeObject(forKey: "behind")
        #expect(!Preferences.behind && !Run().behind && !Run.own().behind && !Behind.on)
        #expect(Behind.counts() && Behind.counts(under: 77), "every click and key counts, as before")
        // Without it a step brings its app forward and leaves it there, and nobody is asked.
        let desk = Desk()
        await at(desk, behind: false) {
            #expect(await step().ok)
            #expect(desk.brought == [2] && desk.asked.isEmpty && desk.front == 2)
        }
        // Showing how something is done is always done in front.
        await at(desk, guide: true) { #expect(!Behind.on) }
    }

    @Test func asksBeforeAnAppComesToTheFrontAndGivesTheFrontBack() async {
        let desk = Desk()
        await at(desk) {
            var during: pid_t = 0
            #expect(await step { during = desk.front }.ok)
            #expect(during == 2 && desk.front == 1 && desk.brought == [2, 1])
            #expect(desk.asked.count == 1 && desk.asked[0].said.english == "Bring App 2 to the front for this step: Drag Cat" && !desk.asked[0].risky)
        }
    }

    @Test func noLeavesItBehindAndEndsTheTask() async {
        let desk = Desk(); desk.yes = false
        await at(desk) {
            var did = false
            let o = await step { did = true }
            #expect(!did && !o.ok && desk.brought.isEmpty && desk.front == 1)
            #expect(Behind.declined() && !Behind.declined(), "said once")
        }
        // Nobody there to ask: no.
        await at(desk) { Behind.asks = nil; #expect(!(await step().ok) && desk.brought.isEmpty) }
    }

    @Test func waitsForStillHands() async {
        let desk = Desk(); desk.idle = 0.1
        await at(desk) {
            #expect(!(await step().ok) && desk.brought.isEmpty, "they went on typing")
            Task { try? await Task.sleep(for: .milliseconds(80)); desk.idle = 2 }
            #expect(await step().ok)
        }
    }

    @Test func theFrontIsNotTakenFromWhatThePersonTurnedTo() async {
        let desk = Desk()
        await at(desk) {
            #expect(await step { desk.front = 3 }.ok)
            #expect(desk.front == 3 && desk.brought == [2])
        }
    }

    @Test func anAppThatIsInFrontAlreadyNeedsNoQuestion() async {
        let desk = Desk(); desk.front = 2
        await at(desk) { #expect(await step().ok && desk.asked.isEmpty && desk.brought.isEmpty) }
    }

    @Test func aMenuStaysOpenForTheNextStep() async {
        let desk = Desk(); desk.menu = true
        await at(desk) {
            let first = Behind.before(2)
            #expect(await step().ok)
            Behind.after(first, 2)
            #expect(desk.front == 2, "the menu would close")
            let next = Behind.before(2)
            Behind.after(next, 2)
            #expect(desk.front == 1)
        }
        // And if the task ends there, the front goes back too.
        await at(desk) { #expect(await step().ok && desk.front == 2); Behind.end(); #expect(desk.front == 1) }
    }

    @Test func anAppThatComesUpByItselfGoesBack() async {
        let desk = Desk()
        await at(desk) {
            let m = Behind.before(2); desk.front = 2; Behind.after(m, 2)
            #expect(desk.front == 1)
            // The person clicked just now, so that was them.
            let n = Behind.before(2); desk.front = 2; desk.idle = 0; Behind.after(n, 2)
            #expect(desk.front == 2)
        }
    }

    @Test func usingAnotherAppPausesNothing() async {
        let desk = Desk()
        await at(desk) {
            Behind.aim(2)
            #expect(!Behind.counts() && !Behind.counts(under: 1))
            desk.front = 2
            #expect(Behind.counts() && Behind.counts(under: 2) && !Behind.counts(under: 1))
            desk.front = 1; desk.menu = true
            #expect(await step().ok && Behind.counts(under: 1), "while the app has the front for a step, any click counts")
        }
        #expect(Behind.counts())
    }

    @Test func whatIsAskedForToBeSeenComesToTheFront() {
        let was = UserDefaults.standard.object(forKey: "behind"); defer { UserDefaults.standard.set(was, forKey: "behind"); _ = Behind.plan("press Save") }
        Preferences.behind = true
        for r in ["open Notes", "switch window", "next tab"] { #expect(!Behind.plan(r).behind, "\(r)") }
        for r in ["press Save", "open Notes and type hello", "in the background, open Notes"] { #expect(Behind.plan(r).behind, "\(r)") }
        Preferences.behind = false
        #expect(!Behind.plan("press Save").behind)
        // An answer to its question belongs to the same task, and the next request doesn't.
        #expect(Behind.plan("in the background, add a row").behind && Behind.plan("Friday", goesOn: true).behind && !Behind.plan("press Save").behind)
    }
}

struct BehindWordsTests {
    @Test func askedForOnlyAtTheStartOfARequest() {
        for (said, rest) in [("In the background, press Save", "press Save"), ("in the background open Notepad then type hello", "open Notepad then type hello"), ("Please in the background: export as pdf", "export as pdf"),
            ("While I keep working, add a row for Friday", "add a row for Friday"), ("behind my other windows, scroll down", "scroll down"),
            ("Im Hintergrund, drück Speichern", "drück Speichern"), ("En segundo plano, pulsa Guardar", "pulsa Guardar"), ("En arrière-plan, appuie sur Enregistrer", "appuie sur Enregistrer"),
            ("In background, premi Salva", "premi Salva"), ("Op de achtergrond, druk op Opslaan", "druk op Opslaan"), ("Em segundo plano, clique em Salvar", "clique em Salvar"),
            ("बैकग्राउंड में, सहेजें दबाओ", "सहेजें दबाओ"), ("バックグラウンドで保存を押して", "保存を押して"), ("백그라운드에서 저장 눌러", "저장 눌러"), ("在后台按保存", "按保存")] {
            let a = Behind.asked(said)
            #expect(a.request == rest && a.asked, "\(said)")
        }
        for no in ["put the picture in the background", "press Save in the background", "in the background of the slide, put a photo", "in the background colour box, choose blue", "type in the background, it rained",
            "Im Hintergrund ein Bild einfügen", "send the picture to the back", "what is in the background?", "In the background,", "while I was away, who called?", "press Save"] {
            let a = Behind.asked(no)
            #expect(a.request == no && !a.asked, "\(no)")
        }
    }

    @Test func shortcutsAsMenusHaveThem() {
        #expect(Behind.shortcut("cmd+s").map { [$0.char, "\($0.mods)"] } == ["s", "0"])
        #expect(Behind.shortcut("cmd+shift+s").map { [$0.char, "\($0.mods)"] } == ["s", "1"])
        #expect(Behind.shortcut("cmd+opt+ctrl+f").map { [$0.char, "\($0.mods)"] } == ["f", "6"])
        for no in ["enter", "down", "ctrl+a", "cmd+enter", "s"] { #expect(Behind.shortcut(no) == nil, "\(no)") }
    }

    @Test func aQuestionAboutSomethingCoveredDoesntSpeakOfARing() {
        for d in [Behind.ringShows, Behind.ringShowsLanding, Said("It's part of “Pay now”.").then(Behind.ringShowsWord)] {
            let q = Behind.unseen(.init(Said("Press Pay"), app: "Shop", frame: CGRect(x: 1, y: 1, width: 20, height: 20), detail: d.text, risky: true))
            #expect(q.detail?.contains("ring") == false && q.risky && q.said.english == "Press Pay" && q.frame == .zero, "\(d.english)")
        }
        let q = Behind.unseen(.init(Said("Type hello"), app: "Notes", frame: .zero, detail: "hello", risky: false))
        #expect(q.detail == "hello" && !q.risky)
    }

    /// Only read, never waited for or changed: the event type that means any input is one macOS knows.
    @Test func knowsHowLongTheMacWasLeftAlone() { #expect(Behind.World().idle() >= 0) }
}
