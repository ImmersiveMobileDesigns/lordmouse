import AppKit
import LordMouseCore
import SwiftUI

/// As high as what is in it, up to `most`. What can scroll inside gives way then, and everything else keeps its height.
struct UpTo: Layout {
    let most: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let s = v.sizeThatFits(.init(width: proposal.width, height: nil))
        return CGSize(width: s.width, height: min(s.height, most))
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: .init(bounds.size))
    }
}

/// Finds the scroll view it is in, so that Page Up and Page Down work while the cursor is in a text box below it.
@MainActor final class Pages {
    fileprivate weak var inside: NSView?
    var scroll: NSScrollView? { inside?.enclosingScrollView }
    func turn(down: Bool) {
        guard let s = scroll, let page = s.documentView else { return }
        let clip = s.contentView, step = max(clip.bounds.height - 30, 20), end = max(page.frame.height - clip.bounds.height, 0)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: min(max(clip.bounds.minY + (down == page.isFlipped ? step : -step), 0), end)))
        s.reflectScrolledClipView(clip)
    }
}
struct PageSpot: NSViewRepresentable {
    let pages: Pages
    func makeNSView(context: Context) -> NSView { let v = NSView(); pages.inside = v; return v }
    func updateNSView(_ v: NSView, context: Context) { pages.inside = v }
}

/// The exact words LordMouse asks about, never cut off: when they are longer than fits, it says that there is more and shows where.
struct ExactWords: View {
    let words: String
    static let most: CGFloat = 140
    @State private var more = false
    private let end = "words"
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            UpTo(most: Self.most) {
                ScrollView {
                    Text(words).font(.system(.body, design: .monospaced)).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading).padding(12)
                        .onGeometryChange(for: Bool.self) { $0.frame(in: .named(end)).maxY > Self.most + 8 } action: { more = $0 }
                }
                .coordinateSpace(.named(end)).scrollIndicators(more ? .visible : .automatic)
            }
            .overlay(alignment: .bottom) {
                if more { LinearGradient(colors: [Look.field.opacity(0), Look.field], startPoint: .top, endPoint: .bottom).frame(height: 28).allowsHitTesting(false) }
            }
            .background(Look.field, in: RoundedRectangle(cornerRadius: 12)).clipShape(RoundedRectangle(cornerRadius: 12)).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Look.line))
            .accessibilityLabel("Exactly this: \(words)")
            // It keeps its place once it was needed, so the buttons don't move away under the pointer.
            if long { Label("There’s more: scroll to read it all", systemImage: "arrow.down").font(.callout.weight(.medium)).opacity(more ? 1 : 0).accessibilityHidden(!more) }
        }
        .onChange(of: more) { if more { long = true } }
    }
    @State private var long = false
}

/// Stop and End: for a shaky hand they act as soon as they are pressed, as the pointer may slip off before it is let go.
struct AtOnce: ViewModifier {
    let act: () -> Void
    @GestureState private var down = false
    func body(content: Content) -> some View {
        if Preferences.steady {
            // The button under it stays for the keyboard and VoiceOver, and gets no click of its own.
            content.overlay {
                Color.clear.contentShape(Rectangle()).accessibilityHidden(true)
                    .gesture(DragGesture(minimumDistance: 0).updating($down) { _, s, _ in s = true }).onChange(of: down) { if down { act() } }
            }
        } else { content }
    }
}
extension View { func atOnce(_ act: @escaping () -> Void) -> some View { modifier(AtOnce(act: act)) } }

/// Over LordMouse's icon in its panel: a click opens the menu, and dragging it still moves the panel.
struct MenuSpot: NSViewRepresentable {
    let open: @MainActor (NSView) -> Void
    func makeNSView(context: Context) -> Spot { let v = Spot(); v.open = open; return v }
    func updateNSView(_ v: Spot, context: Context) { v.open = open }

    final class Spot: NSView {
        var open: @MainActor (NSView) -> Void = { _ in }
        override var mouseDownCanMoveWindow: Bool { false }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) {
            guard let w = window else { return }
            while let next = w.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
                if next.type == .leftMouseUp { open(self); return }
                if hypot(next.locationInWindow.x - e.locationInWindow.x, next.locationInWindow.y - e.locationInWindow.y) > 3 { w.performDrag(with: e); return }
            }
        }
        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .menuButton }
        override func accessibilityLabel() -> String? { String(localized: "LordMouse menu") }
        override func accessibilityPerformPress() -> Bool { open(self); return true }
    }
}
