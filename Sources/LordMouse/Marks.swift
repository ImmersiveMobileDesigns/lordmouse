import AppKit
import LordMouseCore
import SwiftUI

/// What LordMouse draws on the screen to show you something. A clear layer on each screen, under LordMouse's bar, which clicks go
/// straight through, and a small ✕ that takes it all away. The drawing moves along when its page scrolls or its window moves,
/// hides while something else is in front, and goes by itself after a while.
@MainActor final class Marks {
    /// Half a minute after the answer, and at most a minute while LordMouse is still working out what to say.
    nonisolated static let stays = 30.0, working = 60.0
    /// LordMouse's own bar, which words and the ✕ keep clear of. From the top left.
    var avoid: () -> CGRect? = { nil }
    /// Moves that bar if it is over one of these.
    var makeRoom: ([CGRect]) -> Void = { _ in }
    private var avoided: CGRect?
    private(set) var all: [Drawing] = []
    var showing: Bool { !all.isEmpty }
    /// In view right now, not only waiting for its window to come back.
    private(set) var inView = false
    var layout: Drawing.Layout { look.layout }
    fileprivate final class Look: ObservableObject { @Published var layout = Drawing.Layout() }
    private var look = Look()
    private var until = Date.distantPast, places: [UUID: Drawing.Now] = [:], sizes: [String: CGSize] = [:]
    private var layers: [NSWindow] = [], button: NSPanel?, watching: Task<Void, Never>?, escape: Any?
    fileprivate static var still: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || Unseen.on }

    func add(_ d: Drawing, for seconds: Double = Marks.working) {
        all.append(d); places[d.id] = d.start
        until = max(until, Date().addingTimeInterval(seconds))
        makeRoom([d.thing]); draw()
        if watching == nil { watch() }
        // Only noticed, so the app the person is in gets it too.
        if escape == nil, !Unseen.on { escape = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in if e.keyCode == 53 { MainActor.assumeIsolated { self?.clear() } } } }
    }
    /// It stays this much longer from now, and no more.
    func leave(after seconds: Double) { until = Date().addingTimeInterval(seconds) }

    func clear() {
        guard showing else { return }
        watching?.cancel(); watching = nil
        if let escape { NSEvent.removeMonitor(escape) }; escape = nil
        all = []; places = [:]; until = .distantPast; inView = false
        let old = layers
        // What was drawn fades as it is, and the next drawing begins on layers of its own.
        layers = []; look = Look(); button?.orderOut(nil); button = nil
        for w in old {
            if Self.still { w.orderOut(nil); continue }
            NSAnimationContext.runAnimationGroup({ $0.duration = 0.18; w.animator().alphaValue = 0 }, completionHandler: { w.orderOut(nil) })
        }
    }

    /// Asks a few times a second where everything is, away from the main thread: an app that is slow to answer holds nothing up.
    private func watch() {
        watching = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                guard let self, !Task.isCancelled else { return }
                if Date() >= until { clear(); return }
                let asked = all
                let now = await Task.detached { asked.map { ($0.id, $0.now()) } }.value
                if Task.isCancelled { return }
                // The bar grows with the answer.
                if inView, avoid() != avoided {
                    if avoid()?.size != avoided?.size { makeRoom(inPlace.map(\.thing)) }
                    draw()
                }
                settle(Dictionary(uniqueKeysWithValues: now))
            }
        }
    }
    /// While things move the drawing is hidden: in the wrong place it's worse than none. Once they are the same twice, it is back.
    func settle(_ now: [UUID: Drawing.Now]) {
        let left = all.filter { now[$0.id] != .gone }
        if left.isEmpty { clear(); return }
        all = left
        // One that was added meanwhile hasn't been asked about yet.
        let same = now.allSatisfy { places[$0.key] == $0.value }
        places.merge(now) { $1 }
        if !same { hide() } else if !inView { draw() }
    }
    private func hide() { inView = false; (layers + [button].compactMap { $0 }).forEach { $0.alphaValue = 0 }; button?.ignoresMouseEvents = true }

    /// What can be seen, each where its thing is now.
    private var inPlace: [Drawing] { all.compactMap { d in if case .at(let r)? = places[d.id] { d.moved(to: r) } else { nil } } }

    private func draw() {
        let shown = inPlace
        if shown.isEmpty { return }
        look.layout = Drawing.layout(shown, screens: Self.screens.map(\.1), avoid: [avoid()].compactMap { $0 }) { self.size($0) }
        avoided = avoid()
        inView = true
        if layers.map(\.frame) != NSScreen.screens.map(\.frame) { layers.forEach { $0.orderOut(nil) }; layers = Self.screens.map(layer) }
        // An open menu lies over everything else, so what is drawn on it has to lie over that.
        let level = NSWindow.Level(shown.contains(where: \.isOnMenu) ? NSWindow.Level.popUpMenu.rawValue + 1 : NSWindow.Level.floating.rawValue - 1)
        for w in layers { w.level = level; w.alphaValue = 1; Shown.apply(w); w.orderFrontRegardless() }
        guard let f = look.layout.clear.flatMap(Ring.cocoa) else { button?.orderOut(nil); return }
        let b = button ?? makeButton(); button = b
        b.level = level; b.setFrame(f, display: true); b.alphaValue = 1; b.ignoresMouseEvents = false; Shown.apply(b); b.orderFrontRegardless()
    }

    /// Every screen, and where it is measured from the top left.
    private static var screens: [(NSScreen, CGRect)] {
        guard let top = NSScreen.screens.first?.frame.height else { return [] }
        return NSScreen.screens.map { ($0, CGRect(x: $0.frame.minX, y: top - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height)) }
    }
    private func layer(_ screen: NSScreen, _ f: CGRect) -> NSWindow {
        let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true; w.hasShadow = false
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: MarksView(look: look, corner: f.origin)); w.setFrame(screen.frame, display: true)
        return w
    }
    private func makeButton() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false; p.becomesKeyOnlyIfNeeded = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; p.isReleasedWhenClosed = false
        p.contentView = FirstClick(rootView: ClearButton { [weak self] in self?.clear() })
        return p
    }
    private func size(_ words: String) -> CGSize {
        if let s = sizes[words] { return s }
        let s = NSHostingView(rootView: MarkWords(words: words, color: .amber)).fittingSize
        sizes[words] = s
        return s
    }
    #if DEBUG
    // For a test: the windows, the ✕ being clicked, and what it looks like over something.
    var windows: [NSWindow] { layers }
    var clearButton: NSWindow? { button }
    func press() { (button?.contentView as? FirstClick<ClearButton>)?.rootView.action() }
    func scene(_ d: [Drawing], in size: CGSize) -> some View {
        let l = Look(); l.layout = Drawing.layout(d, screens: [CGRect(origin: .zero, size: size)]) { self.size($0) }
        return ZStack(alignment: .topLeading) { MarksView(look: l, corner: .zero); if let c = l.layout.clear { ClearButton {}.position(x: c.midX, y: c.midY) } }.frame(width: size.width, height: size.height)
    }
    #endif
}

