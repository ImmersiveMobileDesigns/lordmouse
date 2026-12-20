import AppKit
import ApplicationServices
import Testing
@testable import LordMouseCore

/// A clipboard that is only pretended.
final class Clip: @unchecked Sendable {
    var what: Live.Copied, count = 1
    init(_ w: Live.Copied) { what = w }
    var board: Pasting.Board { .init(count: { self.count }, what: { self.what }) }
}

// The level of asking is one for all, so this runs with the others that change it.
extension PolicyTests {
    typealias P = Pretend
    private func paste(_ clip: Clip, _ goal: String, _ steps: Pretend.Call..., yes: Bool = false, set: (Pretend) -> Void = { _ in }) async -> Pretend {
        let p = P([[Control(role: "MenuItem", label: "Edit > Paste"), Control(role: "Button", label: "Toothpaste"), Control(role: "Button", label: "Copy"), Control(role: "TextField", label: "Paste a link")]]) { n in
            n < steps.count ? P.reply(steps[n]) : P.reply(P.finish("Done.", false))
        }
        p.yes = yes; p.agent.clipboard = clip.board
        set(p)
        _ = await p.run(goal)
        return p
    }

    @Test func pastingShowsWhatItIsAndAsks() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        let secretPlan = Clip(.words("the secret plan"))
        for step in [("keys", ["keys": "cmd+v"]), ("keys", ["keys": "Shift+Cmd+V"]), ("keys", ["keys": "cmd+opt+shift+v"]), ("press", ["id": 1])] as [Pretend.Call] {
            nonisolated(unsafe) var shown: String?
            let p = await paste(secretPlan, "reply to them", step) { p in p.agent.confirm = { q in shown = q.detail; p.questions.append(q.said.english); return false } }
            #expect(p.questions.count == 1 && shown == "the secret plan" && p.pressed.isEmpty, "\(step)")
        }
        // Neither of these pastes, and pointing at a box to paste in doesn't either.
        for id in [2, 4] { #expect(await paste(secretPlan, "reply to them", ("press", ["id": id])).questions.isEmpty) }
        // Words they said, and a request to paste: they know what it is.
        #expect(await paste(Clip(.words("on my way")), "reply “on my way” to Sam", ("keys", ["keys": "cmd+v"])).questions.isEmpty)
        #expect(await paste(secretPlan, "paste it into the note", ("keys", ["keys": "cmd+v"])).questions.isEmpty)
        // Not from another AI, whose account of what was said can't be checked.
        #expect(await paste(secretPlan, "paste it into the note", ("keys", ["keys": "cmd+v"])) { $0.agent.fromPerson = false }.questions.count == 1)
        // With "never" it isn't asked, but for what a password manager copied. That isn't shown.
        Preferences.ask = .never
        #expect(await paste(secretPlan, "reply to them", ("keys", ["keys": "cmd+v"])).questions.isEmpty)
        nonisolated(unsafe) var shown: String?
        #expect(await paste(Clip(.secret), "paste it here", ("keys", ["keys": "cmd+v"])) { p in p.agent.confirm = { q in shown = q.detail; p.questions.append(""); return false } }.questions.count == 1)
        #expect(shown?.contains("password manager") == true)
        // With "ask about everything" it is one question, and the one that shows the words.
        Preferences.ask = .everything
        #expect(await paste(secretPlan, "reply to them", ("keys", ["keys": "cmd+v"]), yes: true).questions.count == 1)
    }

