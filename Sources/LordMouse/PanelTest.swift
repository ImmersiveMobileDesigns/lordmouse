#if DEBUG
import AppKit
import LordMouseCore
import SwiftUI

/// For `uiTest`: the panel when it has more to say than fits, and the arrow's label. Prints whether the panel stays where it was and in sight.
@MainActor func panelTest(_ m: Model, _ dir: String, _ shot: (String) async -> Void) async {
    func both(_ n: String) async { m.panel.appearance = NSAppearance(named: .aqua); await shot(n); m.panel.appearance = NSAppearance(named: .darkAqua); await shot(n + "-dark"); m.panel.appearance = nil }
    let room = m.panel.screen?.visibleFrame ?? .zero
    func check(_ what: String, _ ok: Bool, _ more: String = "") { print(ok ? "ok  " : "BAD ", what, ok ? "" : "\(m.panel.frame) in \(room) \(more)") }
    m.waiting = false; m.offer = nil; m.thread = true; m.phase = .finished
    m.lines = [Line(.answer("Short."))]; await shot("panel-short")
    let low = m.panel.frame.minY
    let long = (1...70).map { "\($0). Some of what the page says, in a line that is long enough to take up more than one row in the panel." }.joined(separator: "\n")
    m.lines = [Line(.worked("Opened the page")), Line(.answer(long))]; await both("panel-long")
    check("a long answer: all of the panel is in sight", room.contains(m.panel.frame)); check("and it is as high as it gets", abs(m.panel.frame.height - m.highest) < 2)
    m.lines = [Line(.answer("Short."))]; await shot("panel-short-again"); check("back to a short one: its lower edge is where it was", m.panel.frame.minY == low, "\(low)")
    m.lines = [Line(.answer((1...9).map { "Line \($0)" }.joined(separator: "\n")))]; await shot("panel-nine"); check("it grows upwards", m.panel.frame.minY == low, "\(low)")
    m.phase = .working; m.lines = (1...60).map { Line(.worked("Pressed \("Next \($0)")")) }; m.current = Said("Pressing \("Next 61")…").text; await shot("panel-many-steps")
    check("many steps: all in sight", room.contains(m.panel.frame))
    m.thinking = true; await shot("panel-thinking"); m.thinking = false
    m.lines = [Line(.stopped)]; m.phase = .finished; await shot("panel-stopped")
    m.lines = [Line(.failed("I can’t find Save in Mail."))]; await shot("panel-failed")
    m.lines = [Line(.nothingChanged("I pressed Save, but I didn't see anything change."))]; await shot("panel-unsure")
    let words = (1...30).map { "Line \($0) of the letter that is about to be sent." }.joined(separator: "\n")
    m.behind = true; m.phase = .asking(.init(action: "Press \("Send")", app: "Mail", frame: .zero, detail: words)); await both("panel-asking-long"); m.behind = false
    if let s = scroller(in: m.panel.contentView), let d = s.documentView {
        s.contentView.scroll(to: NSPoint(x: 0, y: max(d.frame.height - s.contentView.bounds.height, 0))); s.reflectScrolledClipView(s.contentView); await shot("panel-asking-long-end")
    } else { print("BAD  no scroll view in the question") }
    m.phase = .finished; m.lines = [Line(.answer("Short."))]; m.thread = false; m.current = ""
    m.talking = true; m.small = true; m.lines = [Line(.answer("The total is €42.50."))]; await both("strip-answer")
    let edge = m.panel.frame.minY
    m.lines = [Line(.answer(long))]; await both("strip-answer-long"); check("the strip grows upwards", m.panel.frame.minY == edge && room.contains(m.panel.frame), "\(edge)")
    func still(_ what: String) { check("the strip, \(what): its lower edge stays and all of it is in sight", m.panel.frame.minY == edge && room.contains(m.panel.frame), "\(edge)") }
    m.lines = [Line(.worked("Done"))]; await shot("strip-short"); let low1 = m.panel.frame.height; still("one line")
    let why = "I pressed Save, but the window asked where to put the file, and the folder that you named isn’t on this Mac any more. Say where it should go instead."
    m.lines = [Line(.failed(Said(verbatim: why)))]; await both("strip-failed-long"); still("why it failed"); check("and it shows more than one line of that", m.panel.frame.height > low1 + 20)
    m.lines = []; m.current = String(localized: "Nobody spoke for a while, so I’ve stopped listening. Start a conversation to talk again."); await shot("strip-notice"); still("a notice"); check("and it is higher for a second line", m.panel.frame.height > low1)
    m.phase = .working; m.current = "Pressing Save…"; await shot("strip-step"); still("a step"); check("a short step is as high as one line", abs(m.panel.frame.height - low1) < 1, "\(low1)")
    m.current = why; await both("strip-step-long"); still("a long step")
    m.doubt = .init(text: why, how: .asks); await both("strip-doubt-long"); still("a question about long words"); m.doubt = nil
    m.heard = (1...60).map { "and then item \($0)" }.joined(separator: " "); await shot("strip-heard-long"); still("somebody who talks on and on"); m.heard = ""; m.current = ""; m.phase = .finished
    m.talking = false; m.small = false
    for (look, name) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
        let tags: [ArrowTag?] = [nil, ArrowTag("Working"), ArrowTag("Paused", .paused), ArrowTag("Needs your OK", .asks), ArrowTag(.done)!, ArrowTag(.failed)!]
        let v = NSHostingView(rootView: VStack(alignment: .leading, spacing: 6) { ForEach(0..<tags.count, id: \.self) { BesideView(tag: tags[$0]) } }.padding(12).background(Color(nsColor: .windowBackgroundColor)))
        v.frame = NSRect(origin: .zero, size: v.fittingSize)
        let w = NSWindow(contentRect: v.frame, styleMask: [.borderless], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.appearance = NSAppearance(named: look); w.contentView = v
        v.layoutSubtreeIfNeeded(); picture(v, "\(dir)/arrow-label-\(name).png")
        let icons = NSHostingView(rootView: HStack(spacing: 16) { ForEach([false, true], id: \.self) { Image(nsImage: MenuBarIcon.image(seen: $0)).scaleEffect(3).frame(width: 60, height: 60) } }.background(Color(nsColor: .windowBackgroundColor)))
        icons.frame = NSRect(origin: .zero, size: icons.fittingSize); w.contentView = icons; icons.layoutSubtreeIfNeeded(); picture(icons, "\(dir)/menu-icon-\(name).png")
    }
}
@MainActor private func scroller(in v: NSView?) -> NSScrollView? { (v as? NSScrollView) ?? v?.subviews.lazy.compactMap { scroller(in: $0) }.first }
#endif
