import CoreGraphics

/// Whether something fills the screen: a film, a game, a slide show. LordMouse's small arrow has no place there.
public enum FullScreen {
    /// `windows`: as `CGWindowListCopyWindowInfo` gives them. `screen`: all of one screen, measured from the top left as those are.
    /// Only the app in use counts, and only a window that covers the menu bar too.
    public static func isFilled(_ windows: [[String: Any]], by pid: pid_t, _ screen: CGRect) -> Bool {
        windows.contains { w in
            guard w[kCGWindowOwnerPID as String] as? pid_t == pid, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.5, (w[kCGWindowLayer as String] as? Int ?? 0) >= 0,
                  let b = w[kCGWindowBounds as String], let r = CGRect(dictionaryRepresentation: b as! CFDictionary) else { return false }
            return r.insetBy(dx: -1, dy: -1).contains(screen)
        }
    }
}
