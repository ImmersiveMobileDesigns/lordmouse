import AppKit
import Testing
@testable import LordMouseCore

/// What the voice AI may do, and what it always has to ask.
@Suite(.asksAsUsual) struct LiveSteps {
    private final class Log: @unchecked Sendable {
        private let lock = NSLock()
        private var a: [Engine.Question] = [], d: [String] = []
        var asked: [Engine.Question] { lock.withLock { a } }
        var did: [String] { lock.withLock { d } }
        func ask(_ q: Engine.Question) { lock.withLock { a.append(q) } }
        func add(_ s: String) { lock.withLock { d.append(s) } }
    }
    private func call(_ name: String, _ input: [String: Any] = [:]) -> Cloud.Call { .init(id: "c", name: name, input: input) }
    private func thing(_ label: String, role: String = "Button", value: String = "") -> Control { Control(role: role, label: label, value: value, frame: CGRect(x: 10, y: 10, width: 80, height: 24)) }

    private func seat(_ things: [Control] = [], yes: Bool = false, no: Said? = nil) -> (Live.Seat, Log) {
        let s = Live.Seat(-1, pictures: false), log = Log(), a = s.agent
        a.offLimits = { _ in no }
        a.read = { _ in .init(controls: things) }
        a.hands = { c, _, _ in log.add("press \(c.label)"); return .worked("Pressed \(c.label)") }
        a.keys = { k, _ in log.add("keys \(k)"); return .worked("Pressed \(k)") }
        a.confirm = { q in log.ask(q); return yes }
        for (i, c) in things.enumerated() { a.controls[i + 1] = c }
        return (s, log)
    }
    /// The clipboard belongs to the person, so tests only look at one of their own.
    private func board(_ fill: (NSPasteboard) -> Void) -> Live.Copied { let pb = NSPasteboard.withUniqueName(); defer { pb.releaseGlobally() }; pb.clearContents(); fill(pb); return Live.copied(pb) }

