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
                PersonTyping.isForLordMouse()
                HotKey.handlers[hk.id]?(GetEventKind(e) == UInt32(kEventHotKeyPressed))
                return noErr
            }, 2, &types, nil, nil)
            Self.installed = true
        }
        if Unseen.on { Self.handlers[id] = handler; return }      // the person's keys stay theirs while a test runs
        guard RegisterEventHotKey(UInt32(key), UInt32(modifiers), EventHotKeyID(signature: 0x4C52_444D, id: id), GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
        Self.handlers[id] = handler
    }
    deinit { if let ref { UnregisterEventHotKey(ref) }; Self.handlers[id] = nil }
}

/// Stays in front without taking the keyboard away from the app you are working in.
final class FloatingPanel: NSPanel {
    var takesKeys = true
    /// Where its lower left corner goes at a new size, so that it stays put and in sight. macOS would keep the upper edge where it is.
    var corner: ((NSSize) -> NSPoint?)?
    override func setFrame(_ r: NSRect, display: Bool) {
        super.setFrame(r.size == frame.size ? r : NSRect(origin: corner?(r.size) ?? r.origin, size: r.size), display: display)
    }
    /// A right-click that nothing in the panel wanted for itself.
    var onRightClick: ((NSEvent) -> Void)?
    override func rightMouseDown(with e: NSEvent) { if let onRightClick { onRightClick(e) } else { super.rightMouseDown(with: e) } }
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

/// LordMouse's own panel and marks are left out of screenshots and shared screens, unless the person wants them in.
/// macOS 15 and later let some apps that record the screen see them all the same.
@MainActor enum Shown {
    static func apply(_ w: NSWindow) { w.sharingType = Preferences.showInCapture ? .readOnly : .none; Unseen.hide(w) }
}

/// While one of the tests at the end of main.swift runs, LordMouse's windows are there, and pictures can be made of them, but
/// nobody sees them, they never take the keyboard, and what the person does meanwhile doesn't count. LORDMOUSE_SHOW=1 shows them.
@MainActor enum Unseen {
    #if DEBUG
    /// One of those tests runs, seen or not.
    nonisolated static let checks = Pretended.checks(ProcessInfo.processInfo.environment)
    /// The one that starts like the app does for a person: see `firstStartTest`. It is never shown.
    nonisolated static let starts: Bool = {
        guard ProcessInfo.processInfo.environment["LORDMOUSE_FIRSTSTART"] != nil else { return false }
        // It writes settings, so only as a throwaway copy. This is asked before anything reads or writes one.
        if Bundle.main.bundleIdentifier?.hasPrefix("app.lordmouse.fresh.") != true { print("FAIL start this from a bundle with an identifier of its own"); exit(2) }
        return true
    }()
    nonisolated static let on = starts || (checks && ProcessInfo.processInfo.environment["LORDMOUSE_SHOW"] == nil)
    #else
    nonisolated static let checks = false, starts = false, on = false
    #endif
    static func hide(_ w: NSWindow) { if on { w.alphaValue = 0; w.ignoresMouseEvents = true } }
    /// Brings a window to the front, for a person. A test's window only opens, behind everything else.
    static func front(_ w: NSWindow?) {
        guard let w else { return }
        if on { hide(w); w.orderBack(nil) } else { NSApp.activate(); w.makeKeyAndOrderFront(nil) }
    }
}

/// Draws a ring around the control that is about to be used. In Guide Mode it also says what to do there.
@MainActor final class Ring {
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    private var hide: Task<Void, Never>?
    private let ripple = Ripple()
    let arrow = Arrow()
    init() {
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.level = .floating; window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
    }
    /// `f` is in screen points from the top left, as Accessibility gives it.
    /// `more`: another step may follow, so the pointer waits where it is.
    func show(_ f: CGRect, hold: Bool = false, caption: String? = nil, more: Bool = false) {
        guard f.width > 1, f.height > 1, let r = Self.cocoa(f)?.insetBy(dx: -5, dy: -5) else { return }
        let room: CGFloat = caption == nil ? 0 : 34
        // The caption goes above, or below when there's no room above.
        let below = room > 0 && (NSScreen.screens.first { $0.frame.intersects(r) }.map { r.maxY + room > $0.visibleFrame.maxY } ?? false)
        let frame = CGRect(x: r.minX - (caption == nil ? 0 : 140), y: below ? r.minY - room : r.minY, width: r.width + (caption == nil ? 0 : 280), height: r.height + room)
        window.alphaValue = 1; Shown.apply(window)
        window.contentView = NSHostingView(rootView: RingView(caption: caption, below: below, ring: r.size))
        window.setFrame(frame, display: true); window.orderFrontRegardless()
        hide?.cancel()
        let p = CGPoint(x: r.midX, y: r.midY)
        if UserDefaults.standard.object(forKey: "showClicks") as? Bool ?? true { arrow.go(to: p, thing: hold ? r : nil) { if !hold { self.ripple.show(at: p) } } }
        if !hold {
            hide = Task {
                try? await Task.sleep(for: .milliseconds(700))
                if Task.isCancelled { return }
                window.orderOut(nil); if more { arrow.leave(after: 5, forget: false) } else { arrow.leave() }
            }
        }
    }
    func clear() { hide?.cancel(); window.orderOut(nil); arrow.leave() }
    /// The person stopped it: nothing goes on to where it was heading.
    func stop() { hide?.cancel(); window.orderOut(nil); arrow.clear() }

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

/// A note with an arrow beside the thing to use next, when LordMouse shows how instead of doing it.
@MainActor final class Pointer {
    private let window = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
    init() {
        window.isOpaque = false; window.backgroundColor = .clear; window.ignoresMouseEvents = true; window.level = .floating; window.hasShadow = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]; window.isReleasedWhenClosed = false
    }
    enum Side { case above, below, left, right }

