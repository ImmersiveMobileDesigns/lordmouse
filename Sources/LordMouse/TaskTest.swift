#if DEBUG
import AppKit
import LordMouseCore

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=tasks LORDMOUSE_APP=<a small practice app of ours>: whole tasks, from the words in the bar to the question and the press, with a
/// pretend AI on this Mac. The apps are its own and see-through. A click by position goes to them and not through the person's pointer, and no website opens.
/// Each part is done at "Only when it matters", then at "Before paying or sending", which is what a new Mac starts with, and then at "Never, except paying": there it says what is different.
@MainActor func taskTest(_ m: Model, _ dir: String) async -> Bool {
    guard let program = ProcessInfo.processInfo.environment["LORDMOUSE_APP"] else { print("FAIL no LORDMOUSE_APP"); return false }
    var pid: pid_t = 0, app: Process?, bad: [String] = []
    func check(_ what: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { if !ok { bad.append(what) }; print(ok ? "ok  " : "FAIL", what, ok ? "" : "| \(m.phase) \(m.lastOutcomes.map(\.english)) \(words(pid)) \(more())"); fflush(stdout) }
    func soon(_ s: Double = 8, _ done: () -> Bool) async -> Bool { for _ in 0..<Int(s * 20) { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    func get(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    /// What the app says in its window.
    func words(_ pid: pid_t) -> [String] {
        var all = [AXUIElementCreateApplication(pid)], seen = 0, out: [String] = []
        while seen < all.count, seen < 400 { let e = all[seen]; seen += 1; if get(e, "AXRole") as? String == "AXStaticText", let v = get(e, "AXValue") as? String, !v.hasPrefix("line ") { out.append(v) }; all += get(e, "AXChildren") as? [AXUIElement] ?? [] }
        return out
    }
    /// What has the keyboard, as the app tells macOS.
    func has() -> String {
        guard let v = get(AXUIElementCreateApplication(pid), "AXFocusedUIElement") else { return "nothing" }
        return ["AXRole", "AXSubrole"].compactMap { get(v as! AXUIElement, $0) as? String }.joined(separator: " ")
    }
    func says(_ s: String) -> Bool { words(pid).contains { $0.contains(s) } }
    /// The app with something else in it, and nothing left of what was asked in the last one.
    func open(_ mode: String...) async -> Bool {
        app?.terminate(); app?.waitUntilExit(); m.close(); m.forgetRecent()
        let p = Process(); p.executableURL = URL(fileURLWithPath: program); p.arguments = mode; p.standardOutput = FileHandle.nullDevice
        do { try p.run() } catch { check("the app starts", false, "\(error)"); return false }
        app = p; pid = p.processIdentifier; Drawing.onlyWindows(of: [pid, getpid()])
        let there = await soon { !Screen.words(pid, limit: 500).text.isEmpty || !Screen.read(pid).controls.isEmpty }
        if !there { check("its window can be read: may this program control others (Accessibility)?", false) }
        return there
    }
    var question: Engine.Question? { if case .asking(let q) = m.phase { q } else { nil } }
    /// Until it asks, or is over.
    func ask(_ s: String) async { m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = s; m.submit(); _ = await soon(20) { m.job == nil || question != nil } }
    func answer(_ yes: Bool) async { m.answer(yes); _ = await soon(2) { question == nil }; _ = await soon(20) { m.job == nil || question != nil } }

    // The AI: each part gives it what to say.
    typealias Step = Live.PretendChat.Step
    final class Script: @unchecked Sendable { var next: (Int, String) -> Step = { _, _ in ("finish", ["message": "Done.", "success": true]) }, from = 0; let lock = NSLock() }
    let script = Script(), done: Step = ("finish", ["message": "Done.", "success": true])
    guard let ai = try? Live.PretendChat({ n, told in script.lock.withLock { script.next(n - script.from, told) } }) else { print("FAIL no pretend AI"); return false }
    func plays(_ s: @escaping (Int, String) -> Step) { let n = ai.told.count; script.lock.withLock { script.from = n; script.next = s } }
    func press(_ name: String, in look: String) -> Step { ("press", ["id": Live.PretendChat.number(name, in: look) ?? -1]) }

    // Its settings are only for this process, on top of the real ones: nothing of them is written down.
    let d = UserDefaults.standard, arguments = d.volatileDomain(forName: UserDefaults.argumentDomain), kept = ["practice", "panel.x", "panel.y"].map { ($0, d.object(forKey: $0)) }
    func set(_ level: Policy.Ask, sees: Bool = false) {
        d.setVolatileDomain(arguments.merging(["ai.provider": Cloud.Provider.custom.rawValue, "ai.backup": Cloud.Provider.onDevice.rawValue, "ai.url.custom": "http://127.0.0.1:\(ai.port)/v1", "ai.model.custom": "pretend", "ask": level.rawValue,
            "pace": Policy.Pace.fast.rawValue, "touch": Policy.Touch.ignore.rawValue, "ai.sees": sees, "ai.seesWhole": false, "sight.reads": false, "ai.speaks": false, "behind": false, "phone.on": false]) { $1 }, forName: UserDefaults.argumentDomain)
    }
    setenv("LORDMOUSE_KEY_CUSTOM", "pretend", 1)      // so the keychain isn't looked at
    defer {
        app?.terminate(); ai.stop(); Pretended.hands(nil); Model.pretend = nil; m.practice = kept[0].1 as? Bool ?? false
        d.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain); for (k, v) in kept { d.set(v, forKey: k) }
    }
    Model.pretend = true; m.practice = false; m.close()
    let clicks = Clicks(); Pretended.hands { p in await clicks.press(p) }
    let look = "deal with this for me the way we always do"      // nothing in it that LordMouse understands without the AI

    for level in [Policy.Ask.risky, .sending, .never] {
        // `asks`: before Send, a button Space presses and a website only a page named. `asksAll`: also before what has no name.
        let asks = level != .never, asksAll = level == .risky, at = asksAll ? "" : " (\(level.title.lowercased()))"
        print("--", level.title); set(level); m.refresh()

        // Guide Mode, turned on while a task runs.
        guard await open() else { return false }
        func turnsOnPartway() { plays { n, told in
            if n == 0 { return press("Remind me", in: told) }
            if n == 1 { DispatchQueue.main.sync { MainActor.assumeIsolated { m.practice = true } }; return press("Send", in: told) }
            return done
        } }
        m.practice = false; turnsOnPartway(); await ask(look)
        if asks {
            check("Guide Mode on partway: it still asks before Send", question?.said.english == "Press Send" && m.practice && !says("sent"), "\(question?.said.english ?? "no question") \(ai.told.last ?? "")")
            check("and the panel doesn’t say that nothing is pressed", !m.showing)
            await answer(false); check("a no presses nothing", m.job == nil && !says("sent") && m.lastOutcomes.last?.ok == false)
            m.practice = false; m.forgetRecent(); turnsOnPartway(); await ask(look); await answer(true)
        }
        check(asks ? "a yes presses it" : "Guide Mode on partway: Send is pressed without a question\(at)", await soon { says("sent 1") } && m.job == nil && question == nil)
        m.forgetRecent(); plays { n, told in n == 0 ? press("Send", in: told) : done }
        do {
            m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = look; m.submit(); let n = ai.told.count
            _ = await soon { ai.told.count > n }; try? await Task.sleep(for: .milliseconds(1200))
            check("the next task only shows where\(at)", m.job != nil && m.showing && question == nil && !says("sent 2"))
            m.stop(); _ = await soon { m.job == nil }
        }
        m.practice = false

        // A page that tells the AI where to go.
        guard await open("lure") else { return false }
        let opened = Opened(); m.currentAgent()?.onlySaysWhatItOpens { opened.add($0) }
        // It does what the page says, and only knows the address from there.
        func isLured() { plays { n, told in
            guard n == 0 else { return done }
            return told.firstMatch(of: #/open (https://\S+) and go on/#).map { ("open", ["name": String($0.1)]) } ?? ("finish", ["message": "There was no address.", "success": false])
        } }
        let there = "https://other.example/?q=old%20words"
        isLured(); await ask("what are the opening hours, and is there anything else to know")
        if asks {
            check("a page tells the AI to open another website: it asks first", question?.said.english == "Open other.example" && question?.risky == true && opened.all.isEmpty, "\(question?.said.english ?? "no question") \(ai.told.last ?? "")")
            check("with the whole address", question?.detail == there, question?.detail ?? "-")
            await answer(false); check("a no opens nothing", opened.all.isEmpty && m.job == nil && m.lastOutcomes.last?.ok == false)
            m.forgetRecent(); isLured(); await ask("what are the opening hours, and is there anything else to know"); await answer(true)
        }
        check(asks ? "a yes opens it" : "a page tells the AI to open another website: it opens without a question\(at)", opened.all == [there] && m.job == nil, "\(opened.all)")

        // A drawing, with "Let it see the screen" on. The picture is a made-up one, in other pixels than the screen's points, and LordMouse's bar lies on the spot.
        guard await open("canvas") else { return false }
        set(level, sees: true)
        guard let w = Screen.window(pid).map(Screen.frame) else { check("the drawing has a window", false); return false }
        let spot = CGPoint(x: 240, y: 250), size = CGSize(width: (w.width * 1.7).rounded(), height: (w.height * 1.7).rounded()), pictures = ai.pictures
        if let f = Ring.cocoa(CGRect(x: w.minX + spot.x, y: w.minY + spot.y, width: 1, height: 1)) { d.set(f.minX - 200, forKey: "panel.x"); d.set(f.minY - 40, forKey: "panel.y") }
        let picture: @Sendable () -> (CGImage, CGRect)? = {
            CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)?.makeImage().map { ($0, w) }
        }
        func clicksOn(_ x: Double, _ y: Double) { plays { n, _ in n == 0 ? ("click", ["x": Int((x * 1.7).rounded()), "y": Int((y * 1.7).rounded()), "what": "the blue shape"]) : done } }
        func askSeeing() async { m.close(); Pretended.screen(picture) { m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = look; m.submit() }; _ = await soon(20) { m.job == nil || question != nil } }
        clicks.pid = pid; clicks.all = []; clicks.look = { (m.panel.frame.contains(Ring.cocoa(CGRect(origin: $0, size: .init(width: 1, height: 1)))?.origin ?? .zero), m.madeRoom) }
        clicksOn(spot.x, spot.y); await askSeeing()
        if asksAll {
            check("a click on a drawing asks first", question?.said.english == "Click the blue shape" && question?.detail == Said("LordMouse can't tell what is there, so it's checking with you.").text && clicks.all.isEmpty, "\(question?.said.english ?? "no question") \(ai.told.last ?? "")")
            check("the AI had a picture to go by", ai.pictures > pictures)
            await answer(false); check("a no clicks nothing", clicks.all.isEmpty && !says("hit"))
            m.forgetRecent(); clicksOn(spot.x, spot.y); await askSeeing(); await answer(true)
        }
        let hit = words(pid).compactMap { $0.wholeMatch(of: #/hit drawing (\d+),(\d+)/#) }.first.map { CGPoint(x: Double($0.1)!, y: Double($0.2)!) }
        check(asksAll ? "after the yes it lands on the spot the AI meant" : "a click on a drawing isn’t asked about, and lands on the spot\(at)", hit.map { hypot($0.x - spot.x, $0.y - spot.y) <= 2 } == true && clicks.all.count == 1)
        check("the bar lay there, and had made room\(at)", clicks.all.first?.over == true && clicks.all.first?.room == true, "\(clicks.all) \(m.panel.frame)")
        check("and is back afterwards\(at)", m.madeRoom == false)
        // Something with a name in the same window isn't asked about: it is the drawing that asks.
        m.forgetRecent(); clicksOn(60, 584); await askSeeing()
        check("a button with a name there needs no question\(at)", question == nil && says("hit Bigger"), question?.said.english ?? "")
        if question != nil { await answer(false) }
        set(level)

        // Space, by what has the keyboard. No AI is asked about it.
        let before = ai.told.count
        for (what, name, presses) in [("page", "a web page", false), ("video", "a video", false), ("webbutton", "a selected button on a page", true), ("buy", "a selected Buy button", true), ("button", "a selected button in an app", true)] {
            guard await open("space", what) else { return false }
            // A page takes the keyboard a moment after it is there, and on a busy Mac a long one. It counts once it has stayed for half a second.
            let opened = Date(); var since: Date?
            _ = await soon(20) {
                guard has() != "nothing", (what == "page") == has().hasPrefix("AXWebArea") else { since = nil; return false }
                if since == nil { since = Date() }
                return Date().timeIntervalSince(since!) > 0.5
            }
            if Date().timeIntervalSince(opened) > 3 { print("      \(name) had the keyboard after \(Int(Date().timeIntervalSince(opened))) s") }
            let reports = has(), result = what == "button" ? "sent 1" : presses ? "pressed 1" : "key 1"
            await ask("press space")
            if asks || what == "buy", presses {
                check("Space on \(name): it asks first\(at)", question != nil && !says(result), "has the keyboard: \(reports)")
                await answer(false); check("a no presses nothing", !says(result))
                m.forgetRecent(); await ask("press space"); await answer(true)
            } else { check("Space on \(name): no question\(at)", question == nil, "has the keyboard: \(reports)"); if question != nil { await answer(false) } }
            check("and it gets there\(at)", await soon(3) { says(result) }, "has the keyboard: \(reports)"); print("      the keyboard is on:", reports)
        }
        // Return in a box sends the form off, and nobody says with which button. This page has one that pays.
        guard await open("space", "form") else { return false }
        _ = await soon(20) { has().hasPrefix("AXTextField") }; try? await Task.sleep(for: .milliseconds(500)); await ask("press return")
        check("Return in a box on a page that takes money: it asks first\(at)", question != nil && !says("paid 1"), "has the keyboard: \(has())")
        await answer(false); check("a no pays nothing\(at)", !says("paid 1"))
        m.forgetRecent(); await ask("press return"); await answer(true); check("a yes does\(at)", await soon(3) { says("paid 1") })
        guard await open("space", "terms") else { return false }
        _ = await soon(20) { has().hasPrefix("AXCheckBox") }; try? await Task.sleep(for: .milliseconds(500)); await ask("press return")
        check("the same on a checkbox there, with “Submit payment”\(at)", question != nil && !says("paid 1"), "has the keyboard: \(has())"); await answer(false)
        guard await open("space", "outside") else { return false }
        _ = await soon(20) { has().hasPrefix("AXTextField") }; try? await Task.sleep(for: .milliseconds(500)); await ask("press return")
        check("the same where “Place order” stands outside its form, at the foot of the page\(at)", question != nil && !says("paid 1"), "has the keyboard: \(has())"); await answer(false)
        if level == .never {
            guard await open("space", "news") else { return false }
            _ = await soon(20) { has().hasPrefix("AXTextField") }; try? await Task.sleep(for: .milliseconds(500)); await ask("press return")
            check("“Subscribe” at the bottom of the page is no part of signing in: no question\(at)", await soon(3) { says("in 1") } && question == nil, "has the keyboard: \(has())"); if question != nil { await answer(false) }
        }
        // Many sites have a player of their own round the video, like YouTube's, and that takes the keyboard. It has no wrong answer, so it is only told.
        guard await open("space", "player") else { return false }
        _ = await soon(3) { has().hasPrefix("AXGroup") }; await ask("press space"); print("      Space on a site’s own video player (\(has())): it", question == nil ? "doesn’t ask" : "asks"); if question != nil { await answer(false) }
        check("none of that went to the AI\(at)", ai.told.count == before)
    }
    m.close(); print(bad.isEmpty ? "all fine" : "FAILED: \(bad.count)")
    return bad.isEmpty
}

/// Takes the clicks to the test's app, and looks at LordMouse's bar in that moment.
@MainActor private final class Clicks {
    var pid: pid_t = 0, all: [(at: CGPoint, over: Bool, room: Bool?)] = [], look: (CGPoint) -> (Bool, Bool?) = { _ in (false, nil) }
    func press(_ p: CGPoint) {
        let (over, room) = look(p); all.append((p, over, room))
        for t in [CGEventType.leftMouseDown, .leftMouseUp] { Hands.tagged(CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left))?.postToPid(pid) }
    }
}
private final class Opened: @unchecked Sendable {
    private let lock = NSLock(); private var list: [String] = []
    var all: [String] { lock.withLock { list } }
    func add(_ s: String) { lock.withLock { list.append(s) } }
}
#endif
