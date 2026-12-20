import AppKit
import ApplicationServices

/// A page can hold a part of another website: a payment form, a map, a chat. When the person blocked that one, LordMouse stays out of
/// that part: it is black in pictures, isn't read, and nothing is pressed or typed in it. `Policy.refusal` is about the page itself.
/// Finding these parts takes a walk through the page, so nothing is looked for while no website is blocked.
extension Screen {
    /// Whether this is a page, or a page inside a page, of a website the person blocked.
    static func isBlockedPage(_ e: AXUIElement, role: String) -> Bool {
        guard role == "AXWebArea", !Preferences.blockedSites.isEmpty, let u = (attribute(e, "AXURL") as? NSURL) as URL?, let host = u.host() else { return false }
        return Policy.blockedSite(host) != nil
    }

    /// Where the parts of a window are that belong to a blocked website.
    static func blockedFrames(_ window: AXUIElement?) -> [CGRect] {
        guard !Preferences.blockedSites.isEmpty, let window else { return [] }
        let r = Reader(window, ends: 0, sure: true)
        var stack: [(AXUIElement, CGRect)] = [(window, r.node(window).frame)], seen = 0, out: [CGRect] = []
        while let (e, around) = stack.popLast(), seen < 6000 {
            seen += 1
            let n = r.node(e)
            if isBlockedPage(e, role: n.role) { out.append(shown(n.frame, in: around)); continue }
            for k in r.inside(e, n) { stack.append((k, n.frame)) }
        }
        return out
    }
    /// A page inside a page can say it is as long as all of it. Only what fits in its frame shows.
    static func shown(_ page: CGRect, in around: CGRect) -> CGRect {
        let r = page.intersection(around)
        return r.isNull || r.isEmpty ? page : r
    }

    /// Whether something on screen is in such a part.
    static func isInBlockedPage(_ e: AXUIElement?) -> Bool {
        guard !Preferences.blockedSites.isEmpty else { return false }
        var next = e
        for _ in 0..<80 {
            guard let e = next else { return false }
            if isBlockedPage(e, role: attribute(e, "AXRole") as? String ?? "") { return true }
            next = element(e, "AXParent")
        }
        return false
    }
}

extension Agent {
    static let offLimitsHere = Done(text: "That belongs to a website the user put off limits. Leave it alone.", error: true)
    static let cursorOffLimits = Done(text: "The keyboard is in a part of the page that belongs to a website the user put off limits. Press something outside it first, or press tab.", error: true)

    /// Why a step isn't done: it would be in a part of the page that belongs to a blocked website.
    func inBlockedPart(_ call: Cloud.Call, _ pid: pid_t) -> Done? {
        guard anyBlocked() else { return nil }
        for k in ["id", "from", "to"] { if let c = call.int(k).flatMap({ controls[$0] }), blockedPart(c, nil, pid) { return Self.offLimitsHere } }
        if ["click", "hover", "drag"].contains(call.name) {
            for (x, y) in [("x", "y"), ("to_x", "to_y")] {
                if let x = call.int(x), let y = call.int(y), blockedPart(nil, spot(x, y, pid: pid), pid) { return Self.offLimitsHere }
            }
        }
        // The keyboard may be in one. It may only leave it.
        let leaves = call.name == "keys" && ["tab", "shift+tab", "esc"].contains(call.string("keys").flatMap(KeyCombo.canonical) ?? "")
        let types = ["copy", "keys"].contains(call.name) || (["type", "paste"].contains(call.name) && call.int("id") == nil)
        return types && !leaves && blockedPart(nil, nil, pid) ? Self.cursorOffLimits : nil
    }

    /// Whether a thing, a spot, or else what the keyboard is in, belongs to a blocked website.
    static func isBlockedPart(_ c: Control?, _ p: CGPoint?, _ pid: pid_t) -> Bool {
        if let c { return Screen.isInBlockedPage(c.ref) || (c.ref == nil && Screen.blockedFrames(Screen.window(pid)).contains { $0.contains(CGPoint(x: c.frame.midX, y: c.frame.midY)) }) }
        guard let p else { return Screen.isInBlockedPage(Screen.focused(pid)) }
        return Screen.isInBlockedPage(Screen.control(at: p, in: pid)?.ref) || Screen.blockedFrames(Screen.window(pid)).contains { $0.contains(p) }
    }
}
