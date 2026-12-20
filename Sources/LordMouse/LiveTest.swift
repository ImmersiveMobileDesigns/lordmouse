#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=live: live voice in an app that nobody sees (LORDMOUSE_PID, a small practice app of ours),
/// against a pretend voice AI on this Mac. No microphone is opened, nothing is heard, and nothing reaches the internet.
@MainActor func liveTest(_ m: Model, _ dir: String) async {
    guard let pid = ProcessInfo.processInfo.environment["LORDMOUSE_PID"].flatMap({ pid_t($0) }) else { print("FAIL no LORDMOUSE_PID"); return }
    setvbuf(stdout, nil, _IOLBF, 0)      // what it printed is kept if it hangs
    let live = m.live, from = Date()
    var server: Live.PretendServer!, room = Live.PretendRoom()
    func check(_ what: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { print(ok ? "ok  " : "FAIL", String(format: "%4.1f", Date().timeIntervalSince(from)), what, ok ? "" : "| \(m.phase) \(m.lines.map(\.text)) | \(live.doing) | \(more())") }
    func soon(_ s: Double = 8, _ done: () -> Bool) async -> Bool { for _ in 0..<Int(s * 50) { if done() { return true }; try? await Task.sleep(for: .milliseconds(20)) }; return done() }
    func get(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    func value(_ name: String) -> String {
        var all = [AXUIElementCreateApplication(pid)], seen = 0
        while seen < all.count, seen < 400 {
            let e = all[seen]; seen += 1
            if [get(e, "AXTitle"), get(e, "AXDescription")].contains(where: { $0 as? String == name }) { return get(e, "AXValue").map { "\($0)" } ?? "" }
            all += get(e, "AXChildren") as? [AXUIElement] ?? []
        }
        return "no \(name)"
    }
    func asks() -> Engine.Question? { if case .asking(let q) = m.phase { return q }; return nil }
    /// What the AI was told: a step's result, or the last look at the window.
    func items() -> [[String: Any]] { server.sent.compactMap { $0["item"] as? [String: Any] } }
    func result(_ call: String) async -> String { var t: String?; _ = await soon(12) { t = items().first { $0["call_id"] as? String == call }?["output"] as? String; return t != nil }; return t ?? "(no result)" }
    func screen() -> String { items().last { ($0["id"] as? String)?.hasPrefix("look_") == true }.map { "\($0)" } ?? "" }
    /// The number that something has in the last look.
    func number(_ name: String) -> Int {
        let line = screen().replacingOccurrences(of: "\\n", with: "\n").replacingOccurrences(of: "\\\"", with: "\"").split(separator: "\n").first { $0.contains("\"\(name)\"") } ?? ""
        return line.firstMatch(of: #/\d+/#).flatMap { Int($0.output) } ?? -1
    }
    /// The person says this, and the AI answers with that.
    func say(_ words: String, _ a: Live.PretendAnswer) { server.then(words, a); room.speak(ms: 300) }
    func begin(quiet: Double = 60) async {
        server?.stop(); server = try! Live.PretendServer(more: Array(repeating: .says("Okay.", ms: 120), count: 20)); room = Live.PretendRoom()
        live.plan = { var p = Live.plan(); p.pretend(on: server.port, in: room); p.limits.quiet = quiet; return p }
        live.start()
    }
    /// It has said what it had to say, and has been listening for a moment.
    func listening() async -> Bool {
        var since = Date()
        return await soon { if !(m.inLive && live.mood == .listening && m.phase == .listening && m.job == nil) { since = Date() }; return Date().timeIntervalSince(since) > 0.35 }
    }

    let was = (Preferences.live, Preferences.liveAgreed, Preferences.liveModel, Preferences.liveVoice, Preferences.livePictures)
    let then = (Preferences.touch, Preferences.ask, Preferences.agents, m.practice)
    defer {
        (Preferences.live, Preferences.liveAgreed, Preferences.liveModel, Preferences.liveVoice, Preferences.livePictures) = was
        (Preferences.touch, Preferences.ask, Preferences.agents, m.practice) = then
        unsetenv("LORDMOUSE_KEY_OPENAI")
    }
    Live.allow(false); Preferences.liveModel = ""; Preferences.liveVoice = ""; Preferences.livePictures = false; Preferences.touch = .resume; Preferences.ask = .never; Preferences.agents = true; m.practice = false
    Model.pretend = true; Voice.pretend = .allowed; Model.front = pid; unsetenv("LORDMOUSE_KEY_OPENAI"); m.refresh(); m.close()
    let past = History.shared.entries.count
    let menu = NSMenu(), app = AppDelegate()
    func commands() -> [String] { menu.items.map(\.title) }

    // Off until the person has read what it does and turned it on.
    let s = LiveSettings()
    check("off at first, and not in the menu", !s.on && !Live.allowed && { app.menuNeedsUpdate(menu); return !commands().contains(String(localized: "Start Live Voice")) }())
    await begin(); check("so it doesn't start", !m.inLive && m.settings?.isVisible == true && live.sign == nil && server.port > 0 && !room.isListening); m.settings?.close()
    s.turn(true, live); check("turning it on asks first", s.terms && !s.on && !Live.allowed)
    s.terms = false; check("Not Now leaves it off", !s.on && !Live.allowed)
    s.turn(true, live); s.agree(); check("Turn On turns it on", s.on && Live.allowed && !s.terms && !s.pictures && s.model == Live.models[0].id)
    let mine = Keys.has(Live.provider)
    if !mine { await begin(); check("without a key it says what it needs", !m.inLive && m.phase == .finished && m.lines.last?.text.contains("OpenAI") == true && live.sign == nil && m.job == nil); m.close() }
    setenv("LORDMOUSE_KEY_OPENAI", "test-key-1234", 1); s.look(); check("the key is found", s.hasKey)
    m.practice = true; await begin(); check("not in Guide Mode", !m.inLive && m.phase == .finished); m.practice = false; m.close()

    // A conversation.
    await begin()
    check("the sign is there before the microphone", m.inLive && live.sign?.isVisible == true && !room.isListening && live.mood == .connecting && live.sign?.title.contains("OpenAI") == true)
    check("it is about the app in front", m.target == pid && !m.panel.isVisible && live.sign?.canBecomeKey == false)
    check("then it listens", await listening() && room.isListening)
    let frame = live.sign!.frame
    check("the sign is at the top, in the middle", NSScreen.screens.contains { abs($0.visibleFrame.midX - frame.midX) < 2 && abs($0.visibleFrame.maxY - 10 - frame.maxY) < 2 } && frame.width == LiveSign.width, "\(frame)")
    check("nothing else starts meanwhile", !m.mayStart() && !m.mayStart(.outside) && !m.mayStart(.background) && live.note != nil && !m.panel.isVisible)
    let agent = await m.serve(["tool": "do", "request": "press Send", "client": "Test agent"], 901)
    check("an agent is told it is busy", agent["ok"] as? Bool == false && m.phase == .listening, "\(agent)")
    app.menuNeedsUpdate(menu)

    _ = await listening(); say("what's here?", .does("c1", "look"))
    let first = await result("c1")
    check("it looks at the window", first.contains("window") && screen().contains("Large") && screen().contains("Subject"), first); check("without the panel", !m.panel.isVisible && m.phase == .listening)
    try? screen().write(toFile: dir + "/look.txt", atomically: true, encoding: .utf8)
    _ = await listening(); say("choose Large", .does("c2", "press", ["id": number("Large")])); let two = await result("c2")
    check("it does a step without asking", value("Large") == "1" && !m.panel.isVisible, "\(two) \(value("Large"))")

    // Typing always asks, also at "never ask", and only the screen answers.
    _ = await listening(); say("write hello there in the subject", .does("c3", "type", ["id": number("Subject"), "text": "hello there"]))
    check("typing asks, on the panel, with the words", await soon { asks() != nil } && asks()?.detail?.contains("hello there") == true && m.panel.isVisible && live.sign?.isVisible == true, "\(String(describing: asks()))")
    picture(m.panel.contentView, "\(dir)/live-question.png")
    check("the AI is told to send them to the panel", await soon { "\(server.sent)".contains("spoken yes") })
    _ = await soon { live.mood == .listening }; try? await Task.sleep(for: .milliseconds(400)); say("yes", .does("c4", "press", ["id": 1])); let four = await result("c4")
    check("a spoken yes does nothing", four.hasPrefix("Not done") && asks() != nil && value("Subject") == "old words", four)
    m.answer(false); let three = await result("c3")
    check("no is no", value("Subject") == "old words" && !three.hasPrefix("Typed"), three); check("and the panel goes", await soon { !m.panel.isVisible && m.phase == .listening })
    _ = await listening(); say("do write it", .does("c5", "type", ["id": number("Subject"), "text": "hello there"])); _ = await soon { asks() != nil }
    m.answer(true); let five = await result("c5")
    check("yes types it", value("Subject") == "hello there" && !m.panel.isVisible, "\(five) \(value("Subject"))")

    // A paired phone: it can say no and Stop, and never yes.
    let phone = try! JSONDecoder().decode(Relay.Phone.self, from: Data(#"{"id":"a","name":"Test phone","pub":"AAAA","added":0}"#.utf8))
    var told: [[String: Any]] = []; m.relay.said = { o, _ in told.append(o) }; defer { m.relay.said = nil }
    func shown() -> [String: Any]? { m.phoneState()["question"] as? [String: Any] }
    let onlyNo = String(localized: "Say yes on your Mac. While live voice is on, a phone can only say no.")
    _ = await listening(); say("write from the phone", .does("p1", "type", ["id": number("Subject"), "text": "from the phone"])); _ = await soon { asks() != nil }
    check("a phone sees the question, and that yes is said at the Mac", shown()?["id"] as? Int != nil && m.phoneState()["now"] as? String == onlyNo, "\(m.phoneState())")
    told = []; await m.fromPhone(phone, ["t": "answer", "q": shown()?["id"] as? Int ?? 0, "yes": true]); try? await Task.sleep(for: .milliseconds(400))
    check("its yes does nothing, and the question stays", asks() != nil && m.panel.isVisible && value("Subject") == "hello there" && !items().contains { $0["call_id"] as? String == "p1" })
    check("the phone gets the question back, with why", told.count == 1 && told.first?["question"] != nil && told.first?["now"] as? String == onlyNo, "\(told)")
    await m.fromPhone(phone, ["t": "answer", "q": shown()?["id"] as? Int ?? 0, "yes": false]); let p1 = await result("p1")
    check("its no counts", asks() == nil && value("Subject") == "hello there" && !p1.hasPrefix("Typed"), p1)
    _ = await listening(); say("write it again", .does("p2", "type", ["id": number("Subject"), "text": "from the phone"])); _ = await soon { asks() != nil }
    await m.fromPhone(phone, ["t": "stop"]); let p2 = await result("p2")
    check("its Stop during a step stops the step, and the talk goes on", m.inLive && asks() == nil && value("Subject") == "hello there" && !p2.hasPrefix("Typed"), p2)
    check("and it listens again", await listening() && room.isListening)

    // Stop, and the person using the Mac.
    _ = await listening(); say("press Send", .does("c6", "press", ["id": number("Send")])); check("Send asks too", await soon { asks() != nil })
    m.stop(); let six = await result("c6")
    check("Stop stops the step and not the conversation", m.inLive && !six.hasPrefix("Pressed"), six); check("back to listening", await listening() && !m.panel.isVisible)
    Preferences.touch = .stay; live.touched()
    _ = await listening(); say("choose Small", .does("c7", "press", ["id": number("Small")]))
    check("used a moment ago: the step waits, and the panel has the button", await soon { m.paused && m.panel.isVisible && m.phase == .working }); try? await Task.sleep(for: .milliseconds(300))
    check("it really waits", value("Small") == "0"); picture(m.panel.contentView, "\(dir)/live-paused.png")
    m.resume(); _ = await result("c7"); check("Carry on carries on", value("Small") == "1" && !m.paused && !m.panel.isVisible)
    Preferences.touch = .resume

    // Another app in front.
    let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first
    if let finder {
        Model.front = finder.processIdentifier
        check("it offers the app they turned to", await soon { live.other == finder }); try? await Task.sleep(for: .milliseconds(200))
        let now = live.sign!.frame
        check("the sign grows downwards, and End stays where it was", abs(now.maxY - frame.maxY) < 1 && abs(now.maxX - frame.maxX) < 1 && now.height > frame.height, "\(frame) \(now)")
        check("the conversation stays where it was until they press", m.target == pid)
        live.switchOver(); check("then it is about that one", m.target == finder.processIdentifier && live.other == nil); Model.front = pid
        check("and back", await soon { live.other?.processIdentifier == pid }); live.switchOver(); check("in the first again", m.target == pid)
    }

    // The end, by the shortcut.
    let cost = live.cost
    m.shortcut(down: true); m.shortcut(down: false)
    check("the shortcut ends it", await soon { !m.inLive } && live.sign == nil && !room.isListening && m.phase == .typing && !m.panel.isVisible && m.job == nil)
    let e = History.shared.entries.first
    check("history has one entry, by its own name", History.shared.entries.count == past + 1 && e?.via == "live" && e?.steps.isEmpty == false && (e?.dollars ?? 0) > 0 && (e?.dollars ?? 0) >= cost.dollars, "\(String(describing: e))")
    check("without the words that were typed", e.map { "\($0.results) \($0.steps)" }?.contains("hello there") == false && e.map { "\($0)".contains("write") } == false, "\(String(describing: e))")
    check("it isn't something to run again, or to suggest", History.shared.entries.askedByPerson().contains { $0.via == "live" } == false)
    check("the last thing done can be undone", await soon { m.undo != nil } && m.undo?.run == e?.id)
    check("and everything else may start again", m.mayStart() && m.mayStart(.background))

    // Other ends.
    await begin(quiet: 1.5); _ = await listening()
    check("a quiet room ends it, and it says so", await soon(12) { !m.inLive && m.phase == .finished } && m.panel.isVisible && m.lines.count == 1, "\(m.lines)"); picture(m.panel.contentView, "\(dir)/live-over.png"); m.close()
    await begin(); _ = await listening(); server.hangUp()
    check("so does a lost line", await soon { !m.inLive && m.phase == .finished } && m.lines.last?.color == .red && live.sign == nil); m.close()
    await begin(); _ = await listening(); server.send(["type": "error", "error": ["type": "insufficient_quota", "code": "project_spend_limit_exceeded"]])
    check("a limit at the company ends it, and it says so", await soon { !m.inLive && m.phase == .finished } && m.lines.last?.text == Live.over(.limit)?.message && live.sign == nil, "\(m.lines)"); picture(m.panel.contentView, "\(dir)/live-limit.png"); m.close()
    server.stop(); let (stop, port) = try! Live.pretendAnswer("HTTP/1.1 429 Too Many Requests\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
    live.plan = { var p = Live.plan(); p.pretend(on: port, in: room); return p }; live.start()
    check("turned away before it began: it names what it can be", await soon { !m.inLive && m.phase == .finished } && m.lines.last?.text == Live.over(.turnedAway)?.message && live.sign == nil && !room.isListening, "\(m.lines)"); picture(m.panel.contentView, "\(dir)/live-turned-away.png"); m.close(); stop()
    await begin(); _ = await listening(); say("look", .does("d1", "look")); _ = await result("d1"); _ = await listening(); say("write nope", .does("d2", "type", ["id": number("Subject"), "text": "nope"])); _ = await soon { asks() != nil }; live.end()
    check("End in the middle of a question: it is gone, and nothing was done", await soon { !m.inLive && m.job == nil } && asks() == nil && !m.panel.isVisible && value("Subject") == "hello there")
    await begin(); _ = await listening(); await m.fromPhone(phone, ["t": "stop"])
    check("Stop on a phone while it listens: live voice ends, and the microphone is off", await soon { !m.inLive } && !room.isListening && live.sign == nil && m.phase == .typing && m.job == nil)
    await begin(); await m.fromPhone(phone, ["t": "stop"]); check("also while it still connects", await soon { !m.inLive } && !room.isListening && live.sign == nil)
    await m.fromPhone(phone, ["t": "stop"]); check("and with nothing under way it does nothing", m.phase == .typing && !m.panel.isVisible)
    await begin(); _ = await listening(); s.turn(false, live)
    check("turned off in Settings: it ends, and asks again next time", await soon { !m.inLive } && !Live.allowed && Preferences.liveAgreed.isEmpty); s.agree()
    await begin(); _ = await listening(); live.endNow(); check("quitting ends it at once", !m.inLive && !room.isListening && live.sign == nil)
    kill(pid, SIGTERM); m.close(); server.stop()

    // What it looks like.
    func render(_ v: some View, _ name: String) {
        for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
            let v = NSHostingView(rootView: v.background(Color(nsColor: .windowBackgroundColor))); v.frame = NSRect(origin: .zero, size: v.fittingSize)
            let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = v
            v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/\(name)-\(suffix).png")
        }
    }
    m.appName = "Mail"
    live.pretend(.listening, .init(tokens: 9000, dollars: 0.024), nil); render(LiveSign(m: m, live: live).padding(20), "live-sign")
    live.pretend(.hearing, .init(tokens: 9000, dollars: 0.31), finder); render(LiveSign(m: m, live: live).padding(20), "live-sign-switch")
    live.pretend(.talking, .init(tokens: 9000, dollars: 12.31), nil); m.appName = "Affinity Publisher 2"; render(LiveSign(m: m, live: live).padding(20), "live-sign-long")
    render(LiveTerms(yes: {}) {}, "live-terms")
    render(Form { LiveSection(m: m, s: s) }.formStyle(.grouped).frame(width: SettingsView.width, height: 640), "live-settings")
    Live.allow(false); render(Form { LiveSection(m: m, s: LiveSettings()) }.formStyle(.grouped).frame(width: SettingsView.width, height: 170), "live-settings-off")
    render(HistoryView(m: m).frame(width: 760, height: 520), "live-history")
    print("exit 0")
}
#endif