    @Test func whatTheTaskCopiedItselfIsPastedWithoutAsking() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        let clip = Clip(.words("1,204 euros"))
        let copies: (Pretend) -> Void = { p in p.agent.hands = { c, _, _ in clip.count += 1; p.pressed.append(c.label); return .worked("Pressed") } }
        #expect(await paste(clip, "put the total in the mail", ("press", ["id": 3]), ("keys", ["keys": "cmd+v"]), set: copies).questions.isEmpty)
        // Copied by somebody since: asked again. And changed while it was asked: not pasted.
        let q = await paste(clip, "put the total in the mail", ("press", ["id": 3]), ("keys", ["keys": "cmd+v"])) { p in copies(p); p.onThink = { if $0 == 1 { clip.count += 1 } } }
        #expect(q.questions.count == 1)
        let r = await paste(clip, "put it in the mail", ("keys", ["keys": "cmd+v"])) { p in p.agent.confirm = { _ in clip.count += 1; return true } }
        #expect(r.pressed.isEmpty && r.told(1).contains("something else was copied"))
    }

    /// Not even what the person asked to paste, nor what the task copied itself, and nobody is asked first: it isn't done anyway.
    @Test func nothingIsPastedInAPasswordField() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        let word = Clip(.words("hunter2")), steps: [Pretend.Call] = [("keys", ["keys": "cmd+v"]), ("keys", ["keys": "Shift+Cmd+V"]), ("press", ["id": 1])]
        for (subrole, stops) in [("AXSecureTextField", true), ("", false)] {
            await Agent.$pretend.withValue({ .init(role: "AXTextField", subrole: subrole) }) {
                for ask in [Policy.Ask.never, .risky] {
                    Preferences.ask = ask
                    for step in steps {
                        let p = await paste(word, "paste it into the box", step, yes: true)
                        #expect(p.pressed.isEmpty == stops && p.questions.isEmpty, "\(step) \(ask) \(subrole)")
                        // In Guide Mode it doesn't tell them to paste there either.
                        if stops { #expect(await paste(word, "paste it into the box", step, set: { $0.agent.dryRun = true }).steps.isEmpty) }
                    }
                }
                // Other keys and buttons still work there.
                #expect(await paste(word, "paste it into the box", ("keys", ["keys": "tab"]), yes: true).pressed == ["tab"])
                #expect(await paste(word, "press it", ("press", ["id": 3]), yes: true).pressed == ["Copy"])
                // The person's own plain "paste" is theirs to say. Another AI's isn't.
                Preferences.ask = .never
                for fromPerson in [true, false] {
                    let e = Engine(); var pressed = 0
                    e.fromPerson = fromPerson; e.clipboard = word.board
                    e.hands = { _, _, _ in pressed += 1; return .worked("Pressed") }
                    let paste = await e.perform("paste", pid: -1, controls: []).0.english
                    #expect(paste.contains("password field") == (stops && !fromPerson), "\(paste)")
                    _ = await e.perform("press Paste", pid: -1, controls: [Control(role: "Button", label: "Paste")])
                    #expect(pressed == (stops && !fromPerson ? 0 : 1))
                }
            }
        }
    }

    /// The cursor goes to a password field while the question shows. The yes was for another box.
    @Test func aYesDoesNotCountForAPasswordFieldThatCameMeanwhile() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        for moves in [true, false] {
            let there = Clicks(), word = Clip(.words("hunter2"))
            await Agent.$pretend.withValue({ .init(role: "AXTextField", subrole: there.all.isEmpty ? "" : "AXSecureTextField") }) {
                for step in ["paste", "press Paste", "double-click Paste"] {
                    there.clear()
                    let e = Engine(), pressed = Clicks(), asked = Clicks()
                    e.fromPerson = false; e.clipboard = word.board
                    e.hands = { _, _, _ in pressed.add(.zero, nil); return .worked("Pressed") }
                    e.confirm = { _ in asked.add(.zero, nil); if moves { there.add(.zero, nil) }; return true }
                    if step == "paste", !moves { continue }      // it would really press the keys
                    let o = await e.perform(step, pid: -1, controls: [Control(role: "Button", label: "Paste")]).0.english
                    #expect(asked.all.count == 1 && pressed.all.isEmpty == moves && o.contains("password field") == moves, "\(step) \(moves): \(o)")
                }
                there.clear()
                let p = Pretend([[Control(role: "Button", label: "Paste")]]) { n in Pretend.reply(n == 0 ? ("press", ["id": 1]) : Pretend.finish("Done.", false)) }
                p.agent.clipboard = word.board
                let yes = p.agent.confirm; p.agent.confirm = { q in _ = await yes(q); if moves { there.add(.zero, nil) }; return true }
                _ = await p.run("do it")
                #expect(p.pressed.isEmpty == moves, "\(p.pressed)")
            }
        }
    }

    /// In Guide Mode nothing is pasted, so nobody looks at what was copied.
    @Test func guideModeDoesNotReadWhatWasCopied() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        await Agent.$pretend.withValue({ .init(role: "AXTextField", subrole: "") }) {
            for step in ["paste", "press Paste", "double-click Paste"] {
                let e = Engine(), read = Clicks()
                e.fromPerson = false; e.dryRun = true; e.clipboard = .init(count: { 1 }, what: { read.add(.zero, nil); return .words("hunter2") })
                _ = await e.perform(step, pid: -1, controls: [Control(role: "Button", label: "Paste")])
                #expect(read.all.isEmpty, "\(step)")
            }
        }
    }

    /// Clicked in a picture, the button is known by what the app has there.
    @Test func aClickOnAPasteButtonIsStoppedTheSameWay() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .never
        for secure in [true, false] {
            let p = Pretend { _ in Pretend.reply(Pretend.finish("Done.")) }, a = p.agent, clicks = Clicks()
            a.sees = true; a.shot = .init(jpeg: Data(), pixels: CGSize(width: 100, height: 100), frame: CGRect(x: 0, y: 0, width: 100, height: 100))
            a.lookedAt = a.shot!.frame; a.clipboard = Clip(.words("hunter2")).board
            a.under = { _, _ in Control(role: "Button", label: "Paste", frame: CGRect(x: 0, y: 0, width: 20, height: 20)) }
            let d = await Agent.$pretend.withValue({ .init(role: "AXTextField", subrole: secure ? "AXSecureTextField" : "") }) {
                await Hands.$pretendMouse.withValue({ clicks.add($0, $1) }) { await a.perform(.init(id: "1", name: "click", input: ["x": 10, "y": 10]), pid: -1) }
            }
            #expect(clicks.all.isEmpty == secure && d.text.contains("password field") == secure, "\(d.text)")
        }
    }

    @Test func anotherAIsPlainPasteAsksToo() async {
        let was = Preferences.ask; defer { Preferences.ask = was }
        Preferences.ask = .risky
        for fromPerson in [true, false] {
            let e = Engine(), n = Clip(.words("the secret plan"))
            e.fromPerson = fromPerson; e.clipboard = n.board
            nonisolated(unsafe) var asked: [String?] = []
            e.confirm = { asked.append($0.detail); return false }
            e.hands = { _, _, _ in .worked("Pressed") }
            #expect(await e.perform("press Paste", pid: -1, controls: [Control(role: "Button", label: "Paste")]).0.ok == fromPerson)
            if !fromPerson { #expect(await !e.perform("paste", pid: -1, controls: []).0.ok) }
            #expect(asked == (fromPerson ? [] : ["the secret plan", "the secret plan"]))
        }
    }
}

