import AppKit
import ScreenCaptureKit

/// The only code in LordMouse that takes pictures of the screen.
/// Off unless the person turns on "Let it see the screen" in Settings, and then only the front window,
/// only while a request runs, and only to send to the AI they chose. Nothing is saved.
/// Password fields are blacked out before a picture leaves the Mac, and there are no pictures at all
/// while macOS is protecting what is typed or a password app is in front.
public enum Eyes {
    public struct Shot: @unchecked Sendable {
        public let jpeg: Data
        public let pixels: CGSize        // size of the picture the AI sees
        public let frame: CGRect         // where the window is on screen, in points

        /// A point in the picture, as the AI gives it, to a point on screen.
        public func screenPoint(x: Double, y: Double) -> CGPoint {
            let px = min(max(x, 0), pixels.width), py = min(max(y, 0), pixels.height)
            return CGPoint(x: frame.minX + px * frame.width / pixels.width, y: frame.minY + py * frame.height / pixels.height)
        }
    }

    public static var allowed: Bool { CGPreflightScreenCaptureAccess() }
    /// Shows macOS's own question the first time. Afterwards people change it in System Settings.
    @discardableResult public static func ask() -> Bool { CGRequestScreenCaptureAccess() }

    /// The front window of the app, at most `maxEdge` pixels on its longer side.
    /// 1568 keeps the picture within what every supported model reads without shrinking it again.
    /// `region`: only that part of the screen, cut out of the window picture.
    public static func window(_ pid: pid_t, maxEdge: CGFloat = 1568, region: CGRect? = nil) async -> Shot? {
        guard var (image, frame) = await capture(pid, maxEdge: maxEdge) else { return nil }
        if let region, case let r = region.intersection(frame), !r.isNull, r.width > 8, r.height > 8 {
            let sx = CGFloat(image.width) / frame.width, sy = CGFloat(image.height) / frame.height
            // Both are measured from the top left.
            if let cut = image.cropping(to: CGRect(x: (r.minX - frame.minX) * sx, y: (r.minY - frame.minY) * sy, width: r.width * sx, height: r.height * sy)) { image = cut; frame = r }
        }
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { return nil }
        return Shot(jpeg: jpeg, pixels: CGSize(width: image.width, height: image.height), frame: frame)
    }

    /// Why there is no picture right now, if pictures are turned on but none can be taken.
    public static func withheld(_ pid: pid_t) -> String? {
        if Policy.secureInput { return "No picture: macOS is protecting what's typed right now, as in a password field." }
        if let id = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, Policy.passwordApps.contains(id) { return "No picture: that's a password app." }
        return nil
    }

    /// Copies a picture of the app's front window to the clipboard, for the person to paste anywhere.
    @MainActor public static func toClipboard(_ pid: pid_t) async -> Outcome {
        guard allowed else { ask(); return .failed("macOS needs your OK first: turn on LordMouse under Screen & System Audio Recording in System Settings.") }
        if let why = withheld(pid) { return .failed(why) }
        guard let (image, _) = await capture(pid, maxEdge: 4096) else { return .failed("I couldn't take a picture of that window.") }
        let pb = NSPasteboard.general
        pb.clearContents(); pb.writeObjects([NSImage(cgImage: image, size: .zero)])
        return .worked("Copied a picture of the window. Paste it anywhere with ⌘V.")
    }

    static func capture(_ pid: pid_t, maxEdge: CGFloat) async -> (CGImage, CGRect)? {
        guard withheld(pid) == nil else { return nil }
        guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return nil }
        let wanted = Screen.window(pid).map { Screen.node($0).frame }
        let mine = content.windows.filter { $0.owningApplication?.processID == pid && (0..<25).contains($0.windowLayer) && $0.frame.width > 40 && $0.frame.height > 40 }
        let best = wanted.flatMap { w in mine.min { distance($0.frame, w) < distance($1.frame, w) } } ?? mine.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let win = best else { return nil }
        let filter = SCContentFilter(desktopIndependentWindow: win)
        let scale = CGFloat(filter.pointPixelScale)
        let fit = min(1, maxEdge / (max(win.frame.width, win.frame.height) * scale))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(win.frame.width * scale * fit))
        config.height = max(1, Int(win.frame.height * scale * fit))
        config.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return (blackOut(image, window: win.frame, fields: Screen.secureFrames(pid)), win.frame)
    }

    /// Paints over password fields, so even dots never leave the Mac.
    static func blackOut(_ image: CGImage, window: CGRect, fields: [CGRect]) -> CGImage {
        let boxes = fields.filter { $0.intersects(window) }
        guard !boxes.isEmpty, let ctx = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                                 space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue) else { return image }
        let sx = CGFloat(image.width) / window.width, sy = CGFloat(image.height) / window.height
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        ctx.setFillColor(CGColor(gray: 0, alpha: 1))
        for f in boxes {
            // Screen points from the top left, to picture pixels from the bottom left.
            ctx.fill(CGRect(x: (f.minX - window.minX) * sx - 2, y: CGFloat(image.height) - (f.maxY - window.minY) * sy - 2, width: f.width * sx + 4, height: f.height * sy + 4))
        }
        return ctx.makeImage() ?? image
    }

    static func distance(_ a: CGRect, _ b: CGRect) -> CGFloat { abs(a.minX - b.minX) + abs(a.minY - b.minY) + abs(a.width - b.width) + abs(a.height - b.height) }
}
