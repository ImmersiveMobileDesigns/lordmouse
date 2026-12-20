import AppKit
import LordMouseCore
import Carbon.HIToolbox
import SwiftUI

/// A system-wide shortcut that reports press and release. Needs no permission.
final class HotKey {
    private var ref: EventHotKeyRef?
    private static var handlers: [UInt32: (Bool) -> Void] = [:]
    private static var next: UInt32 = 1
    private static var installed = false
    private let id: UInt32

    init?(_ key: Int, _ modifiers: Int, _ handler: @escaping (Bool) -> Void) {
        id = Self.next; Self.next += 1
        if !Self.installed {
            var types = [EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
                         EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))]
            InstallEventHandler(GetApplicationEventTarget(), { _, e, _ in
                var hk = EventHotKeyID()
                GetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                HotKey.handlers[hk.id]?(GetEventKind(e) == UInt32(kEventHotKeyPressed))
                return noErr
            }, 2, &types, nil, nil)
            Self.installed = true
        }
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x4C52_444D, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        Self.handlers[id] = handler
    }
    deinit { if let ref { UnregisterEventHotKey(ref) }; Self.handlers[id] = nil }
}

/// Stays in front without taking the keyboard away from the app you are working in.
final class FloatingPanel: NSPanel {
    var takesKeys = true
    override var canBecomeKey: Bool { takesKeys }
    init(_ view: some View) {
        super.init(contentRect: .init(x: 0, y: 0, width: 520, height: 80), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isOpaque = false; backgroundColor = .clear; hasShadow = true; hidesOnDeactivate = false; isMovableByWindowBackground = true
        let host = NSHostingController(rootView: view)
        host.sizingOptions = .preferredContentSize
        contentViewController = host
    }
}

/// Draws a ring around the control that is about to be used.
/// Draws a ring around the control that is about to be used. In Guide Mode it also says what to do there.
@MainActor final class Ring {
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private var hide: Task<Void, Never>?
    private let ripple = Ripple()
    init() {
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.level = .floating; window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
    }
    /// `f` is in screen points from the top left, as Accessibility gives it.
    func show(_ f: CGRect, hold: Bool = false, caption: String? = nil) {
        guard f.width > 1, f.height > 1, let r = Self.cocoa(f)?.insetBy(dx: -5, dy: -5) else { return }
        let room: CGFloat = caption == nil ? 0 : 34
        // The caption goes above, or below when there's no room above.
        let below = room > 0 && (NSScreen.screens.first { $0.frame.intersects(r) }.map { r.maxY + room > $0.visibleFrame.maxY } ?? false)
        let frame = CGRect(x: r.minX - (caption == nil ? 0 : 140), y: below ? r.minY - room : r.minY, width: r.width + (caption == nil ? 0 : 280), height: r.height + room)
        window.contentView = NSHostingView(rootView: RingView(caption: caption, below: below, ring: r.size))
        window.setFrame(frame, display: true); window.alphaValue = 1; window.orderFrontRegardless()
        hide?.cancel()
        if !hold {
            if UserDefaults.standard.object(forKey: "showClicks") as? Bool ?? true { ripple.show(at: CGPoint(x: r.midX, y: r.midY)) }
            hide = Task { try? await Task.sleep(for: .milliseconds(700)); if !Task.isCancelled { self.clear() } }
        }
    }
    func clear() { window.orderOut(nil) }

    /// Accessibility measures from the top left of the main screen; windows from the bottom left.
    static func cocoa(_ f: CGRect) -> CGRect? {
        guard let main = NSScreen.screens.first else { return nil }
        let r = CGRect(x: f.minX, y: main.frame.height - f.maxY, width: f.width, height: f.height)
        return NSScreen.screens.contains(where: { $0.frame.intersects(r) }) ? r : nil
    }
}

struct RingView: View {
    let caption: String?, below: Bool, ring: CGSize
    var body: some View {
        VStack(spacing: 6) {
            if let caption, !below { bubble(caption) }
            RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor, lineWidth: 3).padding(1).frame(width: ring.width, height: ring.height)
            if let caption, below { bubble(caption) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: below ? .top : .bottom)
    }
    func bubble(_ t: String) -> some View {
        Text(t).font(.callout.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.accentColor, in: Capsule())
    }
}

/// A ripple where LordMouse is about to click, so you can see what it does.
@MainActor final class Ripple {
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    init() {
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.level = .statusBar; window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.isReleasedWhenClosed = false
    }
    func show(at p: CGPoint) {
        let size: CGFloat = 64
        window.setFrame(CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size), display: false)
        window.contentView = NSHostingView(rootView: RippleView())
        window.orderFrontRegardless()
        Task { try? await Task.sleep(for: .milliseconds(650)); window.orderOut(nil) }
    }
}
struct RippleView: View {
    @State private var on = false
    var body: some View {
        ZStack {
            Circle().stroke(Color.accentColor, lineWidth: 3).scaleEffect(on ? 1 : 0.2).opacity(on ? 0 : 1)
            Circle().fill(Color.accentColor.opacity(0.35)).frame(width: 14, height: 14)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.55)) { on = true } }
        .accessibilityHidden(true)
    }
}

