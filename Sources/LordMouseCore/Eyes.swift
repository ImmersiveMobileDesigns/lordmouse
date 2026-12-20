import AppKit
import ScreenCaptureKit

/// The only code in LordMouse that takes pictures of the screen.
/// Off unless the person turns on "Let it see the screen" in Settings, and then only the front window
/// with what the app has open on top of it (or the whole screen, if the person turned that on as well),
/// only while a request runs, and only to send to the AI they chose or to read the words in it on this Mac (`Sight`). Nothing is saved.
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
        /// Where the middle of something on screen is in the picture, or nil when it isn't in it.
        public func inPicture(_ r: CGRect) -> CGPoint? {
            guard frame.width > 0, frame.height > 0, frame.contains(CGPoint(x: r.midX, y: r.midY)) else { return nil }
            return CGPoint(x: ((r.midX - frame.minX) * pixels.width / frame.width).rounded(), y: ((r.midY - frame.minY) * pixels.height / frame.height).rounded())
        }
    }

    /// A closer look at part of the last picture, in that picture's pixels, with as much detail as the screen has.
    public static func zoom(_ shot: Shot, _ pid: pid_t, x: Double, y: Double, width: Double, height: Double, whole: Bool = false) async -> Shot? {
        let a = shot.screenPoint(x: x, y: y), b = shot.screenPoint(x: x + width, y: y + height)
        let part = CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
        guard part.width >= 9, part.height >= 9, let win = Screen.window(pid).map({ Screen.node($0).frame }), !win.isEmpty else { return nil }
        if whole { return await screen(pid, part: part) }
        return await window(pid, maxEdge: max(win.width, win.height, shot.frame.width, shot.frame.height) * 1568 / max(part.width, part.height), region: part)
    }

    public static var allowed: Bool {
        #if DEBUG
        if pretend != nil { return true }
        #endif
        return CGPreflightScreenCaptureAccess()
    }
    /// Shows macOS's own question the first time. Afterwards people change it in System Settings.
    @discardableResult public static func ask() -> Bool {
        #if DEBUG
        if Pretended.instead("the screen") { return false }
        #endif
        return CGRequestScreenCaptureAccess()
    }

    /// The front window of the app, at most `maxEdge` pixels on its longer side.
    /// 1568 keeps the picture within what every supported model reads without shrinking it again.
    /// `region`: only that part of the screen, cut out of the window picture.
    public static func window(_ pid: pid_t, maxEdge: CGFloat = 1568, region: CGRect? = nil) async -> Shot? {
        guard var (image, frame) = await capture(pid, maxEdge: maxEdge) else { return nil }
        if let region {
            // Not in this window: then there is no picture, rather than one of everything.
            guard case let r = region.intersection(frame), !r.isNull, r.width > 8, r.height > 8 else { return nil }
            let sx = CGFloat(image.width) / frame.width, sy = CGFloat(image.height) / frame.height
            // Both are measured from the top left.
            if let cut = image.cropping(to: CGRect(x: (r.minX - frame.minX) * sx, y: (r.minY - frame.minY) * sy, width: r.width * sx, height: r.height * sy)) { image = cut; frame = r }
        }
        guard let jpeg = NSBitmapImageRep(cgImage: image).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { return nil }
        return Shot(jpeg: jpeg, pixels: CGSize(width: image.width, height: image.height), frame: frame)
    }

    /// A picture for LordMouse itself: to read the words in it, or to see whether a click changed anything. It stays in memory and goes to no one.
    struct Look: @unchecked Sendable { let image: CGImage; let frame: CGRect }

    /// Nil too for an app or website that is off limits, also when it only became so while the picture was taken.
    static func look(_ pid: pid_t) async -> Look? {
        guard Policy.refusal(pid) == nil, let (image, frame) = await capture(pid, maxEdge: 5120), withheld(pid) == nil, Policy.refusal(pid) == nil else { return nil }
        return Look(image: image, frame: frame)
    }

    #if DEBUG
    /// What a test puts in place of the screen, so that no test ever looks at the person's.
    struct Pretend: Sendable { var app: String?, typing = false; var picture: @Sendable () -> Look? }
    @TaskLocal static var pretend: Pretend?
    #endif

    /// Why there is no picture right now, if pictures are turned on but none can be taken.
    public static func withheld(_ pid: pid_t) -> Said? {
        #if DEBUG
        if let p = pretend { return withheld(app: p.app, typing: p.typing) }
        #endif
        return withheld(app: NSRunningApplication(processIdentifier: pid)?.bundleIdentifier, typing: Policy.secureInput)
    }
    private static func withheld(app id: String?, typing: Bool) -> Said? {
        if typing { return Said("No picture: macOS is protecting what's typed right now, as in a password field.") }
        if let id, Policy.passwordApps.contains(id) { return Said("No picture: that's a password app.") }
        return nil
    }

    /// Copies a picture of the app's front window, or of one part of it, to the clipboard, to paste anywhere.
    @MainActor public static func toClipboard(_ pid: pid_t, part: CGRect? = nil) async -> Outcome {
        guard allowed else { ask(); return .failed("macOS needs your OK first: turn on LordMouse under Screen & System Audio Recording in System Settings.") }
        if let why = withheld(pid) { return .failed(why) }
        guard var (image, frame) = await capture(pid, maxEdge: 4096, alone: true) else { return .failed("I couldn't take a picture of that window.") }
        if let part {
            let r = part.intersection(frame), sx = CGFloat(image.width) / frame.width, sy = CGFloat(image.height) / frame.height
            guard !r.isNull, r.width >= 2, r.height >= 2, let cut = image.cropping(to: CGRect(x: (r.minX - frame.minX) * sx, y: (r.minY - frame.minY) * sy, width: r.width * sx, height: r.height * sy))
            else { return .failed("That isn't inside the window, so there is nothing to take a picture of.") }
            image = cut; frame = r
        }
        let pb = NSPasteboard.general, before = Journal.clipboard()
        pb.clearContents(); pb.writeObjects([NSImage(cgImage: image, size: .zero)])
        let mine = pb.changeCount
        if let before { Journal.note(Said("Copied a picture")) { NSPasteboard.general.changeCount == mine ? await before() : false } }
        else { Journal.shared.add(.init(what: Said("Copied a picture"), place: .init(getpid()), way: .never())) }
        return part == nil ? .worked("Copied a picture of the window. Paste it anywhere with ⌘V.") : .worked("Copied a picture of that. Paste it anywhere with ⌘V.")
    }

    /// `alone`: just the window, without what is open on top of it.
    static func capture(_ pid: pid_t, maxEdge: CGFloat, alone: Bool = false) async -> (CGImage, CGRect)? {
        guard withheld(pid) == nil else { return nil }
        #if DEBUG
        if let p = pretend { return p.picture().map { ($0.image, $0.frame) } }
        #endif
        guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return nil }
        let its = Screen.window(pid), wanted = its.map { Screen.node($0).frame }
        let mine = content.windows.filter { $0.owningApplication?.processID == pid && (0..<25).contains($0.windowLayer) && $0.frame.width > 40 && $0.frame.height > 40 }
        let best = wanted.flatMap { w in mine.min { distance($0.frame, w) < distance($1.frame, w) } } ?? mine.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let win = best else { return nil }
        let (dialogs, documents) = alone ? ([], []) : dialogs(pid, besides: its)
        func dark() -> [CGRect] { Screen.secureFrames(pid, also: dialogs) + Screen.blockedFrames(its) }
        // A menu, popover or dialog is a window of its own: then both are taken together, as the person sees them.
        let over = alone ? [] : onTop(of: win.windowID, placed(), documents: documents), above = content.windows.filter { w in over.contains { $0.id == w.windowID } }
        if let display = content.displays.first(where: { $0.frame.contains(CGPoint(x: win.frame.midX, y: win.frame.midY)) }),
           let part = together(win.frame, above.map(\.frame), display: display.frame), let image = await capture([win] + above, on: display, part: part, maxEdge: maxEdge) {
            return (blackOut(image, window: part, fields: dark()), part)
        }
        let filter = SCContentFilter(desktopIndependentWindow: win)
        let scale = CGFloat(filter.pointPixelScale)
        let fit = min(1, maxEdge / (max(win.frame.width, win.frame.height) * scale))
        let config = SCStreamConfiguration()
        config.width = max(1, Int(win.frame.width * scale * fit))
        config.height = max(1, Int(win.frame.height * scale * fit))
        config.showsCursor = false
        guard let image = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return nil }
        return (blackOut(image, window: win.frame, fields: dark()), win.frame)
    }

    /// Paints over password fields, so even dots never leave the Mac, and over whatever else must not be seen.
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

