import AppKit
import ApplicationServices

/// The parts of the screen where "Log Out" means the whole Mac: the Apple menu, and the question macOS asks after it.
enum MacsOwn {
    static func has(_ c: Control) -> Bool {
        // The Apple menu is called Apple in every language.
        if c.isMenu, c.label.hasPrefix("Apple > ") { return true }
        guard let ref = c.ref else { return false }
        if let pid = Screen.owner(of: ref), NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == "com.apple.loginwindow" { return true }
        var next: AXUIElement? = ref
        for _ in 0..<8 {
            guard let e = next else { return false }
            let role = Screen.attribute(e, "AXRole") as? String
            if role == "AXMenuBarItem" { return Screen.attribute(e, "AXTitle") as? String == "Apple" }
            // Only what is in a menu can be in that one.
            if e !== ref, role != "AXMenu", role != "AXMenuItem" { return false }
            next = Screen.element(e, "AXParent")
        }
        return false
    }

    /// Whether one of its commands logs out, locks the screen or forces an app to quit, by its shortcut (⇧⌘Q, ⌃⌘Q, ⌥⌘⎋): that is the same in every language.
    static func leaves(_ c: Control) -> Bool {
        guard let ref = c.ref else { return false }
        return leaves(char: Screen.attribute(ref, "AXMenuItemCmdChar") as? String, glyph: (Screen.attribute(ref, "AXMenuItemCmdGlyph") as? NSNumber)?.intValue)
    }
    static func leaves(char: String?, glyph: Int?) -> Bool { char?.lowercased() == "q" || glyph == 27 }
}
