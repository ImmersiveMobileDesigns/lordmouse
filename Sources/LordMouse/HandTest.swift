#if DEBUG
import AppKit
import LordMouseCore

/// LORDMOUSE_SETUPTEST=dir LORDMOUSE_SETUPONLY=hands: what goes by the real pointer and keys, on windows that nobody sees (LORDMOUSE_PID is a small practice
/// app of ours, LORDMOUSE_COVER another one that covers it): the panel makes room, a drag onto another app's window is refused, and a held key lets go when a box opens.
/// Nothing is sent to the whole Mac. Each event goes to what is in front at its spot here, LordMouse's panel among them, so the person's pointer, keys and windows stay theirs.
@MainActor func handTest(_ m: Model, _ dir: String) async -> Bool {
    let env = ProcessInfo.processInfo.environment
    guard let pid = env["LORDMOUSE_PID"].flatMap({ pid_t($0) }), let other = env["LORDMOUSE_COVER"].flatMap({ pid_t($0) }) else { print("FAIL no LORDMOUSE_PID or LORDMOUSE_COVER"); return false }
    guard AXIsProcessTrusted() else { print("FAIL the app that started this isn't allowed under Accessibility"); return false }
    // They come with the command, so none of the person's own is changed, also when this is broken off.
    guard Preferences.ask == .never, Preferences.provider == .onDevice, !m.practice else { print("FAIL run this with -ask never -ai.provider onDevice -practice NO"); return false }
    setvbuf(stdout, nil, _IOLBF, 0)      // what it printed is kept if it hangs
    let desk = Desk(pid, other)
    var good = true, moves: [Bool] = []
    func check(_ what: String, _ ok: Bool, _ more: @autoclosure () -> String = "") { good = good && ok; print(ok ? "ok  " : "FAIL", what, ok ? "" : "\(kill(pid, 0) == 0 && kill(other, 0) == 0 ? "" : "| ITS APP IS GONE ")| \(more()) | \(desk.all.map(\.words)) | \(moves)") }
    func soon(_ s: Double = 5, _ done: () -> Bool) async -> Bool { let end = Date().addingTimeInterval(s); while Date() < end { if done() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return done() }
    func rest(_ ms: Int) async { try? await Task.sleep(for: .milliseconds(ms)) }
    func get(_ e: AXUIElement, _ n: String) -> CFTypeRef? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
    func find(_ name: String, in app: pid_t? = nil) -> AXUIElement? {
        var all = [AXUIElementCreateApplication(app ?? pid)], seen = 0
        while seen < all.count, seen < 400 { let e = all[seen]; seen += 1; if ["AXTitle", "AXDescription", "AXValue"].contains(where: { get(e, $0) as? String == name }) { return e }; all += get(e, "AXChildren") as? [AXUIElement] ?? [] }
        return nil
    }
    func place(_ name: String, in app: pid_t? = nil) -> CGRect { find(name, in: app).map(Screen.frame) ?? .zero }
    func mid(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
    func press(_ name: String) { if let e = find(name) { AXUIElementPerformAction(e, "AXPress" as CFString) } else { check("there is a button \(name)", false) } }
    /// The other app's window goes to the middle of this, or away.
    func cover(_ r: CGRect?) async {
        guard let w = (get(AXUIElementCreateApplication(other), "AXWindows") as? [AXUIElement])?.first else { return check("the other app has a window", false) }
        let f = Screen.frame(w); var p = r.map { CGPoint(x: $0.midX - f.width / 2, y: $0.midY - f.height / 2) } ?? CGPoint(x: 900, y: 300)
        AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!)
        if let r { check("(the other window is there)", await soon { desk.front(mid(r)) == other }, "\(Screen.frame(w)) \(r)") }
    }

    let d = UserDefaults.standard, bar = (d.object(forKey: "panel.x"), d.object(forKey: "panel.y")), windows = Drawing.windows
    defer {
        d.set(bar.0, forKey: "panel.x"); d.set(bar.1, forKey: "panel.y")
        Hands.stage = nil; Behind.pretendFront(nil); Drawing.windows = windows; m.onAside = nil; m.close()
    }
    Model.pretend = true; m.refresh(); m.close()
    Drawing.onlyWindows(of: [pid, other]); Behind.pretendFront(pid)
    Hands.stage = .init(apps: [pid, other]) { desk.send($0) }
    m.onAside = { alpha, through in moves.append(through); desk.lies(through: through && alpha == 0) }
    /// The panel lies on this, or beside the window.
    func panel(on r: CGRect?) {
        if !m.panel.isVisible { m.askAgain() }; m.target = pid
        let f = m.panel.frame, at = r.flatMap(Ring.cocoa)
        m.panel.setFrameOrigin(at.map { NSPoint(x: $0.midX - f.width / 2, y: $0.midY - f.height / 2) } ?? NSPoint(x: 620, y: 200))
        desk.panel = Ring.cocoa(m.panel.frame) ?? .zero      // it turns either way round
        if let r { check("(the panel lies on it)", m.panel.isVisible && desk.panel.contains(mid(r)), "\(desk.panel) \(r)") }
    }
    /// It is there again as it was: to be seen, taking clicks, and in its place.
    func back(_ from: NSRect) -> Bool { !m.isAside && desk.panelTakesClicks && m.panel.isVisible && m.panel.frame == from && moves.last != true }
    func fresh() { desk.clear(); moves = [] }

    // What an AI asks for, through all of its rules.
    let seat = Live.Seat(pid, pictures: false); m.connect(seat.agent)
    var screen = ""
    func ask(_ tool: String, _ input: [String: Any] = [:]) async -> String { let t = Live.told(await seat.step(Live.pretendCall(tool, input), words: "")); if !t.screen.isEmpty { screen = t.screen }; return t.text }
    func number(_ name: String) -> Int { screen.split(separator: "\n").first { $0.contains("\"\(name)\"") }?.firstMatch(of: #/\d+/#).flatMap { Int($0.output) } ?? -1 }
    _ = await ask("look"); try? screen.write(toFile: dir + "/look.txt", atomically: true, encoding: .utf8)
    check("the AI sees what is in the window", ["Row 3", "Details", "Card", "Tray"].allSatisfy { number($0) > 0 }, screen)

    print("-- the panel makes room")
    panel(on: place("Row 3")); fresh()
    var at = m.panel.frame, row = place("Row 3"), said = await ask("scroll", ["direction": "down", "id": number("Row 3")])
    check("a list under the panel is scrolled by the wheel", !desk.all.isEmpty && desk.all.contains { $0.type == .scrollWheel } && place("Row 3").minY < row.minY - 100, "\(said) \(row) \(place("Row 3"))")
    check("the panel was out of the way for every bit of it", moves == [true, false] && desk.all.allSatisfy { $0.to == pid })
    check("and is back", back(at), "\(m.panel.frame) \(at)")

    panel(on: place("Details")); fresh(); at = m.panel.frame; said = await ask("press", ["id": number("Details")])
    check("a button under the panel takes a real click", desk.all.map(\.type) == [.mouseMoved, .leftMouseDown, .leftMouseUp] && find("Details pressed, 1") != nil, said)
    check("the panel was out of the way for the click", moves == [true, false] && desk.all.allSatisfy { $0.to == pid }); check("and is back", back(at))
    let some = (1...40).map { "Row \($0)" }.first { number($0) > 0 && place("Details").minY - place($0).maxY > 100 && place($0).minY > place("Doc").maxY + 60 } ?? "Row 20"
    panel(on: place(some)); fresh(); at = m.panel.frame; said = await ask("press", ["id": number(some), "how": "double"])
    check("so does a double-click on one in the list", desk.all.filter { $0.type == .leftMouseDown }.count == 2 && desk.all.allSatisfy { $0.to == pid } && find("\(some) pressed, 3") != nil && back(at), "\(some) \(said)")

    // It goes wrong: another app's window is on the same spot.
    await cover(place("Details")); panel(on: place("Details")); fresh(); at = m.panel.frame; said = await ask("press", ["id": number("Details")])
    check("another app's window is over the button: no click", desk.all.isEmpty && said.contains("in front of"), said); check("and the panel is back", moves == [true, false] && back(at))
    await cover(place(some)); panel(on: place(some)); fresh(); at = m.panel.frame; row = place(some); said = await ask("scroll", ["direction": "up", "id": number(some)])
    check("over the list: no wheel", desk.all.isEmpty && said.contains("in the way") && place(some) == row, said); check("and the panel is back", moves == [true, false] && back(at))
    await cover(nil)

    panel(on: nil); fresh(); at = m.panel.frame; row = place(some); said = await ask("scroll", ["direction": "up", "id": number(some)])
    check("elsewhere it stays while the list is scrolled", moves.isEmpty && place(some).minY > row.minY + 100 && back(at), said)
    fresh(); said = await ask("press", ["id": number("Details")])
    check("and while the button is clicked", moves.isEmpty && find("Details pressed, 4") != nil && back(at), said)

    print("-- a drag onto another app's window")
    func dragged() -> Bool { find("Card dropped on Tray") != nil || find("Card dropped beside it") != nil }
    let card = place("Card")
    for (which, name) in [("where it would be dropped", "Tray"), ("where it is picked up", "Card")] {
        await cover(place(name)); panel(on: card); fresh(); at = m.panel.frame; said = await ask("drag", ["from": number("Card"), "to": number("Tray")])
        check("covered \(which): refused, and it says so", said.contains("Another window is in the way, so I dragged nothing."), said)
        check("nothing was pressed or let go at either end", desk.all.isEmpty && !dragged() && place("Card") == card); check("and the panel is back", back(at))
    }
    await cover(place("Details")); panel(on: card); fresh(); at = m.panel.frame; said = await ask("drag", ["from": number("Card"), "to": number("Tray")])
    let sent = desk.all
    check("covered only beside it: the same drag works", sent.first?.type == .mouseMoved && sent.filter { $0.type == .leftMouseDown }.count == 1 && sent.last?.type == .leftMouseUp && find("Card dropped on Tray") != nil && place("Tray").intersects(place("Card")), said)
    check("all of it went to that app, with the panel out of the way", sent.allSatisfy { $0.to == pid } && back(at))
    // Back again, once the other window has gone. It is waited for a moment.
    await cover(card); fresh()
    let goes = Task { await rest(500); await cover(nil) }, o = await Hands.drag(from: mid(place("Card")), to: mid(card), pid: pid, label: Said(verbatim: "Card")); await goes.value
    check("a window that goes away in time is no hindrance", o.ok && find("Card dropped beside it") != nil && place("Card").intersects(card), "\(o)")

    print("-- a held key and a box to save")
    if Policy.secureInput { print("FAIL a password field is open on this Mac, so no key is held now. Try again."); return false }
    m.panel.orderOut(nil); desk.panel = .zero
    let q = QuickHands(); q.confirm = { _ in true }
    func wrote(_ name: String) -> String { find(name).flatMap { get($0, "AXValue") as? String } ?? "" }
    func hold(_ key: String, _ seconds: Int) -> Task<(said: String, long: Double), Never> { Task { let from = Date(), o = await q.run(Quick(.hold([key], seconds)), pid: pid, lasting: true); return (o?.outcome.english ?? "nothing", Date().timeIntervalSince(from)) } }
    /// How long it was really down. A question to a slow app can hold up the answer that it was let go, but not the key.
    func down() -> Double { let k = desk.all; guard let a = k.first(where: { $0.type == .keyDown }), let b = k.last(where: { $0.type == .keyUp }) else { return -1 }; return b.when.timeIntervalSince(a.when) }
    /// Its last event was the key going up.
    func up() -> Bool { desk.all.last?.type == .keyUp && desk.all.filter { $0.type == .keyUp }.count == 1 && !q.holds }
    for (key, sign) in [("a", "a"), ("down", "↓")] {
        fresh(); let before = wrote("Body").count, held = hold(key, 15)
        check("\(key) is held: it comes again and again", await soon { wrote("Body").count > before + 5 }, wrote("Body"))
        let from = Date(); press("Save…"); let r = await held.value, after = Date().timeIntervalSince(from)
        check("a box to save opens: it lets go", find("Save As") != nil && after < 3 && r.long < 12 && r.said == "Let go of \(key)" && up(), "\(r) after \(after) s")
        await rest(300); let box = wrote("Save As"), body = wrote("Body"); await rest(700)
        check("nothing more comes, and next to nothing went into the box", wrote("Save As") == box && wrote("Body") == body && box.filter { String($0) == sign }.count < 4, "\(box) \(body.suffix(20))")
        print("      after \(Int(after * 1000)) ms, in the box: “\(box)”")
        fresh(); let again = await hold(key, 2).value
        check("held once it is open: it stays down", again.long > 1.8 && wrote("Save As").filter { String($0) == sign }.count > 5 && up(), "\(again)")
        press("Cancel"); check("(the box is gone)", await soon { find("Save As") == nil })
    }
    for (name, s) in [("Slow: 1 s", 1), ("Slow: 2 s", 2)] {
        press(name); await rest(300)
        for key in ["a", "down"] {
            fresh(); let r = await hold(key, 9).value
            check("an app that takes \(s) s to answer: \(key) stays down until its time is over", down() > 8.8 && down() < 10.5 && desk.all.filter { $0.type == .keyDown }.count > 2 && up(), "\(r) \(down())")
        }
        fresh(); let held = hold("a", 40); await rest(1500); press("Save…"); let from = Date(), r = await held.value
        check("a box to save opens there: it lets go as well", r.long < 30 && up() && find("Save As") != nil, "\(r)"); print("      after \(Int(Date().timeIntervalSince(from) * 1000)) ms, in the box: “\(wrote("Save As"))”")
        press("Cancel"); press("Quick"); check("(quick again)", await soon(10) { find("Save As") == nil }); await rest(2500)
    }
    // Every single question takes it longer than LordMouse waits for an answer. That tells nothing about another window.
    fresh(); let dull = hold("a", 12); await rest(1200); press("Dull"); let r = await dull.value
    check("an app that takes 1.5 s for every answer: it stays down until its time is over", down() > 11.8 && down() < 12.5 && up(), "\(r) \(down())")
    fresh(); let opens = hold("a", 40); await rest(3000); press("Save…"); let o2 = await opens.value
    check("and lets go when a box to save opens", o2.long < 30 && up() && find("Save As") != nil, "\(o2)"); press("Cancel")
    // "Let go", before it knows enough of the app to press the key.
    fresh(); let early = Date(), none = hold("a", 12); await rest(700); let took = q.hear("let go"); let o3 = await none.value
    check("told to let go before the key is down: it never goes down", { if case .taken = took { return true }; return false }() && !desk.all.contains { $0.type == .keyDown } && Date().timeIntervalSince(early) < 8, "\(o3)")
    press("Dull"); await rest(5000)
    // The keys are in a small window beside the document. An app that is busy names neither, and that is no other window.
    press("Tools"); check("(its tools have the keys)", await soon { Screen.window(pid).map { get($0, "AXTitle") as? String == "Tools" } == true })
    press("Slow: 2 s"); await rest(300); fresh(); let beside = await hold("a", 12).value
    check("a slow app with the keys in a second window: it stays down as well", down() > 11.8 && down() < 12.5 && up(), "\(beside) \(down())"); press("Quick"); await rest(2500); press("Tools")
    print(good ? "all of it" : "NOT all of it"); return good
}

/// The few windows of this check as the screen would have them: the front one at a spot gets the mouse, and the panel is on top of all.
/// Hands ask from any thread.
private final class Desk: @unchecked Sendable {
    struct Sent { let type: CGEventType, at: CGPoint, to: pid_t, when = Date(); var words: String { "\(type.rawValue) \(Int(at.x)),\(Int(at.y)) to \(to)" } }
    private let lock = NSLock(), app: pid_t, other: pid_t
    private var sent: [Sent] = [], bar = CGRect.zero, through = false, grabbed: pid_t?
    init(_ app: pid_t, _ other: pid_t) { self.app = app; self.other = other }
    private func at<T>(_ body: () -> T) -> T { lock.lock(); defer { lock.unlock() }; return body() }
    var all: [Sent] { at { sent } }
    var panel: CGRect { get { at { bar } } set { at { bar = newValue } } }
    var panelTakesClicks: Bool { at { !through } }
    func lies(through t: Bool) { at { through = t } }
    func clear() { at { sent = []; grabbed = nil } }
    /// Whose window is in front at a spot, by macOS' own list.
    func front(_ p: CGPoint) -> pid_t? {
        ((CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []).first { w in
            [app, other].contains(w[kCGWindowOwnerPID as String] as? pid_t) && w[kCGWindowLayer as String] as? Int == 0 && (w[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) }?.contains(p) == true
        }?[kCGWindowOwnerPID as String] as? pid_t
    }
    func send(_ e: CGEvent) {
        if [.keyDown, .keyUp, .flagsChanged].contains(e.type) {
            at { sent.append(.init(type: e.type, at: .zero, to: app)) }
            // macOS passes a repeat on only from a keyboard, not to one app by itself. So it goes there as the key once more.
            if let e = e.copy() { e.setIntegerValueField(.keyboardEventAutorepeat, value: 0); e.postToPid(app) }
            return
        }
        // What went down in one window goes on to that one until the button is let go.
        let under = at { !through && bar.contains(e.location) ? getpid() : nil } ?? front(e.location) ?? 0
        let to = at { let to = grabbed ?? under; if e.type == .leftMouseDown { grabbed = to }; if e.type == .leftMouseUp { grabbed = nil }; sent.append(.init(type: e.type, at: e.location, to: to)); return to }
        guard [app, other].contains(to), let d = e.data as Data? else { return }
        DistributedNotificationCenter.default().postNotificationName(.init("LordMouseHands\(to)"), object: nil, userInfo: ["event": d.base64EncodedString()], deliverImmediately: true)
    }
}
#endif