/// Numbers on everything LordMouse can press in the front window, after "show numbers".
@MainActor final class Badges {
    private var windows: [NSWindow] = []
    private var expire: Task<Void, Never>?
    var showing: Bool { !windows.isEmpty }

    func show(_ controls: [LordMouseCore.Control]) {
        clear()
        guard !controls.isEmpty else { return }
        // One clear window per screen, each drawing its own badges.
        for screen in NSScreen.screens {
            let marks = controls.enumerated().compactMap { i, c -> (Int, CGPoint)? in
                guard let r = Ring.cocoa(c.frame), screen.frame.intersects(r) else { return nil }
                return (i + 1, CGPoint(x: r.minX - screen.frame.minX, y: r.maxY - screen.frame.minY))
            }
            if marks.isEmpty { continue }
            let w = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = .clear; w.ignoresMouseEvents = true; w.level = .floating; w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; w.isReleasedWhenClosed = false
            w.contentView = NSHostingView(rootView: BadgesView(marks: marks, height: screen.frame.height))
            w.setFrame(screen.frame, display: true); w.orderFrontRegardless()
            windows.append(w)
        }
        expire = Task { try? await Task.sleep(for: .seconds(90)); if !Task.isCancelled { self.clear() } }
    }
    func clear() { expire?.cancel(); windows.forEach { $0.orderOut(nil) }; windows = [] }
}
struct BadgesView: View {
    let marks: [(Int, CGPoint)], height: CGFloat
    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(marks, id: \.0) { n, p in
                Text(verbatim: String(n)).font(.system(size: 12, weight: .bold, design: .rounded)).monospacedDigit().foregroundStyle(.black)
                    .padding(.horizontal, 5).padding(.vertical, 1)
                    .background(Color.yellow, in: RoundedRectangle(cornerRadius: 4))
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.black.opacity(0.4), lineWidth: 0.5))
                    .position(x: p.x + 4, y: height - p.y + 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityHidden(true)
    }
}

/// Drag a box over part of the screen to point LordMouse at it. Esc cancels.
@MainActor final class AreaPicker {
    private var windows: [NSWindow] = []
    private var done: ((CGRect?) -> Void)?

    func pick(_ then: @escaping (CGRect?) -> Void) {
        done = then
        for screen in NSScreen.screens {
            let w = KeyWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.isOpaque = false; w.backgroundColor = NSColor.black.withAlphaComponent(0.18); w.level = .screenSaver; w.hasShadow = false
            w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; w.isReleasedWhenClosed = false
            let v = AreaView(frame: CGRect(origin: .zero, size: screen.frame.size))
            v.onDone = { [weak self] r in self?.finish(r.map { $0.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY) }) }
            w.contentView = v
            w.setFrame(screen.frame, display: true); w.makeKeyAndOrderFront(nil)
            windows.append(w)
        }
        NSApp.activate()
        NSCursor.crosshair.push()
    }
    private func finish(_ r: CGRect?) {
        NSCursor.pop()
        windows.forEach { $0.orderOut(nil) }; windows = []
        // Back to Accessibility's top-left measure.
        let top = r.flatMap { r in NSScreen.screens.first.map { CGRect(x: r.minX, y: $0.frame.height - r.maxY, width: r.width, height: r.height) } }
        done?(top.flatMap { $0.width > 12 && $0.height > 12 ? $0 : nil }); done = nil
    }
}
final class KeyWindow: NSWindow { override var canBecomeKey: Bool { true } }
final class AreaView: NSView {
    var onDone: ((CGRect?) -> Void)?
    private var start: CGPoint?, box: CGRect?
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func viewDidMoveToWindow() { window?.makeFirstResponder(self) }
    override func mouseDown(with e: NSEvent) { start = convert(e.locationInWindow, from: nil); box = nil; needsDisplay = true }
    override func mouseDragged(with e: NSEvent) {
        guard let start else { return }
        let p = convert(e.locationInWindow, from: nil)
        box = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y)); needsDisplay = true
    }
    override func mouseUp(with e: NSEvent) { onDone?(box) }
    override func keyDown(with e: NSEvent) { if e.keyCode == 53 { onDone?(nil) } }
    override func draw(_ dirty: NSRect) {
        guard let box else {
            let hint = String(localized: "Drag over the part of the screen you mean. Esc cancels.") as NSString
            let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 18, weight: .semibold), .foregroundColor: NSColor.white]
            let size = hint.size(withAttributes: a)
            hint.draw(at: CGPoint(x: bounds.midX - size.width / 2, y: bounds.midY), withAttributes: a)
            return
        }
        NSColor.clear.setFill(); box.fill(using: .copy)
        NSColor.controlAccentColor.setStroke()
        let p = NSBezierPath(roundedRect: box, xRadius: 6, yRadius: 6); p.lineWidth = 3; p.stroke()
    }
}
