#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// LORDMOUSE_SETUPONLY=undo LORDMOUSE_PID=<a small see-through app made for it>: Undo from every way in. It types and presses only in that app.
@MainActor func undoTest(_ m: Model, _ dir: String) async {
    guard let pid = ProcessInfo.processInfo.environment["LORDMOUSE_PID"].flatMap({ pid_t($0) }) else { print("FAIL no LORDMOUSE_PID"); return }
    func check(_ what: String, _ ok: Bool) { print(ok ? "ok  " : "FAIL", what, ok ? "" : "| \(m.lines.map(\.text)) | \(value("Subject") ?? "-") | \(m.undo?.what ?? "-")") }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<100 { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    func value(_ label: String) -> String? { find { $0("AXDescription") as? String == label || $0("AXTitle") as? String == label } }
    func shows(_ text: String) -> Bool { find { $0("AXRole") as? String == "AXStaticText" && $0("AXValue") as? String == text } != nil }
    func find(_ fits: ((String) -> CFTypeRef?) -> Bool) -> String? {
        var all = [AXUIElementCreateApplication(pid)], seen = 0
        while seen < all.count, seen < 400 {
            let e = all[seen]; seen += 1
            func get(_ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
            if fits(get), let v = get("AXValue") { return (v as? String) ?? (v as? NSNumber)?.stringValue }
            all += get("AXChildren") as? [AXUIElement] ?? []
        }
        return nil
    }
    let agents = Preferences.agents, provider = Preferences.provider
    defer { Preferences.agents = agents; Preferences.provider = provider }
    Preferences.agents = true; Preferences.provider = .onDevice; Model.pretend = true; m.refresh(); m.close(); History.shared.clear(); m.forgetRecent()
    func asks() -> Bool { if case .asking = m.phase { true } else { false } }
    /// In the test's window, whatever is in front.
    func ask(_ s: String) async { m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = s; m.submit(); _ = await soon { m.job == nil || asks() } }
    func settled() async { _ = await soon { m.job == nil }; try? await Task.sleep(for: .milliseconds(1700)) }

    check("nothing to undo at first", m.undo == nil)
    await ask("type See you at 6 in Subject"); await settled()
    check("typed, and the button is there", value("Subject") == "See you at 6" && m.canTakeBack)
    for (look, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] { m.panel.appearance = NSAppearance(named: look); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-undo-\(suffix).png") }
    m.panel.appearance = nil
    check("History knows which one it is", History.shared.entries.first?.id == m.undo?.run)
    let h = NSHostingView(rootView: HistoryView(m: m).frame(width: 760, height: 420).background(Color(nsColor: .windowBackgroundColor))), w = NSWindow(contentRect: .init(x: 0, y: 0, width: 760, height: 420), styleMask: [.titled], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: .aqua); w.contentView = h; h.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(400)); picture(h, "\(dir)/history-undo.png")
    check("the phone offers it first", (m.phoneState()["chips"] as? [String])?.first == Model.undoThat)
    m.takeBack(); await settled()
    check("the button takes it back", value("Subject") == "old words" && m.lastOutcomes.last?.ok == true && m.lastOutcomes.last?.english.hasPrefix("Took back") == true)
    check("and is gone then", !m.canTakeBack && m.undo == nil)
    picture(m.panel.contentView, "\(dir)/bar-undone.png")

    await ask("type Second in Subject"); await settled(); await ask("press Remind me"); await settled(); m.close()
    check("after the bar has closed, the menu still offers the last one", m.undo?.what == Said("Pressed \("Remind me")").text && !m.canTakeBack)
    await ask(Model.undoThat); await settled()
    check("said instead: it takes back the last one only", value("Remind me") == "0" && value("Subject") == "Second" && m.undo != nil)
    await ask(Model.undoThat); await settled()
    check("said again: the one before", value("Subject") == "old words" && m.undo == nil)

    await ask("type Three in Body, then press Large"); await settled()
    check("two steps", value("Body") == "One. Two.Three" && value("Large") == "1")
    await ask(Model.undoThat); await settled()
    check("both come back at once", value("Body") == "One. Two." && value("Small") == "1" && value("Large") == "0")
    // Through the app's own Undo, which now says it is about this.
    await ask("press Fett"); await settled()
    check("a menu command has the button too", shows("bold 1") && m.canTakeBack)
    m.takeBack(); await settled()
    check("and the app's own Undo reverses it, without a question", shows("bold 0") && m.lastOutcomes.last?.ok == true)
    // An Undo that says the same before and after could be about anything, so there is no button, and "undo that" asks.
    await ask("press Fett"); await settled(); await ask("press Weiter"); await settled()
    check("not sure: no button", shows("next") && !m.canTakeBack)
    await ask(Model.undoThat); _ = await soon { asks() }
    if case .asking(let q) = m.phase { check("and it asks first", q.detail?.isEmpty == false && !shows("bold 2")); try? await Task.sleep(for: .milliseconds(300)); picture(m.panel.contentView, "\(dir)/bar-undo-asks.png") } else { check("and it asks first", false) }
    m.answer(false); await settled(); check("a no changes nothing", m.lastOutcomes.last?.ok == false && shows("bold 1"))
    m.forgetRecent()

    await ask("type Mine in Subject"); await settled(); m.close()
    let agent = Task { await m.serve(["tool": "do", "request": "undo that", "client": "Test agent"], 901) }
    _ = await soon { asks() }; m.answer(true); let told = await agent.value
    check("an AI agent can't take back what the person asked for", (told["text"] as? String)?.contains("nothing of yours") == true && value("Subject") == "Mine"); await settled(); m.close()

    await ask("press Send"); _ = await soon { asks() }; m.answer(true); await settled()
    check("sent: no button", !m.canTakeBack)
    await ask(Model.undoThat); await settled()
    check("and it says it can't", m.lastOutcomes.last?.ok == false && m.lastOutcomes.last?.english.hasPrefix("I can’t take this back: Pressed Send.") == true && value("Subject") == "Mine")
    picture(m.panel.contentView, "\(dir)/bar-cannot.png")
    m.forgetRecent(); check("clearing History forgets it", m.undo == nil)
    m.close(); print("exit 0")
}
#endif
