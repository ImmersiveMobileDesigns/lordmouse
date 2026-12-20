#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// Part of LORDMOUSE_SETUPTEST: in a real but unseen Setup window, whether the box for the picked AI comes into view.
/// It uses the tallest list, on a Mac without Apple Intelligence that has other AIs. Nothing is contacted or saved.
@MainActor func boxTest(_ m: Model, _ s: SetupModel, _ dir: String) async {
    Brain.$pretend.withValue(.turnedOff) { m.refresh() }
    s.open(.ai); s.pick(.onDevice); s.here = [.claudeCode, .ollama]
    let v = NSHostingView(rootView: SetupView(m: m, s: s).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = v; w.alphaValue = 0; w.ignoresMouseEvents = true; w.orderBack(nil)
    func scroll(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap(scroll).first }
    /// How much of the end of the page is out of view, once scrolling has stopped. The box is the last thing on it, above 24 points of margin.
    func hidden() async -> CGFloat {
        try? await Task.sleep(for: .milliseconds(900))
        guard let c = scroll(v), let page = c.documentView else { return .infinity }
        return max(0, page.frame.height - 24 - c.documentVisibleRect.maxY)
    }
    func check(_ what: String, _ out: CGFloat) { print(out <= 1 ? "ok  " : "FAIL", what, out <= 1 ? "" : "- \(out) points out of view") }
    // A busy Mac takes a moment to draw the page.
    for _ in 0..<30 { try? await Task.sleep(for: .milliseconds(100)); if scroll(v)?.documentView != nil { break } }
    try? await Task.sleep(for: .milliseconds(200))
    check("the AI step opens at its top", scroll(v)?.documentVisibleRect.minY ?? .infinity)
    for (p, n) in [(Cloud.Provider.custom, "another server"), (.openAI, "OpenAI"), (.mistral, "one from the menu"), (.ollama, "one on this Mac")] {
        s.pick(.onDevice); try? await Task.sleep(for: .milliseconds(200))
        if let c = scroll(v) { c.contentView.scroll(to: .zero); c.reflectScrolledClipView(c.contentView) }
        s.pick(p); check("picked \(n): its box is in view", await hidden())
        if p == .custom { picture(v, "\(dir)/setup-3-ai-box-picked.png") }
    }
    s.pick(.custom); _ = await hidden()
    s.failed = true; s.result = "Couldn't reach your server at http://127.0.0.1:1234/v1. Check that it's running, and its address in LordMouse Settings."
    check("a failed check is in view", await hidden())
    s.failed = false; s.choice.works = true; s.models = ["a", "b"]; s.result = "Connected. Press Choose to pick one of the 2 models."
    check("the models to choose from are in view", await hidden()); picture(v, "\(dir)/setup-3-ai-box-models.png")
    s.step = .voice; try? await Task.sleep(for: .milliseconds(300)); s.step = .ai
    check("back on the AI step, the picked AI's box and what it is sent are in view", await hidden()); picture(v, "\(dir)/setup-3-ai-box-again.png")
    s.step = .voice; try? await Task.sleep(for: .milliseconds(300)); s.pick(.onDevice); s.step = .ai; _ = await hidden()
    check("back on the AI step with nothing sent, it starts at its top", scroll(v)?.documentVisibleRect.minY ?? .infinity)
    fflush(stdout)      // so it's there even if the rest of the test is stopped
    w.orderOut(nil); s.pick(.onDevice); s.look(); m.refresh()
}

/// Part of voiceTest: what is in view on the Voice step before and after "Call it by name" is turned on. The microphone stays off.
@MainActor func nameBoxTest(_ m: Model, _ s: SetupModel, _ dir: String) async {
    func check(_ what: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "FAIL", what, ok ? "" : more) }
    // This Mac may have no speech files for the language of the test.
    let real = (Voice.pretend, Voice.pretendFiles); Voice.pretend = .allowed; Voice.pretendFiles = .here
    defer { (Voice.pretend, Voice.pretendFiles) = real }
    m.callByName(false); s.step = .voice; m.refresh(); try? await Task.sleep(for: .milliseconds(200))
    let v = NSHostingView(rootView: SetupView(m: m, s: s).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: v.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = v; w.alphaValue = 0; w.ignoresMouseEvents = true; w.orderBack(nil)
    func all<T: NSView>(_ kind: T.Type, _ v: NSView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all(kind, $0) } }
    func scroll(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap(scroll).first }
    /// How far below a control the page is still in view.
    func room(_ c: NSView) -> CGFloat { guard let page = scroll(v)?.documentView, let r = scroll(v)?.documentVisibleRect else { return -.infinity }; return r.maxY - c.convert(c.bounds, to: page).maxY }
    func above(_ c: NSView) -> CGFloat { guard let page = scroll(v)?.documentView, let r = scroll(v)?.documentVisibleRect else { return -.infinity }; return c.convert(c.bounds, to: page).minY - r.minY }
    try? await Task.sleep(for: .milliseconds(500))
    let switches = all(NSSwitch.self, v)
    check("the Voice step has both switches", switches.count == 2, "\(switches.count)")
    // Its card goes on for about 30 points below the switch.
    if let login = switches.first { check("opening at login is in view", room(login) >= 30 && above(login) >= 0, "- \(Int(room(login))) points of room") }
    m.callByName(true); try? await Task.sleep(for: .milliseconds(1000))
    if let box = all(NSTextField.self, v).first(where: { $0.isEditable }) { check("turned on, the name and what to say are in view", room(box) >= 34 && above(box) >= 60, "- \(Int(room(box))) points of room, \(Int(above(box))) above") }
    else { check("turned on, there is a box for the name", false) }
    picture(v, "\(dir)/setup-4-name-in-view.png")
    // The longest line that can come under the name.
    m.voiceSetup.calling = .silent; try? await Task.sleep(for: .milliseconds(800))
    // Two or three lines and the edge of the card.
    if let box = all(NSTextField.self, v).first(where: { $0.isEditable }) { check("nothing heard: all of what it says is in view", room(box) >= 50, "- \(Int(room(box))) points of room") }
    picture(v, "\(dir)/setup-4-name-silent-in-view.png")
    m.voiceSetup.calling = .waiting; w.orderOut(nil)
    // "Try It" in Settings, with Setup closed until then.
    m.setup?.orderOut(nil); m.guide.step = .ai; m.showVoiceStep(name: true); try? await Task.sleep(for: .milliseconds(1200))
    if let real = m.setup?.contentView, let box = all(NSTextField.self, real).first(where: { $0.isEditable }), let c = scroll(real), let page = c.documentView {
        let left = c.documentVisibleRect.maxY - box.convert(box.bounds, to: page).maxY
        check("Try It in Settings opens Setup at the name", left >= 34 && m.guide.step == .voice, "- \(Int(left)) points of room")
    } else { check("Try It in Settings opens Setup at the name", false, "- no box") }
    m.callByName(false)
}