    /// Where the note goes: below the thing, else above, else beside it, wherever it fits whole on the screen.
    /// Everything is measured from the bottom left. `tip` is where along the note's edge the arrow points from.
    static func place(_ target: CGRect, size: CGSize, screen: CGRect) -> (origin: CGPoint, side: Side, tip: CGFloat) {
        let gap: CGFloat = 8
        let side: Side = target.minY - gap - size.height >= screen.minY ? .below : target.maxY + gap + size.height <= screen.maxY ? .above
            : target.maxX + gap + size.width <= screen.maxX ? .right : .left
        func hold(_ v: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat { min(max(v, low), max(low, high)) }
        let across = side == .above || side == .below
        let x = across ? hold(target.midX - size.width / 2, screen.minX + 8, screen.maxX - size.width - 8) : side == .right ? target.maxX + gap : hold(target.minX - gap - size.width, screen.minX, screen.maxX)
        let y = across ? (side == .below ? target.minY - gap - size.height : target.maxY + gap) : hold(target.midY - size.height / 2, screen.minY + 8, screen.maxY - size.height - 8)
        let tip = across ? hold(target.midX - x, 20, size.width - 20) : hold(size.height - (target.midY - y), 20, size.height - 20)
        return (CGPoint(x: x, y: y), side, tip)
    }

    /// `f` is in screen points from the top left, as Accessibility gives it. With no place the note goes near the top of the screen.
    func show(_ f: CGRect, _ text: String) {
        let found = f.width > 1 ? Ring.cocoa(f) : nil
        guard let screen = (found.flatMap { r in NSScreen.screens.first { $0.frame.intersects(r) } } ?? NSScreen.main)?.visibleFrame else { return }
        let size = NSHostingView(rootView: NoteView(text: text, side: found == nil ? nil : .below, tip: 40)).fittingSize
        if let r = found {
            let p = Self.place(r.insetBy(dx: -5, dy: -5), size: size, screen: screen)
            let view = NSHostingView(rootView: NoteView(text: text, side: p.side, tip: p.tip)), real = view.fittingSize
            window.contentView = view
            window.setFrame(CGRect(origin: p.side == .above ? p.origin : CGPoint(x: p.origin.x, y: p.origin.y + size.height - real.height), size: real), display: true)
        } else {
            window.contentView = NSHostingView(rootView: NoteView(text: text, side: nil, tip: 0))
            window.setFrame(CGRect(x: screen.midX - size.width / 2, y: screen.maxY - size.height - 24, width: size.width, height: size.height), display: true)
        }
        Shown.apply(window); window.orderFrontRegardless()
    }
    func clear() { window.orderOut(nil) }
}

struct NoteView: View {
    let text: String, side: Pointer.Side?, tip: CGFloat
    var body: some View {
        switch side {
        case .below: VStack(alignment: .leading, spacing: 0) { arrow(0).padding(.leading, tip - 9); bubble }
        case .above: VStack(alignment: .leading, spacing: 0) { bubble; arrow(180).padding(.leading, tip - 9) }
        case .right: HStack(alignment: .top, spacing: 0) { arrow(-90).padding(.top, tip - 9); bubble }
        case .left: HStack(alignment: .top, spacing: 0) { bubble; arrow(90).padding(.top, tip - 9) }
        case nil: bubble
        }
    }
    var bubble: some View {
        Text(text).font(.body.weight(.semibold)).foregroundStyle(.black).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: 300, alignment: .leading).fixedSize()
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Look.amber, in: RoundedRectangle(cornerRadius: 12))
    }
    func arrow(_ turn: Double) -> some View {
        Triangle().fill(Look.amber).frame(width: 18, height: 10).rotationEffect(.degrees(turn)).frame(width: abs(turn) == 90 ? 10 : 18, height: abs(turn) == 90 ? 18 : 10)
    }
}
struct Triangle: Shape {
    func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: r.midX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY)); p.closeSubpath() } }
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
        Shown.apply(window); window.orderFrontRegardless()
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
            Shown.apply(w)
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