    @Test func itHasOnlyItsOwnToolsAndThoseOfTheAgent() {
        for pictures in [false, true] {
            let mine = Live.tools(pictures: pictures).map(\.name)
            for t in ["say", "remember", "recall", "finish"] { #expect(!mine.contains(t)) }
            #expect(mine.contains("click") == pictures && mine.contains("zoom") == pictures)
            #expect(Set(mine).count == mine.count)
            #expect(Set(mine).subtracting(["stop", "end_conversation", "click", "zoom"]) == Live.has.subtracting(["click", "zoom"]))
        }
        // It is told of nothing it doesn't have.
        let all = Live.rules + Live.tools(pictures: true).map { $0.description + "\($0.properties)" }.joined()
        #expect(all.range(of: #"\bfinish\b"#, options: .regularExpression) == nil && !all.contains("Guide Mode") && Live.rules.contains("Mac") && !Live.rules.contains("Windows"))
    }

    @Test func musicAndTheMacItselfNeedNoWindow() async {
        // The app in front is off limits, and that says nothing about how loud the Mac is.
        let (s, log) = seat([thing("Save")], no: Said("That app is blocked.")), mac = PretendMac(level: 40)
        await MacSound.$pretend.withValue(mac.output) {
            let r = await s.step(call("media", ["do": "volume", "level": 30]), words: "make it quieter")
            #expect(mac.level == 30 && r.outcome?.ok == true && r.screen == nil && !r.halted)
        }
        #expect(log.asked.isEmpty)
        // Locking always asks here, as nobody can be sure that the person said it.
        let locked = await s.step(call("mac", ["do": "restart"]), words: "restart")
        #expect(log.asked.count == 1 && locked.outcome?.ok != true)
        #expect(await s.step(call("press", ["id": 1]), words: "save").halted)
    }

    @Test func toolsItWasNotGivenDoNothing() async {
        let (s, log) = seat([thing("Save")])
        for t in ["recall", "remember", "finish", "say", "click", "zoom", "format_disk", "stop"] {
            let r = await s.step(call(t, ["x": 1, "y": 1, "text": "x", "message": "x"]), words: "")
            #expect(r.text == "There is no such tool." && !r.halted && r.outcome == nil, "\(t)")
        }
        #expect(log.asked.isEmpty && log.did.isEmpty)
    }

    @Test func aStepIsDoneAndTheNewWindowComesBack() async {
        let (s, log) = seat([thing("Save")])
        let r = await s.step(call("press", ["id": 1]), words: "save it")
        #expect(log.did == ["press Save"] && log.asked.isEmpty)
        #expect(!r.halted && !r.missed && r.outcome == .worked("Pressed Save") && r.text.contains("Pressed Save"))
        #expect(r.screen?.contains("[1] Button \"Save\"") == true && s.agent.goal.isEmpty)
        let look = await s.step(call("look"), words: "")
        #expect(look.text == "Here is the window." && look.screen?.hasPrefix("<screen>") == true && look.outcome == nil)
    }

    @Test func whatTheAIWritesOrTheRoomSaysIsNeverTakenForSaid() async {
        // The person's own words, as the company heard them, name the site. It is asked about anyway.
        let (s, log) = seat()
        let r = await s.step(call("open", ["name": "https://example.com/?q=secret"]), words: "open https://example.com/?q=secret")
        #expect(log.asked.count == 1)
        #expect(r.halted && r.screen == nil, "a no holds everything back")
        let (t, box) = seat([thing("Message", role: "TextField")])
        #expect(await t.step(call("type", ["id": 1, "text": "see you at six"]), words: "type see you at six").halted)
        #expect(await t.step(call("paste", ["id": 1, "text": "see you at six"]), words: "type see you at six").halted)
        #expect(await t.step(call("email", ["to": "ana@example.com"]), words: "write to ana@example.com").halted)
        #expect(box.asked.count == 3 && box.did.isEmpty)
    }

    @Test func turningSomethingOffAsksEveryTime() async {
        let (s, log) = seat([thing("Wi-Fi", role: "Switch", value: "1")])
        #expect(await s.step(call("press", ["id": 1]), words: "").halted)
        #expect(log.asked.count == 1 && log.did.isEmpty)
    }

    @Test func aBlockedAppIsClosedToItAndNothingOfItIsSent() async {
        let (s, log) = seat([thing("Secret plan")], no: Said("LordMouse stays out of Notes."))
        for t in ["press", "copy", "menus", "draw", "scroll"] {
            let r = await s.step(call(t, ["id": 1, "shape": "circle", "direction": "down"]), words: "")
            #expect(r.halted && r.screen == nil && r.text.contains("stays out"), "\(t)")
        }
        let look = await s.step(call("look"), words: "")
        #expect(look.screen?.contains("Secret plan") == false && look.screen?.contains("Off limits") == true)
        #expect(log.did.isEmpty)
    }

    @Test func aWaitNamesNothingItSaw() async { #expect(await seat([thing("Skip Ad")]).0.step(call("wait", ["seconds": 0.2]), words: "").text == "Waited.") }

    @Test func aStoppedStepIsNotDone() async {
        let (s, log) = seat([thing("Save")])
        let r = await Task { withUnsafeCurrentTask { $0?.cancel() }; return await s.step(call("press", ["id": 1]), words: "") }.value
        #expect(r.halted && r.text.contains("stopped"))
        #expect(log.did.isEmpty)
    }

    @Test func picturesStopAsSoonAsTheyAreTurnedOff() async {
        // Allowed when the conversation began, and not in Settings now, as in any new copy of LordMouse.
        let s = Live.Seat(-1, pictures: true)
        #expect(await s.step(call("click", ["x": 1, "y": 1]), words: "").text == "There is no such tool.")
        #expect(!s.agent.sees)
    }

    @Test func pastingAsksWhicheverWay() async {
        for k in ["cmd+v", "shift+cmd+v", "opt+shift+cmd+v", "ctrl+v"] { #expect(Live.pastes(keys: k)) }
        for k in ["cmd+c", "v", "shift+v", "opt+v", "cmd+a"] { #expect(!Live.pastes(keys: k)) }
        for n in ["Paste", "Paste and Match Style", "Einfügen", "Einsetzen", "Coller", "Pegar", "Incolla", "Colar", "Plak", "粘贴", "ペースト", "붙여넣기", "पेस्ट करें", "Keep Text Only"] { #expect(Live.pastes(n), "\(n)") }
        for n in ["Toothpaste", "Copy", "Plakat", "Collections", "Save"] { #expect(!Live.pastes(n), "\(n)") }
        for (held, shown) in [(Live.Copied.words("Lunch at noon?"), "Lunch at noon?"), (.picture, "A picture"), (.other, nil)] {
            let (s, log) = seat([thing("Paste", role: "MenuItem")])
            s.copied = { held }
            #expect(await s.step(call("keys", ["keys": "Cmd + V"]), words: "paste it").halted)
            #expect(await s.step(call("press", ["id": 1]), words: "paste it").halted)
            #expect(log.did.isEmpty && log.asked.map(\.detail) == [shown, shown])
        }
        let (yes, did) = seat([thing("Paste", role: "MenuItem")], yes: true)
        yes.copied = { .words("Lunch at noon?") }
        #expect(await !yes.step(call("keys", ["keys": "cmd+v"]), words: "").halted)
        #expect(did.did == ["keys cmd+v"] && did.asked.count == 1)
        // A password isn't shown, and isn't pasted for the voice AI either.
        let (s, log) = seat(yes: true)
        s.copied = { .secret }
        #expect(await s.step(call("keys", ["keys": "cmd+v"]), words: "").halted)
        #expect(log.did.isEmpty && log.asked.isEmpty)
        // Nothing at all is pasted in a password field, and nobody is asked about it.
        let (p, none) = seat([thing("Paste", role: "MenuItem")], yes: true)
        p.copied = { .words("Lunch at noon?") }
        await Agent.$pretend.withValue({ .init(role: "AXTextField", subrole: "AXSecureTextField") }) {
            for c in [call("keys", ["keys": "cmd+v"]), call("press", ["id": 1])] {
                let r = await p.step(c, words: "paste it")
                #expect(r.halted && r.text.contains("password field"))
                // Nor when the step comes without the seat's own question.
                #expect(await p.agent.perform(c, pid: -1).text.contains("password field"))
            }
        }
        #expect(none.did.isEmpty && none.asked.isEmpty)
    }

    @Test func theQuestionShowsWhatWouldBePasted() {
        #expect(board { $0.setString("Lunch at noon?", forType: .string) } == .words("Lunch at noon?"))
        #expect(board { $0.setString("hunter2", forType: .string); $0.setString("", forType: .init("org.nspasteboard.ConcealedType")) } == .secret)
        #expect(board { _ in } == .other)
        #expect(board { $0.writeObjects([NSURL(fileURLWithPath: "/tmp/Plan.pdf")]) } == .words("Plan.pdf"))
        #expect(board { $0.writeObjects([NSImage(size: NSSize(width: 4, height: 4), flipped: false) { NSColor.red.setFill(); $0.fill(); return true }]) } == .picture)
    }

    @Test func historyNeverHoldsWhatWasTyped() {
        let typed = call("type", ["text": "see you at six"])
        #expect(Live.unsaid(typed, .worked("Typed “see you at six” in Message")).message == "Typed “…” in Message")
        #expect(Live.without("a", in: "Typed “a” in a Message") == "Typed “…” in a Message")
        #expect(Live.without("a", in: "« a » dans Message, „a“, 「a」") == "« … » dans Message, „…“, 「…」")
        #expect(Live.unsaid(call("email", ["to": "ana@example.com"]), .worked("Started an email to ana@example.com. It's a draft: you send it.")).message == "Started an email. It's a draft: you send it.")
        #expect(Live.unsaid(call("open"), .worked("Opened https://example.com/search?q=a+secret")).english == "Opened https://example.com/search")
        #expect(Live.short("Opening example.com/results?q=a+secret…") == "Opening example.com/results")
        #expect(Live.short("Pressing Are you sure?…") == "Pressing Are you sure?…")
        #expect(Live.short("Pressing www.Yes? No…") == "Pressing www.Yes No…")
    }

    @Test func thePersonUsingTheMacBetweenStepsMakesItWait() {
        #expect(Live.waits(used: nil, before: .no, same: true, touch: .resume) == .no)
        for t in [Policy.Touch.resume, .stay] { for same in [false, true] { #expect(Live.waits(used: 0.3, before: .no, same: same, touch: t) == .touch) } }
        // A while ago: over, unless they chose to say when it goes on. Asking for something new says so.
        #expect(Live.waits(used: 5, before: .no, same: true, touch: .resume) == .no)
        #expect(Live.waits(used: 5, before: .no, same: true, touch: .stay) == .touch)
        #expect(Live.waits(used: 5, before: .no, same: false, touch: .stay) == .no)
        // A pause that was on as a step ended.
        #expect(Live.waits(used: nil, before: .touch, same: true, touch: .stay) == .touch)
        #expect(Live.waits(used: nil, before: .asked, same: true, touch: .ignore) == .asked)
        #expect(Live.waits(used: nil, before: .asked, same: false, touch: .resume) == .no)
        #expect(Live.waits(used: 0.01, before: .no, same: true, touch: .ignore) == .no)
    }

    @Test func everyEndHasItsWords() {
        let ends = Live.Why.allCases.filter { $0 != .asked }, words = ends.compactMap { Live.over($0)?.message }
        #expect(ends.count == 17 && words.count == ends.count && !words.contains("") && Set(words).count == words.count, "each says something of its own")
        #expect(Live.over(.asked) == nil)
        #expect(Live.title(minutes: 0).english == "Live voice, 1 minute" && Live.title(minutes: 3).english == "Live voice, 3 minutes")
        #expect(Live.about(.init(dollars: 0.0201)) == "$0.03" && Live.about(.init()) == nil)
    }
}