/// Part of voiceTest: the language to listen in, in a real but unseen Setup window. No speech files are fetched, and the microphone stays off.
@MainActor func languageTest(_ m: Model, _ s: SetupModel, _ dir: String) async {
    func check(_ what: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "FAIL", what, ok ? "" : more) }
    func soon(_ done: () -> Bool) async -> Bool { for _ in 0..<40 { if done() { return true }; try? await Task.sleep(for: .milliseconds(100)) }; return done() }
    let real = (Voice.pretend, Voice.pretendFiles), v = m.voiceSetup, d = UserDefaults.standard, was = d.object(forKey: "voice.language")
    Voice.pretend = .allowed; Voice.pretendFiles = .here
    defer { (Voice.pretend, Voice.pretendFiles) = real; d.set(was, forKey: "voice.language") }
    d.removeObject(forKey: "voice.language"); m.setup?.orderOut(nil); m.showVoiceStep()
    guard let page = m.setup?.contentView else { check("Setup opens at the Voice step", false); return }
    func all<T: NSView>(_ kind: T.Type, _ v: NSView) -> [T] { ((v as? T).map { [$0] } ?? []) + v.subviews.flatMap { all(kind, $0) } }
    func list() -> NSPopUpButton? { all(NSPopUpButton.self, page).first }
    _ = await soon { list() != nil }
    let usual = await Voice.usualLanguage() ?? "?", known = await Voice.languages()
    check("it begins with the Mac's own language, by name", list()?.titleOfSelectedItem?.hasSuffix(usual) == true && Preferences.listenLanguage.isEmpty, list()?.titleOfSelectedItem ?? "no list")
    // Which is the Mac's, wherever macOS knows it.
    let own = Locale.current.language.languageCode?.identifier
    if known.contains(where: { Locale(identifier: $0.0).language.languageCode?.identifier == own }) { check("and that is the one it listens in", await Voice.listeningFor() == own) }
    // The window's own background isn't in a picture, so these are of a second view of the same step.
    let shown = NSHostingView(rootView: SetupView(m: m, s: m.guide).background(Color(nsColor: .windowBackgroundColor)))
    let w = NSWindow(contentRect: NSRect(origin: .zero, size: shown.fittingSize), styleMask: [.borderless], backing: .buffered, defer: false)
    w.isReleasedWhenClosed = false; w.contentView = shown; w.alphaValue = 0; w.ignoresMouseEvents = true; w.orderBack(nil); defer { w.orderOut(nil) }
    _ = await soon { !all(NSPopUpButton.self, shown).isEmpty }; try? await Task.sleep(for: .milliseconds(300)); picture(shown, "\(dir)/setup-4-language.png")
    let set = SettingsModel(), sw = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 2300), styleMask: [.borderless], backing: .buffered, defer: false)
    sw.isReleasedWhenClosed = false; sw.contentView = NSHostingView(rootView: SettingsView(m: m, s: set)); sw.alphaValue = 0; sw.ignoresMouseEvents = true; sw.orderBack(nil); defer { sw.orderOut(nil) }
    try? await Task.sleep(for: .milliseconds(500))
    v.failed = true; v.calling = .heard; Voice.pretendFiles = .canGet
    guard let other = known.first(where: { Locale(identifier: $0.0).language.languageCode?.identifier != own }) else { print("     this Mac listens in one language only"); return }
    d.set(other.0, forKey: "voice.language")
    check("another one without its speech files: it offers to turn voice on", await soon { v.state == .off && !m.hasSpeech } && !v.failed && v.doing == nil)
    check("the list shows it, and it listens in that one", await soon { list()?.titleOfSelectedItem == other.1 } && Preferences.listenLanguage == other.0)
    check("Settings, open meanwhile, shows it too", await soon { set.listenLanguage == other.0 })
    check("the name has to be tried again", await soon { v.calling == .waiting })
    try? await Task.sleep(for: .milliseconds(300)); picture(shown, "\(dir)/setup-4-language-other.png")
    v.doing = .files(0.4); check("no other language while the files are on their way", await soon { list()?.isEnabled == false }); v.doing = nil
    check("and then again", await soon { list()?.isEnabled == true })
    Voice.pretendFiles = .here; d.set("", forKey: "voice.language")
    check("back to the Mac's own: ready at once", await soon { v.state == .on && m.hasSpeech && list()?.titleOfSelectedItem?.hasSuffix(usual) == true })
    m.setup?.orderOut(nil); Model.setupOpenAt = nil
}