/// Drag a box over part of the screen to point LordMouse at it. Esc or a right-click cancels, and so does anything that would
/// leave the person with a dimmed screen: another app that comes in front, a locked screen, another display.
@MainActor final class AreaPicker {
    private var windows: [NSWindow] = [], watching: [(NotificationCenter, NSObjectProtocol)] = [], began = Date.distantPast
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
            Shown.apply(w)
            w.setFrame(screen.frame, display: true); if Unseen.on { w.orderBack(nil) } else { w.makeKeyAndOrderFront(nil) }
            windows.append(w)
        }
        began = Date()
        watch(.default, NSApplication.didResignActiveNotification); watch(.default, NSApplication.didChangeScreenParametersNotification)
        let space = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.screensDidSleepNotification] { watch(space, n) }
        watch(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"))
        guard !Unseen.on else { return }
        NSApp.activate()
        NSCursor.crosshair.push()
    }
    private func watch(_ c: NotificationCenter, _ n: Notification.Name) {
        watching.append((c, c.addObserver(forName: n, object: nil, queue: .main) { [weak self] n in
            let app = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                // LordMouse has only just come forward itself: that, and who was in front before, is still being told.
                guard let self, app?.processIdentifier != getpid(), Date().timeIntervalSince(self.began) > 0.4 else { return }
                self.finish(nil)
            }
        }))
    }
    private func finish(_ r: CGRect?) {
        guard !windows.isEmpty else { return }
        watching.forEach { $0.removeObserver($1) }; watching = []
        if !Unseen.on { NSCursor.pop() }
        windows.forEach { $0.orderOut(nil) }; windows = []
        // Back to Accessibility's top-left measure.
        let top = r.flatMap { r in NSScreen.screens.first.map { CGRect(x: r.minX, y: $0.frame.height - r.maxY, width: r.width, height: r.height) } }
        let then = done; done = nil; then?(top)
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
        box = PickedArea.between(start, p); needsDisplay = true
    }
    /// Too small to be meant: they can go on and drag another.
    override func mouseUp(with e: NSEvent) { if let box, PickedArea.meant(box) { onDone?(box) } else { start = nil; box = nil; needsDisplay = true } }
    override func rightMouseDown(with e: NSEvent) {}
    override func rightMouseUp(with e: NSEvent) { onDone?(nil) }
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