/// A button that works at the first click, whichever app is in front.
final class FirstClick<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true } }

private struct ClearButton: View {
    let action: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark").font(.system(size: 10, weight: .heavy)).foregroundStyle(Brand.ink)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Brand.fill).brightness(over ? 0.08 : 0)).overlay(Circle().strokeBorder(Brand.ink, lineWidth: 1.5))
                .background(Circle().fill(.white).padding(-1.5))
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                .frame(width: 26, height: 26).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }
        .help("Clear the drawing").accessibilityLabel("Clear the drawing")
    }
}

private struct MarksView: View {
    @ObservedObject var look: Marks.Look
    /// The screen's top left corner.
    let corner: CGPoint
    var body: some View {
        ZStack(alignment: .topLeading) { ForEach(look.layout.marks) { MarkView(mark: $0, still: Marks.still) } }
            .offset(x: -corner.x, y: -corner.y)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .accessibilityHidden(true)      // the answer says it in words
    }
}

private struct MarkView: View {
    let mark: Drawing.Placed, still: Bool
    @State private var drawn = false
    var body: some View {
        let c = mark.color, there = drawn || still
        ZStack(alignment: .topLeading) {
            // A white edge, and a dark one for a light colour, so it stands out on anything.
            ForEach(edges.indices, id: \.self) { i in
                Strokes(lines: mark.lines).trim(from: 0, to: there ? 1 : 0).stroke(edges[i].0, style: StrokeStyle(lineWidth: edges[i].1, lineCap: .round, lineJoin: .round))
            }
            if let r = mark.label { MarkWords(words: mark.words, color: c).fixedSize().position(x: r.midX, y: r.midY).opacity(there ? 1 : 0) }
        }
        .compositingGroup().shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .onAppear { withAnimation(.easeOut(duration: 0.35)) { drawn = true } }
    }
    private var edges: [(Color, CGFloat)] {
        let c = mark.color.swiftUI
        switch mark.color {
        case .white: return [(Brand.ink, 7), (c, 4)]
        case _ where mark.color.isLight: return [(.white, 7), (Brand.ink, 5), (c, 3.2)]
        default: return [(.white, 7), (c, 4.2)]
        }
    }
}
private struct Strokes: Shape {
    let lines: [[CGPoint]]
    func path(in _: CGRect) -> Path { Path { p in lines.forEach { p.addLines($0) } } }
}
/// A few words in LordMouse's own look, so nobody takes them for the app's.
private struct MarkWords: View {
    let words: String, color: Drawing.Color
    var body: some View {
        Text(verbatim: words).font(.system(size: 13, weight: .semibold, design: .rounded)).foregroundStyle(color.isLight ? Brand.ink : .white)
            .multilineTextAlignment(.leading).lineLimit(4).fixedSize(horizontal: false, vertical: true).frame(maxWidth: 230, alignment: .leading).fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(color.swiftUI, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(color.isLight ? Brand.ink : .white, lineWidth: 1.5))
    }
}
extension Drawing.Color { var swiftUI: Color { let c = rgb; return Color(red: c.red, green: c.green, blue: c.blue) } }