/// LordMouse's own pointer: how it moves, when it stays and when it goes. Unseen, like every window in a test.
@MainActor func arrowTest(_ dir: String) async {
    func check(_ what: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "FAIL", what, ok ? "" : more) }
    let from = CGPoint(x: 100, y: 100), to = CGPoint(x: 1500, y: 800)
    let way = (0...20).map { Arrow.along(Double($0) / 20, from: from, to: to) }
    check("the pointer starts and ends in the right place", way.first == from && hypot(way.last!.x - to.x, way.last!.y - to.y) < 0.01)
    check("it only ever gets closer", zip(way, way.dropFirst()).allSatisfy { hypot($1.x - to.x, $1.y - to.y) <= hypot($0.x - to.x, $0.y - to.y) })
    check("it is never slow", Arrow.time(from: from, to: CGPoint(x: 9000, y: 0)) <= 0.34 && Arrow.time(from: from, to: from) <= 0.11)
    let a = Arrow(); a.home = { from }
    var landed = 0
    let began = Date(); a.go(to: to, still: false) { landed += 1 }
    check("it is on its way at once", a.showing && landed == 0)
    await a.arrive(); let took = Date().timeIntervalSince(began)
    check("whoever waits for it goes on when it is there", a.at == to && landed == 1 && took >= 0.3 && took < 0.8, "\(took)")
    a.leave(after: 0.05, forget: false); try? await Task.sleep(for: .milliseconds(300))
    check("in the middle of a task it remembers where it was", !a.showing && a.at == to)
    a.go(to: from, still: false) { landed += 1 }; try? await Task.sleep(for: .milliseconds(60)); a.clear()
    try? await Task.sleep(for: .milliseconds(500))
    check("stopped on the way, it never lands", !a.showing && landed == 1 && a.at == nil)
    a.go(to: to, still: false); a.leave(after: 0.05); try? await Task.sleep(for: .milliseconds(150))
    check("a task that ends first lets it finish its way", a.showing)
    await a.arrive(); try? await Task.sleep(for: .milliseconds(300)); check("and then it goes", !a.showing && a.at == nil)
    a.go(to: to, still: true); await a.arrive(); check("with Reduce Motion it is simply there", a.at == to); a.clear()
    // The ring brings it along, unless "Show where it clicks" is off.
    let d = UserDefaults.standard, was = d.object(forKey: "showClicks"); defer { d.set(was, forKey: "showClicks") }
    let r = Ring(); r.arrow.home = { from }
    guard let s = NSScreen.screens.first?.frame else { return }
    let spot = CGRect(x: 200, y: 200, width: 80, height: 24)
    d.set(false, forKey: "showClicks"); r.show(spot); check("off in Settings, there is no pointer", !r.arrow.showing); r.stop()
    d.set(true, forKey: "showClicks"); r.show(spot, more: true); await r.arrow.arrive()
    check("it points at the middle of the thing", r.arrow.at == CGPoint(x: 240, y: s.height - 212), "\(String(describing: r.arrow.at))")
    try? await Task.sleep(for: .milliseconds(1500)); check("between steps it waits there", r.arrow.showing)
    r.clear(); try? await Task.sleep(for: .milliseconds(800)); check("at the end it goes", !r.arrow.showing)
    r.show(spot); r.stop(); check("Stop takes it away at once", !r.arrow.showing)
    for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        let v = NSHostingView(rootView: ZStack(alignment: .topLeading) {
            Text(verbatim: "Reply All").font(.body).padding(.horizontal, 18).padding(.vertical, 6).background(.quaternary, in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.accentColor, lineWidth: 3).padding(-5)).padding(30)
            ArrowView().offset(x: 74 - ArrowView.tip.x, y: 44 - ArrowView.tip.y)
        }.frame(width: 170, height: 100).background(Color(nsColor: .windowBackgroundColor)))
        v.frame = NSRect(x: 0, y: 0, width: 170, height: 100)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = v
        v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/arrow-\(name).png")
    }
}
#endif
