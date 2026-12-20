import AppKit
import LordMouseCore
import SwiftUI

/// What the light around the panel says. The brightest place in it travels around while LordMouse is busy.
enum Light: Equatable {
    case idle, listening, thinking, working, done, failed, asking

    var moves: Bool { [.listening, .thinking, .working].contains(self) }
    /// The two shades it goes between: away from its brightest place, and there.
    func shades(dark: Bool) -> (Color, Color) {
        func c(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(red: r / 255, green: g / 255, blue: b / 255) }
        return switch (self, dark) {
        case (.idle, true): (c(92, 104, 140), c(168, 188, 240)); case (.idle, false): (c(190, 200, 222), c(128, 150, 214))
        case (.listening, true): (c(38, 92, 235), c(24, 184, 255)); case (.listening, false): (c(108, 150, 250), c(8, 164, 240))
        case (.thinking, true): (c(96, 72, 232), c(176, 104, 255)); case (.thinking, false): (c(140, 130, 250), c(156, 76, 240))
        case (.working, true): (c(224, 112, 24), c(255, 196, 48)); case (.working, false): (c(250, 160, 80), c(246, 176, 20))
        case (.done, true): (c(10, 148, 122), c(52, 220, 124)); case (.done, false): (c(70, 196, 180), c(16, 178, 98))
        case (.failed, true): (c(190, 32, 84), c(255, 72, 84)); case (.failed, false): (c(244, 120, 150), c(240, 52, 68))
        case (.asking, true): (c(214, 62, 62), c(255, 138, 52)); case (.asking, false): (c(246, 128, 110), c(240, 118, 24))
        }
    }
}

/// The line of light around the panel, with a soft glow inside its edge. It never says anything the words don't say too.
struct LightEdge: View {
    let light: Light, corner: CGFloat, still: Bool
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Group {
            if light.moves, !still { TimelineView(.animation(minimumInterval: 1 / 30)) { t in edge(t.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 4) * 90) } }
            else { edge(0) }
        }
        .animation(still ? nil : .easeInOut(duration: 0.35), value: light)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
    private func edge(_ turn: Double) -> some View {
        let (far, near) = light.shades(dark: scheme == .dark), shape = RoundedRectangle(cornerRadius: corner)
        let line = AngularGradient(stops: [.init(color: near, location: 0), .init(color: far, location: 0.3), .init(color: far, location: 0.7), .init(color: near, location: 1)], center: .center, angle: .degrees(turn))
        return ZStack {
            // Lines over each other, each wider and fainter: a glow that costs far less than a blur thirty times a second.
            ForEach(1..<9) { i in shape.strokeBorder(line, lineWidth: CGFloat(i) * 1.6).opacity(scheme == .dark ? 0.07 : 0.05) }
            shape.strokeBorder(line, lineWidth: 1.5)
        }
        .clipShape(shape)
    }
}

extension Model {
    var light: Light {
        switch phase {
        case .typing: return .idle
        case .listening:
            // Between two steps of live voice, what the voice at the other end is doing.
            if inLive { switch live.mood { case .thinking: return .thinking; case .connecting, .talking: return .idle; case .listening, .hearing: break } }
            return .listening
        case .asking: return .asking
        case .working: return stopping ? .idle : paused ? (heard.isEmpty ? .idle : .listening) : thinking ? .thinking : .working
        case .finished:
            if talking, small || !heard.isEmpty { return .listening }
            if waiting { return .asking }
            if lastOutcomes.isEmpty { return talking ? .listening : .idle }
            if lastOutcomes.contains(where: \.wasStopped) || lastOutcomes.last?.onlyShown == true { return .idle }
            if lastOutcomes.contains(where: { if case .failed = $0 { return true }; return false }) { return .failed }
            return lastOutcomes.allSatisfy(\.ok) ? .done : .asking
        }
    }
    /// What LordMouse's arrow says while it rests beside the person's pointer. Nil: it isn't there.
    var besideLabel: ArrowTag? {
        guard UserDefaults.standard.object(forKey: "showClicks") as? Bool ?? true, UserDefaults.standard.object(forKey: "arrowBeside") as? Bool ?? true else { return nil }
        return arrowLabel
    }
    /// Whether it stays there between tasks too, with nothing to say. Off until the person turns it on.
    static var arrowRests: Bool { let d = UserDefaults.standard; return d.bool(forKey: "arrowRests") && d.object(forKey: "showClicks") as? Bool ?? true && d.object(forKey: "arrowBeside") as? Bool ?? true }
    /// The same while it is at work, which "Show where it clicks" decides alone.
    var arrowLabel: ArrowTag? {
        switch light {
        case .listening where talking || phase == .listening: ArrowTag(String(localized: "Listening"))
        case .thinking: ArrowTag(String(localized: "Thinking"))
        case .working: ArrowTag(String(localized: "Working"))
        case .idle where phase == .working && paused: ArrowTag(String(localized: "Paused"), .paused)
        case .asking where phase != .finished: ArrowTag(String(localized: "Needs your OK"), .asks)
        default: nil
        }
    }
}

