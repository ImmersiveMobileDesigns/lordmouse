#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=drawing: draws over an app that nobody sees (LORDMOUSE_PID, a small practice app of ours):
/// that it moves along, hides, comes back and goes away. Nothing of it is on screen.
/// With LORDMOUSE_ASKAI, only puts these questions (one a line) to the person's own Claude plan and says what it drew.
@MainActor func drawingTest(_ m: Model, _ dir: String) async {
    guard let pid = ProcessInfo.processInfo.environment["LORDMOUSE_PID"].flatMap({ pid_t($0) }) else { print("FAIL no LORDMOUSE_PID"); return }
    let d = m.drawings
    func check(_ what: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { print(ok ? "ok  " : "FAIL", what, ok ? "" : "| \(m.lines.map(\.text)) | \(d.all.count) \(d.inView) | \(more())") }
    func soon(_ s: Double = 5, _ done: () -> Bool) async -> Bool { for _ in 0..<Int(s * 20) { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    func get(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    func find(_ role: String, _ title: String? = nil) -> AXUIElement? {
        var all = [AXUIElementCreateApplication(pid)], seen = 0
        while seen < all.count, seen < 400 { let e = all[seen]; seen += 1; if get(e, "AXRole") as? String == role, title == nil || get(e, "AXTitle") as? String == title { return e }; all += get(e, "AXChildren") as? [AXUIElement] ?? [] }
        return nil
    }
    func place(_ e: AXUIElement) -> CGRect {
        var p = CGPoint.zero, s = CGSize.zero
        if let v = get(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }; if let v = get(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
        return CGRect(origin: p, size: s)
    }
    /// The middle of what is drawn round something.
    func middle(_ n: Int = 0) -> CGPoint { let p = d.layout.marks.indices.contains(n) ? d.layout.marks[n].lines.flatMap { $0 } : []; let x = p.map(\.x), y = p.map(\.y); return CGPoint(x: ((x.min() ?? 0) + (x.max() ?? 0)) / 2, y: ((y.min() ?? 0) + (y.max() ?? 0)) / 2) }
    func isOn(_ e: AXUIElement?, _ n: Int = 0) -> Bool { guard let r = e.map(place) else { return false }; return hypot(middle(n).x - r.midX, middle(n).y - r.midY) < 3 }
    let agents = Preferences.agents, provider = Preferences.provider, bar = (UserDefaults.standard.object(forKey: "panel.x"), UserDefaults.standard.object(forKey: "panel.y"))
    defer { Preferences.agents = agents; Preferences.provider = provider; UserDefaults.standard.set(bar.0, forKey: "panel.x"); UserDefaults.standard.set(bar.1, forKey: "panel.y") }
    Preferences.agents = true; Preferences.provider = .onDevice; Model.pretend = true; m.refresh(); m.close(); m.forgetRecent()
    Drawing.onlyWindows(of: [pid, getpid()])
    func ask(_ s: String) async { m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = s; m.submit(); _ = await soon { m.job == nil } }
    if let questions = ProcessInfo.processInfo.environment["LORDMOUSE_ASKAI"] {
        Preferences.provider = .claudeCode; m.refresh()
        for q in questions.split(separator: "\n").map(String.init) {
            var most: [String] = []
            m.askAgain(); m.target = pid; m.appName = "Doc"; m.text = q; m.submit()
            _ = await soon(35) { let now = d.all.map { "\($0.shape) \($0.color) “\($0.words)” at \(Int($0.thing.midX)),\(Int($0.thing.midY))" }; if now.count >= most.count, !now.isEmpty { most = now }; return m.job == nil }
            print("asked:", q, "\n  drew:", most, "\n  still there:", d.all.count, "in view:", d.inView, "\n  answer:", m.lastOutcomes.map(\.english), m.job == nil ? "" : "(still working)")
            if m.job != nil { m.stop(); _ = await soon { m.job == nil } }
        }
        return
    }
    guard let window = find("AXWindow"), let save = find("AXButton", "Save"), let row = find("AXButton", "Row 3"), let scroll = find("AXScrollBar") else { print("FAIL no window"); return }
    func move(_ x: Double, _ y: Double) { var p = CGPoint(x: x, y: y); AXUIElementSetAttributeValue(window, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!) }

    await ask("circle Save")
    check("a circle round the button", d.all.count == 1 && d.inView && isOn(save), "\(middle()) \(place(save))")
    check("it says so", m.lastOutcomes.last?.english == "Marked Save on the screen." && m.phase == .finished)
    check("clicks go through it, but not through the ✕", d.windows.count == NSScreen.screens.count && d.windows.allSatisfy(\.ignoresMouseEvents) && d.clearButton?.isVisible == true && !place(save).intersects(d.layout.clear ?? .infinite))
    try? await Task.sleep(for: .milliseconds(700)); check("it stays", d.inView && isOn(save))
    let from = place(window).origin; move(from.x + 120, from.y - 40)
    check("the window moves: gone for a moment", await soon(1) { !d.inView }); check("then back where the button is now", await soon { d.inView } && isOn(save) && abs(place(window).minX - from.x - 120) < 2, "\(middle()) \(place(save))")

    let over = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: .borderless, backing: .buffered, defer: false)
    over.isReleasedWhenClosed = false; over.alphaValue = 0; over.ignoresMouseEvents = true; over.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    if let f = Ring.cocoa(place(save).insetBy(dx: -50, dy: -50)) { over.setFrame(f, display: false) }; over.orderFrontRegardless()
    check("another window over it hides it", await soon { !d.inView } && d.all.count == 1); over.orderOut(nil); check("and it is back when that goes", await soon { d.inView } && isOn(save))

    await ask("circle Row 3, then draw a blue box around Row 5")
    check("two together, and the first one before them is gone", d.all.count == 2 && isOn(row) && isOn(find("AXButton", "Row 5"), 1), "\(d.layout.marks.count)")
    AXUIElementSetAttributeValue(scroll, "AXValue" as CFString, 0.05 as CFNumber)
    check("the list scrolls a little: they go along", await soon(1) { !d.inView } ? await soon { d.inView } && isOn(row, 0) : false, "\(middle()) \(place(row))")
    AXUIElementSetAttributeValue(scroll, "AXValue" as CFString, 1.0 as CFNumber)
    check("scrolled out of view they are hidden", await soon { !d.inView } && d.all.count == 2); try? await Task.sleep(for: .milliseconds(600)); check("and stay so", !d.inView && d.all.count == 2)
    AXUIElementSetAttributeValue(scroll, "AXValue" as CFString, 0.0 as CFNumber)
    check("scrolled back, they are there again", await soon { d.inView } && isOn(row))
    await ask("circle Row 35"); let far = find("AXButton", "Row 35")
    check("one that is out of view: scrolled to it, or it says so", d.all.isEmpty ? m.lastOutcomes.last?.ok == false : d.inView && isOn(far), "\(m.lastOutcomes)"); print("     ", d.all.isEmpty ? m.lastOutcomes.last?.english ?? "-" : "scrolled")

    await ask("circle Save"); await ask("press Row 1"); check("the next thing done takes it away", d.all.isEmpty && d.windows.isEmpty && d.clearButton == nil && m.lastOutcomes.last?.ok == true)
    await ask("circle Save"); d.press(); check("so does the ✕", d.all.isEmpty && d.windows.isEmpty)
    await ask("circle Save"); m.close(); check("and closing the bar", d.all.isEmpty)
    await ask("circle Save"); await ask("clear the drawing"); check("and asking for it", d.all.isEmpty && m.lastOutcomes.last?.english == "The drawing is gone.")
    await ask("circle Save"); await ask(Model.undoThat); check("“Undo that” too, when nothing else was done", d.all.isEmpty && m.lastOutcomes.last?.english == "The drawing is gone.")
    await ask("circle Banana"); check("nothing by that name, nothing drawn", d.all.isEmpty && m.lastOutcomes.last?.ok == false)
    await ask("circle Save"); m.begin(); check("opening the bar leaves it: the next question may be about it", d.all.count == 1); m.stop(); check("Esc takes it away", d.all.isEmpty)
    await ask("circle Save"); d.leave(after: 0.3); check("and it goes by itself", await soon(2) { d.all.isEmpty })

    // LordMouse's own bar isn't in the way, and is remembered where the person put it.
    if let f = Ring.cocoa(place(save)) {
        UserDefaults.standard.set(f.midX - 200, forKey: "panel.x"); UserDefaults.standard.set(f.midY - 40, forKey: "panel.y")
        await ask("circle Save"); _ = await soon(2) { !m.panel.frame.intersects(f) }
        check("the bar makes room", d.inView && !m.panel.frame.intersects(f) && UserDefaults.standard.double(forKey: "panel.x") == f.midX - 200, "\(m.panel.frame) \(f)")
        check("and nothing is written under it", d.layout.clear.flatMap(Ring.cocoa).map { !$0.intersects(m.panel.frame) } == true)
        m.close()
    }
    // An agent can ask for it too, in this app and not in the one the person is in.
    Model.front = pid
    let agent = Task { await m.serve(["tool": "do", "request": "circle Send", "client": "Test agent"], 900) }
    _ = await soon { if case .asking = m.phase { return true }; return false }; m.answer(true)
    let told = await agent.value
    check("an agent is told how it went", told["ok"] as? Bool == true && (told["text"] as? String)?.contains("Marked Send on the screen.") == true && d.all.count == 1 && isOn(find("AXButton", "Send")), "\(told)"); Model.front = nil; m.close()
    await ask("draw a red arrow to Send saying “press this”")
    check("an arrow with a few words", d.layout.marks.first?.lines.count == 2 && d.layout.marks.first?.label != nil && d.layout.marks.first?.color == .red)
    kill(pid, SIGTERM); check("its app quits: nothing is left", await soon { d.all.isEmpty && d.windows.isEmpty }); m.close()

    // What it looks like, over a made-up window.
    let size = CGSize(width: 620, height: 420)
    func thing(_ x: Double, _ y: Double, _ w: Double, _ h: Double = 26) -> CGRect { CGRect(x: x, y: y, width: w, height: h) }
    let title = thing(40, 40, 180), field = thing(40, 100, 300), save2 = thing(480, 360, 100), send = thing(40, 360, 100), total = thing(420, 180, 90)
    let scene = d.scene([Drawing(.circle, on: save2, words: "Press this one"), Drawing(.underline, on: title, words: "The name", color: .red), Drawing(.box, on: field, color: .blue), Drawing(.arrow, on: total, words: "What you pay", color: .green),
                         Drawing(.ink, points: [CGPoint(x: 90, y: 340), CGPoint(x: 180, y: 250), CGPoint(x: 260, y: 300), CGPoint(x: 330, y: 220)], color: .purple), Drawing(.text, on: thing(200, 380, 10, 10), words: "Nothing to do here", color: .white)], in: size)
    for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        let v = NSHostingView(rootView: ZStack(alignment: .topLeading) {
            Color(nsColor: .windowBackgroundColor)
            ForEach([("Invoice for October", title), ("Studio Ltd", field), ("Save", save2), ("Send", send), ("€ 240.00", total)], id: \.0) { n, r in
                Text(verbatim: n).frame(width: r.width, height: r.height).background(.quaternary, in: RoundedRectangle(cornerRadius: 6)).position(x: r.midX, y: r.midY)
            }
            scene
        }.frame(width: size.width, height: size.height))
        v.frame = NSRect(origin: .zero, size: size)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = v
        v.layoutSubtreeIfNeeded(); try? await Task.sleep(for: .milliseconds(200)); picture(v, "\(dir)/drawing-\(name).png")
    }
    print("exit 0")
}
#endif
