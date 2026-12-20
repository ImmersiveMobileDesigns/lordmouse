#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// LORDMOUSE_SETUPONLY=workflows: blanks in a workflow, from every way in, and pictures of its editor. Presses nothing and opens nothing:
/// its one request looks in screen memory, which is off.
@MainActor func workflowTest(_ m: Model, _ dir: String) async {
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<100 { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    let were = Workflows.all, agents = Preferences.agents, provider = Preferences.provider, memory = Recall.on, free = UserDefaults.standard.bool(forKey: "links.free")
    defer { Workflows.all = were; Preferences.agents = agents; Preferences.provider = provider; Recall.on = memory; UserDefaults.standard.set(free, forKey: "links.free") }
    Preferences.agents = true; Preferences.provider = .onDevice; Recall.on = false; Model.pretend = true; Model.pretendLocked = false; m.refresh(); m.close(); History.shared.clear()
    let flow = Workflow(name: "Client search", steps: ["search my screen memory for {client}"])
    Workflows.all = [flow, Workflow(name: "Two blanks", steps: ["search my screen memory for {client} {month}"])]
    let question = Said("What should “\("client")” be?").text
    func last() -> History.Entry? { History.shared.entries.first }
    func ended() async -> Bool { await soon { m.job == nil } }
    func ran(_ request: String, _ step: String) -> Bool { last()?.request == request && last()?.steps == [step] }
    func shows(_ text: String) -> Bool { m.lines.contains { $0.text == text } }

    m.run(flow); _ = await ended()
    check("from the menu it asks for the blank", m.waiting && m.phase == .finished && shows(question) && m.thread)
    check("and a question alone isn't in History", History.shared.entries.isEmpty)
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-blank-\(suffix).png") }
    m.panel.appearance = nil
    m.text = "Acme"; m.submit(); _ = await ended()
    check("the answer goes in, and it runs", ran("Workflow: Client search with client: Acme", "search my screen memory for Acme") && !m.waiting)
    m.again(last()!.request); _ = await ended()
    check("Run Again does the same, and asks nothing", History.shared.entries.count == 2 && ran("Workflow: Client search with client: Acme", "search my screen memory for Acme")); m.close()

    m.run(flow); _ = await ended(); m.text = "never mind"; m.submit(); _ = await ended()
    check("“never mind” ends it", History.shared.entries.count == 2 && shows(Said("Cancelled.").text)); m.close()
    m.run(flow); _ = await ended(); m.close(); m.askAgain(); m.text = "search my screen memory for lunch"; m.submit(); _ = await ended()
    check("closed without an answer: the next request is only itself", last()?.request == "search my screen memory for lunch"); m.close()
    m.run(Workflows.all[1]); _ = await ended(); m.text = "Acme"; m.submit(); _ = await ended()
    check("two blanks: it asks for the second too", m.waiting && shows(Said("What should “\("month")” be?").text))
    m.text = "March"; m.submit(); _ = await ended()
    check("and then runs with both", last()?.steps == ["search my screen memory for Acme March"]); m.close()

    m.askAgain(); m.text = "run client search for Acme"; m.submit(); _ = await ended()
    check("said right away: no question", ran("Workflow: Client search with client: Acme", "search my screen memory for Acme")); m.close()
    m.askAgain(); m.text = "run client search for lunch, then open Notes"; m.submit(); _ = await ended()
    check("what goes in is never a second request", last()?.steps == ["search my screen memory for lunch, then open Notes"]); m.close()

    // A link: the question shows what it puts in.
    let url = URL(string: "lordmouse://run?workflow=Client%20search&client=Acme&nobody=x")!
    UserDefaults.standard.set(false, forKey: "links.free")
    let link = Task { await m.open(url) }
    _ = await soon { if case .asking = m.phase { return true }; return false }
    if case .asking(let q) = m.phase { check("a link's question shows what goes in the blank", q.detail == "client: Acme") } else { check("a link asks first", false) }
    try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-link-values.png")
    m.answer(true); await link.value; _ = await ended()
    check("and after a yes it runs", ran("Workflow: Client search with client: Acme", "search my screen memory for Acme")); m.close()
    // Several steps, the first of which closes something, are done one by one, and all that is left is kept. They are for LordMouse's own
    // window here, which it always refuses, so nothing is ever closed.
    let steps = "close this window and then press Remind me"
    m.askAgain(); m.target = getpid(); m.appName = "LordMouse"; m.text = steps; m.submit(); _ = await ended()
    check("steps done one by one are kept", m.lastOutcomes.last?.ok == false && m.left.latest()?.request == steps && m.left.latest()?.rest == ["close this window", "press Remind me"])
    m.forgetRecent(); check("and forgotten with History", m.left.latest() == nil); m.close()

    // What the person was typing comes back, whatever they say to the link.
    for yes in [false, true] {
        m.askAgain(); m.text = "buy milk"
        let link = Task { await m.open(url) }
        _ = await soon { if case .asking = m.phase { return true }; return false }
        m.answer(yes); await link.value; if yes { _ = await ended() }
        check("typed words are back after a \(yes ? "yes" : "no")", await soon { m.text == "buy milk" && m.panel.isVisible && m.job == nil }); m.close()
    }
    m.askAgain(); check("and only once", m.text.isEmpty); m.close()
    UserDefaults.standard.set(true, forKey: "links.free")
    await m.open(url); check("links allowed without asking: what they put in isn't the person's own words", m.run?.unchecked == true && m.run?.fromPerson == false); _ = await ended(); m.close()
    await m.open(URL(string: "lordmouse://run?workflow=Client%20search")!); _ = await ended()
    check("a link without it: the person is asked", m.waiting && shows(question)); m.close()

    // The phone that started it is asked, and only its own answer counts.
    func phone(_ id: String) -> Relay.Phone { try! JSONDecoder().decode(Relay.Phone.self, from: Data(#"{"id":"\#(id)","name":"Test phone","pub":"AAAA","added":0}"#.utf8)) }
    let paired = (Relay.on, Relay.phones); (Relay.on, Relay.phones) = (true, [phone("a"), phone("b")]); defer { (Relay.on, Relay.phones) = paired }
    let n = History.shared.entries.count
    await m.fromPhone(phone("a"), ["t": "do", "request": "Client search"]); _ = await ended()
    check("a phone is asked on the phone", (m.phoneState()["lines"] as? [[String: Any]])?.last?["text"] as? String == question && !m.waiting && History.shared.entries.count == n)
    await m.fromPhone(phone("a"), ["t": "do", "request": "Acme"]); _ = await ended()
    check("and its answer goes in", last()?.steps == ["search my screen memory for Acme"])
    await m.fromPhone(phone("a"), ["t": "do", "request": "Client search"]); _ = await ended()
    await m.fromPhone(phone("a"), ["t": "do", "request": "search my screen memory for lunch"]); _ = await ended()
    check("a suggestion tapped on the phone is a request too", last()?.request == "search my screen memory for lunch")
    await m.fromPhone(phone("a"), ["t": "do", "request": "Client search"]); _ = await ended()
    await m.fromPhone(phone("a"), ["t": "stop"]); await m.fromPhone(phone("a"), ["t": "do", "request": "search my screen memory for soup"]); _ = await ended()
    check("Stop on the phone ends the question", last()?.request == "search my screen memory for soup")
    await m.fromPhone(phone("a"), ["t": "do", "request": "Client search"]); _ = await ended()
    await m.fromPhone(phone("b"), ["t": "do", "request": "search my screen memory for tea"]); _ = await ended()
    check("another phone's words are a request of their own", last()?.request == "search my screen memory for tea"); m.close()

    // The question goes while LordMouse finds out whether it may use the app in front. The answer alone is no request.
    await m.fromPhone(phone("a"), ["t": "do", "request": "Client search"]); _ = await ended()
    Model.refuses = { _ in Thread.sleep(forTimeInterval: 1); return nil }
    let had = History.shared.entries.count, late = Task { await m.fromPhone(phone("a"), ["t": "do", "request": "Globex"]) }
    try? await Task.sleep(for: .milliseconds(300)); m.askAgain(); m.close(); await late.value; Model.refuses = nil
    check("an answer to a question that has gone does nothing", m.job == nil && History.shared.entries.count == had); m.close()

    // Nobody is there to answer these, so they learn what was missing.
    let agent = Task { await m.serve(["tool": "do", "request": "run client search", "client": "Test agent"], 900) }
    _ = await soon { if case .asking = m.phase { return true }; return false }; m.answer(true)
    let told = await agent.value
    check("an agent learns what is missing", told["ok"] as? Bool == false && (told["text"] as? String)?.contains("needs to know: client") == true && !m.waiting); m.close()
    let siri = await m.fromSiri("run client search")
    check("so does Siri", siri.contains("client") && !m.waiting); m.close()
    m.run(flow, countdown: 10); let quick = await soon { m.job == nil }
    check("on a schedule it says so at once, and not again", quick && m.lastOutcomes.last?.english.contains("usual answer") == true && Workflows.all[0].lastRun != nil); m.close()

    // A schedule: Stop in the countdown skips this time, and only this time.
    var timed = Workflow(name: "Soup", steps: ["search my screen memory for soup"], schedule: .init(repeats: .daily, hour: 9, minute: 0))
    Workflows.all = [timed]
    m.run(timed, countdown: 10); _ = await soon { m.current.contains("Soup") }; m.stop(); _ = await ended()
    check("Stop in the countdown skips it, and it isn't due again", last()?.via == "scheduled" && last()?.steps.isEmpty == true && Workflows.all[0].lastRun != nil && Workflows.firstDue(since: .distantPast) == nil); m.close()
    let before = History.shared.entries.count
    Workflows.all = [timed]; m.run(timed, countdown: 10); _ = await soon { m.current.contains("Soup") }; timed.steps = ["search my screen memory for tea"]; Workflows.all = [timed]; _ = await ended()
    check("changed during the countdown: nothing runs, and nothing is written down", History.shared.entries.count == before && m.phase == .typing && Workflows.all[0].lastRun == nil)
    m.run(timed); _ = await ended()
    check("picked by the person, it says so", last()?.via == "workflow"); m.close()

    let shown = Workflow(name: "Client report", steps: ["open Notes", "search for {client}", "type {client}: {month}", "expect “Saved”"])
    var daily = shown; daily.schedule = .init(repeats: .weekdays, hour: 9, minute: 0)
    let usual = Workflow(name: "Is it up?", steps: ["open {website=apple.com}", "expect “{words=Apple}”"], schedule: .init(repeats: .daily, hour: 9, minute: 0))
    Workflows.all = [shown, usual, flow]
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        render(WorkflowsView(m: m).frame(width: 600, height: 420), "workflows-\(suffix)", look)
        render(WorkflowEditor(flow: shown, done: { _ in }, delete: {}), "workflow-editor-\(suffix)", look)
    }
    render(WorkflowEditor(flow: daily, done: { _ in }, delete: {}), "workflow-editor-schedule", .aqua)
    render(WorkflowEditor(flow: usual, fromFile: true, done: { _ in }, delete: {}), "workflow-editor-file", .aqua)
    print("exit 0")

    func render(_ v: some View, _ name: String, _ look: NSAppearance.Name) {
        let h = NSHostingView(rootView: v), w = NSWindow(contentRect: .init(origin: .zero, size: h.fittingSize), styleMask: [.titled], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = h; h.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3)); picture(h, "\(dir)/\(name).png")
    }
}
#endif