/// LordMouse's arrow, a little smaller, floating beside the person's own pointer while a task or a conversation goes on, with a word on
/// what LordMouse is doing, and between tasks for those who want it there. When it has something to press the big one flies there from here.
/// A picture only: clicks go through it.
@MainActor final class Beside {
    private let window = NSWindow(contentRect: NSRect(origin: .zero, size: BesideView.size), styleMask: .borderless, backing: .buffered, defer: false)
    private var follow: Task<Void, Never>?, label: ArrowTag?, rests = false, moves: [Any] = []
    /// The big arrow is on its way or at work.
    var busy: () -> Bool = { false }

    init() {
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.hasShadow = false
        window.level = .statusBar; window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.isReleasedWhenClosed = false
    }
    /// Where its tip is, for the big one to start from.
    var tip: CGPoint? { window.isVisible ? CGPoint(x: window.frame.minX + 4, y: window.frame.maxY - 4) : nil }

    /// `rests`: with nothing to say it stays, instead of going.
    func say(_ words: ArrowTag?, rests stays: Bool = false) {
        guard words != label || stays != rests else { return }
        let was = Self.pace(label, rests), now = Self.pace(words, stays)
        label = words; rests = stays
        guard let now, !Unseen.on, !Model.quiet else { follow?.cancel(); follow = nil; listen(false); window.orderOut(nil); return }
        window.contentView = NSHostingView(rootView: BesideView(tag: words))
        guard follow == nil || was != now else { return }
        follow?.cancel()
        // At rest it goes by word from the mouse, so that a Mac nobody touches isn't kept awake by it.
        listen(words == nil)
        follow = Task {
            while !Task.isCancelled { step(); try? await Task.sleep(for: now) }
        }
    }
    /// How often it looks where it belongs. Nil: it isn't there.
    static func pace(_ words: ArrowTag?, _ rests: Bool) -> Duration? { words != nil ? .milliseconds(16) : rests ? .seconds(1) : nil }
    private func listen(_ on: Bool) {
        if !on { moves.forEach(NSEvent.removeMonitor); moves = []; return }
        guard moves.isEmpty else { return }
        let kinds: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged]
        moves = [NSEvent.addGlobalMonitorForEvents(matching: kinds) { [weak self] _ in MainActor.assumeIsolated { self?.step() } },
                 NSEvent.addLocalMonitorForEvents(matching: kinds) { [weak self] e in MainActor.assumeIsolated { self?.step() }; return e }].compactMap { $0 }
    }
    private func step() {
        // Nothing stands beside a pointer that is hidden, as while a film plays.
        // Nor over a game or a slide show.
        if busy() || !Self.pointerShows || isFilled() { if window.isVisible { window.orderOut(nil) }; return }
        window.setFrameOrigin(Self.place(NSEvent.mouseLocation, on: NSScreen.screens.map(\.frame)))
        if !window.isVisible { Shown.apply(window); window.orderFrontRegardless() }
    }
    private var looked = Date.distantPast, filled = false
    /// Whether the app in use fills the screen the pointer is on. Looked at once a second.
    private func isFilled() -> Bool {
        guard Date().timeIntervalSince(looked) > 1 else { return filled }
        looked = Date()
        let mouse = NSEvent.mouseLocation
        guard let app = NSWorkspace.shared.frontmostApplication, let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }), let main = NSScreen.screens.first else { filled = false; return false }
        let f = screen.frame, frame = CGRect(x: f.minX, y: main.frame.height - f.maxY, width: f.width, height: f.height)
        filled = FullScreen.isFilled(CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [], by: app.processIdentifier, frame)
        return filled
    }
    private static var pointerShows: Bool { CGCursorIsVisible() != 0 }

    /// To the lower right of the pointer, or on another side of it where the screen ends.
    static func place(_ p: CGPoint, on screens: [CGRect]) -> CGPoint {
        let s = BesideView.size, screen = screens.first { NSMouseInRect(p, $0, false) } ?? screens.first ?? .zero
        let x = p.x + 20 + s.width > screen.maxX ? p.x - 12 - s.width : p.x + 20
        let y = p.y - 14 - s.height < screen.minY ? p.y + 14 : p.y - 14 - s.height
        return CGPoint(x: x, y: y)
    }
}
/// Whether macOS shows the pointer. Deprecated, and without a replacement.
private func CGCursorIsVisible() -> Int32 { typealias F = @convention(c) () -> Int32
    return unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGCursorIsVisible"), to: F?.self)?() ?? 1
}
struct BesideView: View {
    static let size = CGSize(width: 190, height: 34)
    let tag: ArrowTag?
    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ArrowView().scaleEffect(tag == nil ? 0.5 : 0.62, anchor: .topLeading).frame(width: 24, height: 30, alignment: .topLeading)
            if let tag { ArrowTagView(tag: tag) }
            Spacer(minLength: 0)
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading).accessibilityHidden(true)
    }
}
