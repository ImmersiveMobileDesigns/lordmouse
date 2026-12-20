import AppKit

/// What belongs in a picture besides the window itself: what the app has open on top of it, or, only if the person turned that on,
/// everything else on the screen. The pictures themselves are taken in Eyes.swift.
extension Eyes {
    /// A window on the screen, as the list of them has it.
    struct Placed: Equatable { let id: CGWindowID, pid: pid_t, layer: Int, frame: CGRect }

    /// All of them, the one in front first.
    static func placed() -> [Placed] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.compactMap { w in
            guard let id = w[kCGWindowNumber as String] as? CGWindowID, let pid = w[kCGWindowOwnerPID as String] as? pid_t, let layer = w[kCGWindowLayer as String] as? Int,
                  (w[kCGWindowAlpha as String] as? Double ?? 1) > 0, let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b) else { return nil }
            return .init(id: id, pid: pid, layer: layer, frame: r)
        }
    }

    /// The level macOS puts open menus on.
    static let menuLayer = Int(CGWindowLevelForKey(.popUpMenuWindow))

    /// The app's menus, popovers, sheets and dialogs that are open over this window. `documents`: its other ordinary windows, which are none of that.
    static func onTop(of main: CGWindowID, _ all: [Placed], documents: [CGRect]) -> [Placed] {
        guard let at = all.firstIndex(where: { $0.id == main }) else { return [] }
        let win = all[at]
        return all[..<at].filter { w in
            guard w.pid == win.pid, w.frame.width > 4, w.frame.height > 4, !documents.contains(where: { distance($0, w.frame) < 4 }) else { return false }
            if w.layer == menuLayer { return true }
            // Some apps keep a see-through window over everything. It shows nothing.
            return (0..<menuLayer).contains(w.layer) && w.frame.intersects(win.frame) && !(w.frame != win.frame && w.frame.contains(win.frame))
        }
    }

    /// The part of the screen that holds the window and what is on top of it. Nil when it doesn't fit on one display: then the window alone is pictured.
    static func together(_ win: CGRect, _ others: [CGRect], display: CGRect) -> CGRect? {
        guard !others.isEmpty, display.insetBy(dx: -1, dy: -1).contains(win) else { return nil }
        let r = others.reduce(win) { $0.union($1) }.intersection(display)
        return r.isNull || r.width < 1 || r.height < 1 ? nil : r.integral.intersection(display)
    }

    /// The app's windows that aren't an ordinary window of its own: dialogs and panels, whose password fields count as well.
    static func dialogs(_ pid: pid_t, besides main: AXUIElement?) -> (dialogs: [AXUIElement], documents: [CGRect]) {
        let all = ((Screen.attribute(Screen.application(pid), "AXWindows") as? [AXUIElement]) ?? []).filter { !Agent.same($0, main) }
        let ordinary = all.filter { Screen.attribute($0, "AXSubrole") as? String == "AXStandardWindow" }
        return (all.filter { w in !ordinary.contains { CFEqual($0, w) } }, ordinary.map { Screen.node($0).frame })
    }

    // MARK: the whole screen

    /// Whether an app's windows may be in a picture of the whole screen. The windows macOS has of its own have no name.
    static func mayShow(_ id: String?, pid: pid_t) -> Bool {
        if pid == getpid() || id?.hasPrefix("app.lordmouse") == true { return false }
        guard let id, !id.isEmpty else { return !Preferences.onlyListed }
        if Policy.passwordApps.contains(id) { return false }
        return Preferences.onlyListed ? Preferences.allowedApps.contains(id) : !Preferences.blockedApps.contains(id)
    }
}

extension Eyes.Shot {
    /// Where a part of the screen is in the picture, cut to it.
    func box(_ r: CGRect) -> CGRect? {
        let r = r.intersection(frame)
        guard !r.isNull, r.width >= 1, r.height >= 1, frame.width > 0, frame.height > 0 else { return nil }
        let sx = pixels.width / frame.width, sy = pixels.height / frame.height
        return CGRect(x: ((r.minX - frame.minX) * sx).rounded(), y: ((r.minY - frame.minY) * sy).rounded(), width: (r.width * sx).rounded(), height: (r.height * sy).rounded())
    }
}
