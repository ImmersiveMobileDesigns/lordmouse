#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=phone: what a phone may do here, and letting one in. Nothing connects, and the phones are made up.
/// Presses nothing and opens nothing: its one request looks in screen memory, which is off.
@MainActor func phoneTest(_ m: Model, _ dir: String) async {
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<80 { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    func question() -> Engine.Question? { if case .asking(let q) = m.phase { q } else { nil } }
    let were = (Relay.on, Relay.phones, Preferences.agents, Preferences.provider, Recall.on)
    defer { Model.pretend = nil; Model.pretendLocked = nil; (Relay.on, Relay.phones, Preferences.agents, Preferences.provider, Recall.on) = were }
    func phone(_ id: String, _ name: String = "Test phone") -> Relay.Phone { try! JSONDecoder().decode(Relay.Phone.self, from: Data(#"{"id":"\#(id)","name":"\#(name)","pub":"AAAA","added":0}"#.utf8)) }
    let a = phone("a"), b = phone("b")
    Relay.on = true; Relay.phones = [a, b]; Preferences.agents = true; Preferences.provider = .onDevice; Recall.on = false
    Model.pretend = true; Model.pretendLocked = false; m.refresh(); m.close()
    var told: [String] = []
    m.relay.said = { o, _ in told.append(o["text"] as? String ?? o["t"] as? String ?? "") }
    let ask = "search my screen memory for lunch"
    func shown() -> [String: Any]? { m.phoneState()["question"] as? [String: Any] }

    Model.pretendLocked = true
    await m.fromPhone(a, ["t": "do", "request": ask])
    check("a locked Mac: the phone is told, and nothing starts", told == [Model.isLocked] && m.job == nil)
    let siri = await m.fromSiri(ask); check("so is Siri", siri == Model.isLocked && m.job == nil)
    let agent = await m.serve(["tool": "do", "request": ask, "client": "Test agent"], 900)
    check("and an agent, with no question nobody sees", agent["ok"] as? Bool == false && question() == nil)
    Model.pretendLocked = false; told = []

    m.askAgain(); m.text = "buy milk and"; await m.fromPhone(a, ["t": "do", "request": ask])
    check("words begun in the bar stay", m.text == "buy milk and" && m.job == nil && told.count == 1); m.close(); told = []
    await m.fromPhone(a, ["t": "do", "request": "search my screen memory\nfor lunch"]); _ = await soon { m.job == nil }
    check("a request with a Return in it is one line", History.shared.entries.first?.request == ask); m.close()

    // Finding out whether an app is off limits takes a while in a browser with a lot in it. Everything else goes on.
    do {
        let no = Said(verbatim: "LordMouse stays out of bank.example.")
        /// The longest that nothing else got its turn, in seconds.
        func waiting(_ go: () async -> Void) async -> Double {
            var most = 0.0, last = Date()
            let beat = Task { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)); most = max(most, Date().timeIntervalSince(last)); last = Date() } }
            await go(); try? await Task.sleep(for: .milliseconds(60)); beat.cancel(); return most
        }
        defer { Model.refuses = nil }
        for off in [true, false] {
            Model.refuses = { _ in Thread.sleep(forTimeInterval: 1.5); return off ? no : nil }; told = []
            let had = History.shared.entries.count, still = await waiting { await m.fromPhone(a, ["t": "do", "request": ask]) }
            if off {
                check("a slow browser: the panel doesn't stand still (\(Int(still * 1000)) ms)", still < 1)
                check("and off limits stays off limits", told.filter { $0 != "state" } == [no.text] && m.job == nil)
            }
            else { check("and what it may do is done", await soon { m.job == nil && History.shared.entries.count == had + 1 } && still < 1); m.close() }
        }
        let entries = History.shared.entries.count
        for (what, change) in [("a stop", { await m.fromPhone(a, ["t": "stop"]) }), ("the phone removed", { Relay.phones = [b] }), ("the Mac locked", { Model.pretendLocked = true }), ("words begun in the bar", { m.askAgain(); m.text = "buy milk" })] as [(String, () async -> Void)] {
            let asked = Task { await m.fromPhone(a, ["t": "do", "request": ask]) }
            try? await Task.sleep(for: .milliseconds(300)); await change(); await asked.value
            check("\(what) meanwhile: it doesn't begin", m.job == nil && History.shared.entries.count == entries)
            Relay.phones = [a, b]; Model.pretendLocked = false; m.close()
        }
        // An agent asks while the person begins something: theirs goes on, untouched.
        let status = await waiting { check("(an agent is told what is in front)", await m.serve(["tool": "status", "client": "Test agent"], 903)["ok"] as? Bool == true) }
        check("nor does it stand still for an agent", status < 1)
        let visit = Task { await m.serve(["tool": "do", "request": ask, "client": "Test agent"], 903) }
        try? await Task.sleep(for: .milliseconds(300)); var ends = false
        m.pretendTask(Run()) { while !ends { try? await Task.sleep(for: .milliseconds(20)) }; return [.worked("Done")] }
        let mine = m.job, answer = await visit.value
        check("the person begins something meanwhile: the agent has to wait", answer["ok"] as? Bool == false && (answer["text"] as? String)?.contains("busy") == true && m.job == mine && question() == nil)
        ends = true; _ = await soon { m.job == nil }; m.close(); told = []

        // The same for an agent that was let in before.
        Model.refuses = nil
        func agent(_ client: Int, _ tool: String = "do", _ name: String = "Test agent") async -> [String: Any] { await m.serve(["tool": tool, "request": ask, "client": name], client) }
        let hello = Task { await agent(910, "history") }; _ = await soon { question() != nil }; m.answer(true); _ = await hello.value
        Model.refuses = { _ in Thread.sleep(forTimeInterval: 1.5); return nil }
        let count = History.shared.entries.count
        for (what, stops) in [("lordmouse stop", { check("it says it stopped", await agent(911, "stop", "Terminal")["ok"] as? Bool == true) }), ("the agent's own stop", { _ = await agent(910, "stop") }),
                              ("Stop on the phone", { await m.fromPhone(a, ["t": "stop"]) }), ("Stop on the Mac", { m.phase = .working; m.stop() })] as [(String, () async -> Void)] {
            let asked = Task { await agent(910) }
            try? await Task.sleep(for: .milliseconds(300)); await stops(); let r = await asked.value
            check("\(what) meanwhile: an agent's request doesn't begin", r["ok"] as? Bool == false && m.job == nil && m.phase != .working && History.shared.entries.count == count); m.close()
        }
        let still = Task { await agent(910) }
        try? await Task.sleep(for: .milliseconds(300)); m.phase = .finished; m.stop(); _ = await still.value
        check("closing an old result is no stop: it goes on", History.shared.entries.count == count + 1); m.close()
        let other = Task { await agent(910) }
        try? await Task.sleep(for: .milliseconds(300)); let none = await agent(912, "stop", "Another agent"); let went = await other.value["ok"] as? Bool
        check("another agent can't stop it", none["ok"] as? Bool == false && History.shared.entries.count == count + 2 && went != nil); m.close()
        let off = Task { await agent(910) }
        try? await Task.sleep(for: .milliseconds(300)); Preferences.agents = false; m.updateBridge(); let r = await off.value["text"] as? String
        check("agents turned off meanwhile: it doesn't begin, and nobody is asked", r?.contains("turned off") == true && question() == nil && m.job == nil); Preferences.agents = true; m.close()
        // Two new ones. A no to the first is a no to the second, which was on its way.
        let one = Task { await agent(920, "do", "One") }; try? await Task.sleep(for: .milliseconds(900)); let two = Task { await agent(921, "do", "Two") }
        _ = await soon { question() != nil }; m.answer(false); _ = await one.value; let second = await two.value["text"] as? String
        check("a no counts for the agent that was on its way", second?.contains("two minutes") == true && question() == nil); m.close(); told = []
        Model.refuses = nil; m.forgetRefusal()
    }

    // An agent whose request runs. It hangs up, or agents are turned off: that ends. Nobody else's does.
    func works(_ r: Run) { m.pretendTask(r) { while !Task.isCancelled { try? await Task.sleep(for: .milliseconds(20)) }; return [.stopped] } }
    works(Run(agent: 930)); m.gone(931); try? await Task.sleep(for: .milliseconds(100)); check("another agent hangs up: the task goes on", m.job?.isCancelled == false)
    m.gone(930); check("the one who asked hangs up: it stops", await soon { m.job == nil }); m.close()
    works(Run()); m.gone(930); Preferences.agents = false; m.updateBridge(); try? await Task.sleep(for: .milliseconds(100))
    check("the person's own task goes on, also when agents are turned off", m.job?.isCancelled == false); Preferences.agents = true; m.stop(); _ = await soon { m.job == nil }; m.close()
    works(Run(agent: 930)); Preferences.agents = false; m.updateBridge(); check("agents turned off: an agent's task stops", await soon { m.job == nil }); Preferences.agents = true; m.close()
    // Before it was let in, and while it waits for something to show up.
    func visit(_ c: Int, _ req: [String: Any]) -> Task<[String: Any], Never> { Task { await m.serve(req.merging(["client": "Test agent"]) { a, _ in a }, c) } }
    let new = visit(940, ["tool": "do", "request": ask]); _ = await soon { question() != nil }; m.gone(940)
    let told1 = await new.value["text"] as? String
    check("it hangs up while the person is asked about it: the question goes, and nobody said no", told1?.contains("Stopped") == true && question() == nil && m.job == nil)
    let watching = visit(941, ["tool": "wait", "condition": "“never to be seen”", "timeout_seconds": 60])
    check("so another one may ask", await soon { question() != nil }); m.answer(true); try? await Task.sleep(for: .milliseconds(700))
    let halt = await m.serve(["tool": "stop", "client": "Another agent"], 942); check("another agent can't end its waiting", halt["ok"] as? Bool == false)
    let halted = await m.serve(["tool": "stop", "client": "Test agent"], 941)
    let end = await watching.value["text"] as? String
    // One window of an app cancels its own request. Another window's goes on, also with the same key.
    works(Run(agent: 950, agentID: "app")); let far = await m.serve(["tool": "stop", "client": "Terminal", "of": 7], 951)
    check("a cancel stops nothing on another line", far["ok"] as? Bool == false && m.job?.isCancelled == false)
    let near = await m.serve(["tool": "stop", "client": "Test agent", "of": 7], 950); check("and its own request on this one", near["ok"] as? Bool == true); _ = await soon { m.job == nil }; m.close()
    _ = await m.serve(["tool": "stop", "client": "Test agent", "of": 5], 952)
    let late = await visit(952, ["tool": "do", "request": ask, "n": 5]).value["text"] as? String; check("a cancel that came first still counts", late?.contains("Stopped") == true && question() == nil)
    m.gone(953); let ghost = await visit(953, ["tool": "do", "request": ask, "n": 1]).value["text"] as? String; check("and so does hanging up", ghost?.contains("Stopped") == true && question() == nil)
    let twice = visit(954, ["tool": "do", "request": ask]); _ = await soon { question() != nil }; m.gone(954); _ = await twice.value
    let third = await visit(955, ["tool": "do", "request": ask]).value["text"] as? String
    check("asked in vain twice: agents rest, as after a no", third?.contains("two minutes") == true && question() == nil)
    check("its own stop does", halted["ok"] as? Bool == true && end == "Stopped."); m.forgetRefusal(); m.close(); told = []

    // A spoken conversation that goes on by itself, with nobody at the Mac.
    m.pretendTalking(); await m.fromPhone(a, ["t": "stop"]); check("Stop on the phone ends a conversation", !m.talking && m.job == nil && !m.panel.isVisible)
    told = []; await m.fromPhone(a, ["t": "do", "request": String(repeating: "word ", count: 500)])
    check("a request that is too long says so", told.count == 1 && m.job == nil); told = []

    // A question of a phone's own task, which runs for as long as the question waits.
    func begin(_ q: Engine.Question, _ r: Run) { m.pretendTask(r) { _ = await m.ask(q); return [.worked("Done")] } }
    begin(.init(action: "Press \("Send")", app: "Mail", frame: .zero), Run(phone: "a")); _ = await soon { question() != nil }
    let id = shown()?["id"] as? Int ?? 0
    check("the phone sees it, with a number that no earlier run used", id > 1_700_000_000_000)
    await m.fromPhone(a, ["t": "answer", "q": 1, "yes": true]); try? await Task.sleep(for: .milliseconds(100))
    check("a yes to an older question does nothing", question() != nil)
    await m.fromPhone(a, ["t": "answer", "q": id, "yes": true]); check("and one to this one counts", await soon { m.job == nil }); m.close(); told = []
    begin(.init(action: "Type this", app: "Mail", frame: .zero, detail: String(repeating: "x", count: 4001)), Run(phone: "a")); _ = await soon { question() != nil }
    await m.fromPhone(a, ["t": "answer", "q": shown()?["id"] as? Int ?? 0, "yes": true]); try? await Task.sleep(for: .milliseconds(100))
    check("too long to see whole: no yes from the phone, and it is told", question() != nil && told.count == 1)
    await m.fromPhone(a, ["t": "answer", "q": shown()?["id"] as? Int ?? 0, "yes": false]); check("but a no counts", await soon { m.job == nil }); m.close()

    begin(.init(action: "Press \("Send")", app: "Mail", frame: .zero), Run(phone: "a")); _ = await soon { question() != nil }
    let job = m.job
    Relay.phones = [a]; try? await Task.sleep(for: .milliseconds(100)); check("another phone removed: the task goes on", job?.isCancelled == false && question() != nil)
    Relay.phones = []; check("this one removed: its task ends", await soon { job?.isCancelled == true && m.job == nil }); m.close()
    Relay.phones = [a]

    // Letting one in. It isn't really waiting at the relay, so a yes only says that it has to scan again.
    m.askAgain(); m.text = "buy milk"; m.door.knock(phone("new", "New phone")); try? await Task.sleep(for: .milliseconds(300))
    check("a new phone waits while the person types", question() == nil && m.phoneWaits == "New phone" && m.text == "buy milk")
    check("and an update waits with its restart", !m.isIdle && !m.busy); m.close()
    check("and is asked about then", await soon { question()?.action == Said("Let “\("New phone")” control this Mac").text && question()?.detail?.count == 4 })
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-phone-\(suffix).png") }
    m.panel.appearance = nil
    check("under LordMouse's own name", m.appName == "LordMouse")
    check("a phone hears only that something is asked", shown() == nil && m.phoneState()["phase"] as? String == "asking" && m.phoneState()["now"] as? String == String(localized: "LordMouse is asking something on your Mac."))
    await m.fromPhone(a, ["t": "stop"]); m.woke("yes"); try? await Task.sleep(for: .milliseconds(100)); check("and can't end it, and a spoken yes doesn't count", question() != nil)
    m.door.withdraw(); check("a new code: the question goes", await soon { question() == nil && m.phoneWaits == nil })

    // An agent that was told no.
    let first = Task { await m.serve(["tool": "do", "request": ask, "client": "Test agent"], 901) }
    _ = await soon { question() != nil }; check("nor does a phone let an agent in", shown() == nil)
    m.answer(false); let no = await first.value["text"] as? String
    let again = await m.serve(["tool": "do", "request": ask, "client": "Another agent"], 902)["text"] as? String
    check("a no lasts for two minutes, for every agent", no == "The person said no." && again?.contains("two minutes") == true && question() == nil)

    let s = SettingsModel(); m.phoneLink = .unreadable; m.phoneWaits = "New phone"
    let h = NSHostingView(rootView: SettingsView(m: m, s: s).connections.frame(width: 620, height: 640)), w = NSWindow(contentRect: .init(x: 0, y: 0, width: 620, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = h; h.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(300)); picture(h, "\(dir)/settings-phone.png")
    m.phoneLink = .off; m.phoneWaits = nil; print("exit 0")
}
#endif