/// Several windows in one picture. What belongs in it is told in WholePicture.swift.
extension Eyes {
    /// One picture of these windows, as they lie on a part of a display.
    static func capture(_ windows: [SCWindow], on display: SCDisplay, part: CGRect, maxEdge: CGFloat) async -> CGImage? {
        let filter = SCContentFilter(display: display, including: windows), scale = CGFloat(filter.pointPixelScale), fit = min(1, maxEdge / (max(part.width, part.height) * scale))
        let c = SCStreamConfiguration()
        c.sourceRect = part.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
        c.width = max(1, Int(part.width * scale * fit)); c.height = max(1, Int(part.height * scale * fit))
        c.showsCursor = false; c.ignoreShadowsDisplay = true
        return try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: c)
    }

    /// Every window that may be shown, and the parts of them that may not. Only windows known to be all right are asked for,
    /// so one that opens this very moment isn't in the picture.
    private static func showable(_ content: SCShareableContent) -> (windows: [SCWindow], dark: [CGRect]) {
        var pages: [pid_t: (fine: [CGRect], dark: [CGRect])] = [:], dark: [CGRect] = []
        let fine = content.windows.filter { w in
            guard let a = w.owningApplication, mayShow(a.bundleIdentifier, pid: a.processID) else { return false }
            guard !Preferences.blockedSites.isEmpty, let app = NSRunningApplication(processIdentifier: a.processID), PrivateWindows.opensWebsites(app) else { return true }
            // A browser: which website each of its windows shows. One that can't be told may be the blocked one.
            if pages[a.processID] == nil {
                let all = (Screen.attribute(Screen.application(a.processID), "AXWindows") as? [AXUIElement]) ?? []
                let ok = all.filter { w in !(Screen.site(in: w).map { Policy.blockedSite($0) != nil } ?? false) }
                pages[a.processID] = (ok.map { Screen.node($0).frame }, ok.flatMap { Screen.blockedFrames($0) })
                dark += pages[a.processID]!.dark
            }
            return pages[a.processID]!.fine.contains { distance($0, w.frame) < 4 }
        }
        return (fine, dark)
    }

    /// The whole screen the app is on, for the AI to see what is around it. Off unless the person turned it on.
    public static func screen(_ pid: pid_t, maxEdge: CGFloat = 1568, part: CGRect? = nil) async -> Shot? {
        guard withheld(pid) == nil else { return nil }
        #if DEBUG
        if pretend != nil { return await window(pid, maxEdge: maxEdge, region: part) }
        #endif
        guard allowed, let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) else { return nil }
        let win = Screen.window(pid).map { Screen.node($0).frame } ?? .zero, mid = CGPoint(x: win.midX, y: win.midY)
        guard let display = content.displays.first(where: { $0.frame.contains(mid) }) ?? content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { return nil }
        let area = part.map { $0.intersection(display.frame) } ?? display.frame
        guard !area.isNull, area.width > 8, area.height > 8 else { return nil }
        let (windows, dark) = showable(content)
        guard let image = await capture(windows, on: display, part: area, maxEdge: maxEdge) else { return nil }
        // It took a moment: a window may show something off limits by now, and what is typed may be protected.
        let now = showable(content), gone = windows.filter { w in !now.windows.contains { $0.windowID == w.windowID } }.map(\.frame)
        guard withheld(pid) == nil else { return nil }
        let clean = blackOut(image, window: area, fields: Screen.secureFrames(pid, also: dialogs(pid, besides: Screen.window(pid)).dialogs) + dark + now.dark + gone)
        guard let jpeg = NSBitmapImageRep(cgImage: clean).representation(using: .jpeg, properties: [.compressionFactor: 0.7]) else { return nil }
        return Shot(jpeg: jpeg, pixels: CGSize(width: clean.width, height: clean.height), frame: area)
    }
}
