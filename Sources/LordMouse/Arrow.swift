import AppKit
import LordMouseCore
import SwiftUI

/// LordMouse's own pointer. It glides to what LordMouse is about to use, so you can follow along. It's only a picture: it presses nothing.
@MainActor final class Arrow {
    private let window = NSWindow(contentRect: NSRect(origin: .zero, size: ArrowView.size), styleMask: .borderless, backing: .buffered, defer: false)
    private var flight: Task<Void, Never>?, leaving: Task<Void, Never>?
    /// Where its tip is, measured from the bottom left, or was when it left the screen in the middle of a task.
    private(set) var at: CGPoint?
    /// Where it comes from the first time: LordMouse's bar, when that is open.
    var home: () -> CGPoint = { NSEvent.mouseLocation }
    var showing: Bool { window.isVisible }
    // The words that travel with it, in a window of their own so that the arrow itself never changes.
    private let tag = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private var label: ArrowTag?, ending: ArrowTag?, beside = CGPoint.zero, heading = (to: CGPoint.zero, thing: CGRect?.none)

    init() {
        tag.isOpaque = false; tag.backgroundColor = .clear; tag.ignoresMouseEvents = true; tag.hasShadow = false
        tag.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        tag.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; tag.isReleasedWhenClosed = false
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.hasShadow = false
        window.level = NSWindow.Level(NSWindow.Level.statusBar.rawValue + 1)
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ArrowView())
    }

    /// What its label says from now on. Nil: it has none.
    func say(_ new: ArrowTag?) {
        guard new != label else { return }
        label = new
        if showing, ending == nil { showTag() }
    }
    /// The label lies where there is room for it at the end of the way, so that it doesn't change sides as it flies.
    private func showTag() {
        guard let label = ending ?? label, let at else { tag.orderOut(nil); return }
        let v = NSHostingView(rootView: ArrowTagView(tag: label)), size = v.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(heading.to, $0.frame, false) }?.frame ?? NSScreen.screens.first?.frame ?? .zero
        let p = ArrowLabel.place(heading.to, size: size, thing: heading.thing, screen: screen)
        beside = CGPoint(x: p.x - heading.to.x, y: p.y - heading.to.y)
        tag.contentView = v; tag.setContentSize(size); tag.setFrameOrigin(CGPoint(x: at.x + beside.x, y: at.y + beside.y))
        tag.alphaValue = 1; Shown.apply(tag); tag.orderFrontRegardless()
    }
    /// The task is over: once it is there, a tick or an exclamation mark says how it went, for a moment.
    func end(_ how: Ending) {
        guard showing, let last = ArrowTag(how) else { return }
        leaving?.cancel()
        leaving = Task {
            await flight?.value
            if Task.isCancelled { return }
            ending = last; showTag()
            try? await Task.sleep(for: .milliseconds(900))
            if Task.isCancelled { return }
            ending = nil; tag.orderOut(nil); window.orderOut(nil); at = nil
        }
    }

    /// `then` runs when it gets there, and not at all when it is called off on the way. `thing`: what a question is about, which its label leaves free.
    func go(to end: CGPoint, thing: CGRect? = nil, still: Bool = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, then: @escaping @MainActor () -> Void = {}) {
        let start = still ? end : at ?? home(), time = Self.time(from: start, to: end)
        flight?.cancel(); leaving?.cancel()
        put(start); window.alphaValue = 1; Shown.apply(window); window.orderFrontRegardless()
        heading = (end, thing); ending = nil; showTag()
        flight = Task {
            let began = Date()
            while !still, case let t = Date().timeIntervalSince(began) / time, t < 1 {
                put(Self.along(t, from: start, to: end))
                try? await Task.sleep(for: .milliseconds(8))
                if Task.isCancelled { return }
            }
            put(end); then()
        }
    }
    /// Comes back once it has arrived.
    func arrive() async { await flight?.value }
    /// Finishes its way, stays a moment, and goes. In the middle of a task the next step starts from there.
    func leave(after seconds: Double = 0.45, forget: Bool = true) {
        leaving?.cancel()
        leaving = Task {
            await flight?.value
            try? await Task.sleep(for: .seconds(seconds))
            if Task.isCancelled { return }
            ending = nil; window.orderOut(nil); tag.orderOut(nil); if forget { at = nil }
        }
    }
    /// Gone at once, wherever it was going.
    func clear() { flight?.cancel(); leaving?.cancel(); flight = nil; ending = nil; window.orderOut(nil); tag.orderOut(nil); at = nil }

    private func put(_ p: CGPoint) {
        at = p
        window.setFrameOrigin(CGPoint(x: p.x - ArrowView.tip.x, y: p.y - ArrowView.size.height + ArrowView.tip.y))
        if tag.isVisible { tag.setFrameOrigin(CGPoint(x: p.x + beside.x, y: p.y + beside.y)) }
    }

    /// Quick for a short way and never slow: a third of a second right across the screen.
    static func time(from a: CGPoint, to b: CGPoint) -> Double { min(0.1 + hypot(b.x - a.x, b.y - a.y) / 4000, 0.34) }
    /// A slightly bent way that starts fast and settles, as a hand would move it. `t` goes from 0 to 1.
    static func along(_ t: Double, from a: CGPoint, to b: CGPoint) -> CGPoint {
        let u = 1 - pow(1 - min(max(t, 0), 1), 3), bend = 0.16 * u * (1 - u)
        return CGPoint(x: a.x + (b.x - a.x) * u + (b.y - a.y) * bend, y: a.y + (b.y - a.y) * u - (b.x - a.x) * bend)
    }
}

