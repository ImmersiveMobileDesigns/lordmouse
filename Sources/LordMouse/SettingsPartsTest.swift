#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// For `uiTest`: Settings opened at the box that needs filling in, notes that can be edited, the schedule of a workflow, and Setup's last step.
@MainActor func settingsPartsTest(_ m: Model, _ dir: String) async {
    func show(_ view: some View, _ name: String, _ look: NSAppearance.Name = .aqua, before: @MainActor (NSView) async -> Void = { _ in }) async {
        let v = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = v; w.alphaValue = 0; w.ignoresMouseEvents = true; w.orderBack(nil)
        try? await Task.sleep(for: .milliseconds(500)); await before(v)
        picture(v, "\(dir)/\(name).png"); w.orderOut(nil)
    }
    func scroll(_ v: NSView) -> NSScrollView? { (v as? NSScrollView) ?? v.subviews.lazy.compactMap(scroll).first }
    func toEnd(_ v: NSView) async {
        if let c = scroll(v), let d = c.documentView { c.contentView.scroll(to: NSPoint(x: 0, y: max(d.frame.height - c.contentView.bounds.height, 0))); c.reflectScrolledClipView(c.contentView) }
        try? await Task.sleep(for: .milliseconds(200))
    }
    let was = Preferences.provider, notes = Memory.notes
    defer { Preferences.provider = was; Memory.notes = notes }
    for (p, f, look) in [(Cloud.Provider.mistral, Preferences.Missing.key, NSAppearance.Name.aqua), (.mistral, .model, .darkAqua), (.custom, .address, .aqua), (.codex, .program, .darkAqua)] {
        let s = SettingsModel(); s.provider = p; s.fix = f
        await show(SettingsView(m: m, s: s, tab: 1), "settings-fix-\(f)", look)
    }
    Memory.notes = []
    Memory.remember("My team is called Design"); Memory.remember("When I say the usual reply, I mean: Thanks, I will look at it tomorrow and come back to you before the end of the day.")
    for look in [NSAppearance.Name.aqua, .darkAqua] { await show(SettingsView(m: m, s: SettingsModel(), tab: 4), "settings-notes" + (look == .aqua ? "" : "-dark"), look) }
    // The whole General tab at once, with answers out loud in the default voice, and live voice with its key being replaced (LORDMOUSE_KEY_OPENAI).
    let speaks = Preferences.speaks, voice = Preferences.voice, agreed = Preferences.liveAgreed
    Preferences.speaks = true; Preferences.voice = ""; Live.allow(true)
    let live = LiveSettings(); await show(Form { LiveSection(m: m, s: live) }.formStyle(.grouped).frame(width: 620, height: 640), "settings-live")
    live.replacing = true; await show(Form { LiveSection(m: m, s: live) }.formStyle(.grouped).frame(width: 620, height: 640), "settings-live-change")
    await show(SettingsView(m: m, s: SettingsModel()).general.frame(width: 620, height: 2300), "settings-general-all")
    Preferences.speaks = speaks; Preferences.voice = voice; Preferences.liveAgreed = agreed
    let past = Calendar.current.date(byAdding: .day, value: -2, to: Date())!
    for (n, s) in [("next", Workflow.Schedule(repeats: .weekly, hour: 9, minute: 5)), ("past", .init(repeats: .once, hour: 9, minute: 5, day: past))] {
        await show(WorkflowEditor(flow: Workflow(name: "Morning setup", steps: ["open Mail"], schedule: s), done: { _ in }, delete: {}), "workflow-\(n)", before: toEnd)
    }
    let s = m.guide, step = s.step
    s.step = .voice; m.refresh()
    for look in [NSAppearance.Name.aqua, .darkAqua] {
        let end = look == .aqua ? "" : "-dark"
        await show(SetupView(m: m, s: s), "setup-last" + end, look); await show(SetupView(m: m, s: s), "setup-last-end" + end, look, before: toEnd)
    }
    s.step = .ai; Preferences.provider = .mistral; s.pick(SetupChoice.start(SetupChoice(saved: Preferences.provider)))
    await show(SetupView(m: m, s: s), "setup-ai-broken")
    try? await Task.sleep(for: .milliseconds(500))
    s.go(to: .voice); let first = s.step; s.go(to: .tryIt)
    print(first == .voice && s.step == .voice ? "ok  " : "BAD ", "a double-click goes one step on")
    s.step = step
}
#endif