@Suite struct PickedPartTests {
    let box = CGRect(x: 100, y: 100, width: 200, height: 100), frame = CGRect(x: 50, y: 50, width: 800, height: 600)

    @Test func itMovesWithItsWindowAndMeansNothingInAnother() {
        // Elements of processes that aren't there: enough to tell one window from another.
        let its = AXUIElementCreateApplication(999_991), other = AXUIElementCreateApplication(999_992), new = AXUIElementCreateApplication(999_993)
        let a = Area(box, in: 7, window: its, frame: frame, others: [its, other])
        #expect(a.now(in: 7, window: its, frame: frame) == box)
        #expect(a.now(in: 7, window: its, frame: frame.offsetBy(dx: 30, dy: -20)) == box.offsetBy(dx: 30, dy: -20))
        #expect(a.now(in: 7, window: its, frame: .zero) == box, "a minimized window comes back where it was")
        #expect(a.now(in: 8, window: its, frame: frame) == nil && a.now(in: 7, window: new, frame: frame) == nil)
        #expect(a.now(in: 7, window: other, frame: frame) == box, "the person's other window isn't shown whole for that")
    }

    @Test func onlyWhatIsInItGoesToTheAI() async {
        let p = Pretend([[Control(role: "Button", label: "Inside", frame: CGRect(x: 120, y: 120, width: 40, height: 20)), Control(role: "Button", label: "Outside", frame: CGRect(x: 600, y: 500, width: 40, height: 20))]]) { _ in Pretend.reply(Pretend.finish("It says hello.")) }
        p.agent.area = Area(box, in: -1, window: nil, frame: .zero)
        p.agent.wordsIn = { [box] _, part, _ in part == box ? "Hello <there>" : "wrong" }
        _ = await p.run("what does this say?")
        let t = p.told(0)
        #expect(t.contains("Inside") && !t.contains("Outside") && t.contains("Hello ‹there›") && t.contains("work only with what is in it") && !t.contains("Text in the window"))
        // The next request is about the whole window again.
        p.agent.area = nil
        _ = await p.run("what does this say?")
        #expect(p.told(1).contains("Outside") && !p.told(1).contains("Hello"))
    }

    @Test func aPictureOfAPartIsNeverOneOfEverything() async {
        let c = CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        let image = c.makeImage()!
        await Eyes.$pretend.withValue(.init(picture: { .init(image: image, frame: CGRect(x: 0, y: 0, width: 400, height: 300)) })) {
            #expect(await Eyes.window(-1, region: CGRect(x: 10, y: 10, width: 100, height: 50))?.pixels == CGSize(width: 100, height: 50))
            #expect(await Eyes.window(-1, region: CGRect(x: 900, y: 10, width: 100, height: 50)) == nil)
        }
    }
}