/// What the arrow says: a word on what LordMouse is doing, with a mark for what wants to be noticed.
struct ArrowTag: Equatable {
    enum Mark: String { case asks = "questionmark", paused = "pause.fill", done = "checkmark", failed = "exclamationmark" }
    var words = "", mark: Mark?
    init(_ words: String, _ mark: Mark? = nil) { self.words = words; self.mark = mark }
    /// How it ended. Nothing for what the person stopped, or is asked about in the panel.
    init?(_ how: Ending) {
        switch how { case .done: mark = .done; case .failed, .unsure: mark = .failed; case .stopped, .asked: return nil }
    }
}
struct ArrowTagView: View {
    let tag: ArrowTag
    var body: some View {
        HStack(spacing: 4) {
            if let m = tag.mark {
                Image(systemName: m.rawValue).font(.system(size: tag.words.isEmpty ? 12 : 9, weight: .bold))
                    .foregroundStyle(m == .done ? Color(red: 0.09, green: 0.55, blue: 0.28) : m == .failed ? Color(red: 0.8, green: 0.18, blue: 0.18) : Look.amber)
            }
            if !tag.words.isEmpty { Text(verbatim: tag.words).font(.system(size: 11, weight: .semibold)).lineLimit(1).foregroundStyle(Look.text) }
        }
        .padding(.horizontal, tag.words.isEmpty ? 0 : 8).padding(.vertical, tag.words.isEmpty ? 0 : 3)
        .frame(width: tag.words.isEmpty ? 22 : nil, height: tag.words.isEmpty ? 22 : nil)
        .background(Look.top.opacity(0.94), in: Capsule()).overlay(Capsule().strokeBorder(Look.line)).fixedSize().accessibilityHidden(true)
    }
}

struct ArrowView: View {
    static let size = CGSize(width: 40, height: 46), tip = CGPoint(x: 6, y: 6)
    var body: some View {
        ArrowShape().fill(Brand.fill)
            .overlay(ArrowShape().stroke(Brand.ink, style: StrokeStyle(lineWidth: 2, lineJoin: .round)))
            .background(ArrowShape().stroke(.white, style: StrokeStyle(lineWidth: 5, lineJoin: .round)))
            .shadow(color: .black.opacity(0.35), radius: 2.5, y: 1.5)
            .frame(width: Self.size.width, height: Self.size.height)
            .accessibilityHidden(true)
    }
}
struct ArrowShape: Shape {
    func path(in r: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0, 0), (0, 16.6), (3.9, 13), (6.5, 19), (9.2, 17.8), (6.6, 12), (11.8, 12)]
        return Path { p in p.addLines(points.map { CGPoint(x: r.minX + ArrowView.tip.x + $0.0 * 1.6, y: r.minY + ArrowView.tip.y + $0.1 * 1.6) }); p.closeSubpath() }
    }
}
