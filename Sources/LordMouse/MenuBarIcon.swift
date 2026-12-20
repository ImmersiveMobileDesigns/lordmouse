import AppKit

/// The pointer mouse from the app icon in one colour, drawn in a 100 × 100 box. macOS tints it to suit the menu bar.
enum MenuBarIcon {
    /// `seen`: with a dot, for as long as screen memory saves what is in the window in front.
    static func image(seen: Bool = false) -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { r in
            guard let c = NSGraphicsContext.current?.cgContext else { return false }
            c.scaleBy(x: r.width / 100, y: r.height / 100)
            let dot = CGPoint(x: 87, y: 87)
            c.addPath(seen ? shape.subtracting(disc(dot, 18)).union(disc(dot, 12)) : shape); c.fillPath()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = seen ? String(localized: "LordMouse, screen memory is on") : "LordMouse"
        return image
    }

    // The arrow is the classic pointer on an 11.5 × 19 grid, scaled by k with its tip at (x0, y0).
    private static let k = 3.6, x0 = 26.5, y0 = 20.0
    private static func a(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x0 + x * k, y: y0 + y * k) }

    private static let shape: CGPath = {
        let points = path { $0.addLines(between: [a(0, 0), a(0, 16), a(4, 12.5), a(6.8, 19), a(9.3, 18), a(6.6, 11.7), a(11.5, 11.7)]); $0.closeSubpath() }
        let arrow = points.union(stroke(points, 3))
        let earCentre = a(9, 3.5)
        var s = arrow.subtracting(disc(earCentre, 15.3)).union(disc(earCentre, 11.3))
        s = s.subtracting(disc(CGPoint(x: earCentre.x + 0.4, y: earCentre.y), 6.2))   // inner ear
        s = s.subtracting(disc(a(2, 4.4), 3))                                           // eye
        let t0 = a(8.05, 18.5)
        func o(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: t0.x + x, y: t0.y + y) }
        let tail = path {
            $0.move(to: o(0, 0))
            $0.addCurve(to: o(17.5, -1.1), control1: o(2.2, 7.6), control2: o(16.4, 7.6))
            $0.addCurve(to: o(10, -4.1), control1: o(18.1, -7), control2: o(12, -8.7))
        }
        s = s.union(stroke(tail, 4))
        let crownPoints = path {
            $0.addLines(between: [CGPoint(x: -170, y: 110), CGPoint(x: -196, y: -70), CGPoint(x: -92, y: 14), CGPoint(x: 0, y: -120),
                                  CGPoint(x: 92, y: 14), CGPoint(x: 196, y: -70), CGPoint(x: 170, y: 110)])
            $0.closeSubpath()
        }
        var t = CGAffineTransform(translationX: x0 + 4.42 * k, y: y0 - 1.6 * k).rotated(by: 26 * .pi / 180).scaledBy(x: 0.052, y: 0.052)
        let crown = crownPoints.union(stroke(crownPoints, 60)).copy(using: &t)!
        return s.subtracting(stroke(crown, 4)).union(crown)
    }()

    private static func path(_ draw: (CGMutablePath) -> Void) -> CGPath { let m = CGMutablePath(); draw(m); return m }
    private static func stroke(_ p: CGPath, _ width: Double) -> CGPath { p.copy(strokingWithWidth: width, lineCap: .round, lineJoin: .round, miterLimit: 4) }
    private static func disc(_ c: CGPoint, _ r: Double) -> CGPath { CGPath(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r), transform: nil) }
}
