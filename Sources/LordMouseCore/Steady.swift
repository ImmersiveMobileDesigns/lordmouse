import AppKit

/// For a shaky hand, a head or eye tracker, or a mouse that jitters: tells a clear, deliberate use of the mouse from small constant
/// movement, stray clicks and nudges of the wheel. Off until the person turns it on in Settings > Control.
///
/// It only decides whether LordMouse pauses by itself for the mouse. Esc, the Stop button and a spoken stop don't come here, so
/// they work at once whatever it says.
public struct Steady: Sendable {
    public enum Did: Equatable, Sendable { case move, press, release, wheel(Double) }

    /// The pointer's place is taken as its middle over this long, in seconds: longer than one swing of a tremor, so the swings
    /// cancel out and only going somewhere is left.
    private static let settle = 0.4
    /// The way from there to here is made within this long. Slower is drifting, as a head does.
    private static let reach = 1.0
    /// How far a clear move goes, in points: about two centimetres on most screens. And how much further than it shakes by itself.
    private static let far = 80.0, beyondShaking = 1.5
    /// A click counts for this long after a clear move: a shaky hand needs time to settle on a button.
    private static let clickWithin = 10.0
    /// Scrolling counts after this many points the same way within a second.
    private static let wheel = 120.0
    /// After LordMouse moved the pointer itself, where it is says nothing about the person for this long.
    private static let ourTime = 0.25

    private var trail: [(at: Double, p: CGPoint)] = [], looked = 0.0, moved: Double?, held = false, wheels: [(at: Double, by: Double)] = [], ours: Double?
    public init() {}

    /// LordMouse used the pointer itself: what comes next starts from wherever that left it.
    public mutating func ours(_ now: Double) { ours = now; trail = [] }

    /// Whether this is the person using the mouse on purpose.
    public mutating func uses(_ now: Double, _ at: CGPoint, _ did: Did) -> Bool {
        if let t = ours, now < t + Self.ourTime { trail = [] } else { catchUp(now); note(now, at) }
        switch did {
        case .move:
            if now < looked + 0.04 { return false }
            looked = now
            let went = went(now)
            if went { moved = now }
            return went && held      // a press that begins as a stray one, and then clearly goes somewhere: dragging
        case .press:
            held = true
            if went(now) { moved = now }
            guard let m = moved, now <= m + Self.clickWithin else { return false }
            moved = now               // clicking on and on in one place goes on being use
            return true
        case .release:
            defer { held = false }
            let dragged = held && went(now)
            if dragged { moved = now }
            return dragged
        case .wheel(let by):
            wheels.append((now, by)); wheels.removeAll { $0.at < now - 1 }
            let same = wheels.filter { ($0.by < 0) == (by < 0) }.reduce(0) { $0 + abs($1.by) }, other = wheels.reduce(0) { $0 + abs($1.by) } - same
            return same >= Self.wheel && other * 3 <= same
        }
    }

    /// A pointer that stands still sends nothing, so a quick move only shows once it is looked at from a little later.
    private mutating func catchUp(_ now: Double) {
        guard let last = trail.last?.at else { return }
        var t = max(looked, last) + 0.1
        while t < now, t <= last + Self.reach + Self.settle { if went(t) { moved = t }; t += 0.1 }
    }
    private mutating func note(_ now: Double, _ p: CGPoint) {
        if let l = trail.last, now < l.at + 0.008 { trail[trail.count - 1].p = p } else { trail.append((now, p)) }
        // One from before the time looked at is kept: that is where it stood when that time began.
        while trail.count > 1, trail[1].at <= now - Self.reach - Self.settle { trail.removeFirst() }
    }
    /// The middle of where it was between two moments, and how far it strayed from that on average.
    private func stay(_ from: Double, _ to: Double) -> (CGPoint, Double) {
        var parts: [(t: Double, p: CGPoint)] = []
        for (i, e) in trail.enumerated() {
            let began = i == 0 ? from : max(e.at, from), ended = i + 1 < trail.count ? min(trail[i + 1].at, to) : to
            if ended > began { parts.append((ended - began, e.p)) }
        }
        func mean(_ f: (CGPoint) -> Double) -> Double { parts.reduce(0) { $0 + $1.t * f($1.p) } / (to - from) }
        let mid = CGPoint(x: mean { $0.x }, y: mean { $0.y })
        return (mid, mean { pow($0.x - mid.x, 2) + pow($0.y - mid.y, 2) }.squareRoot())
    }
    /// Whether the pointer clearly went somewhere just now, rather than shaking where it is.
    private func went(_ now: Double) -> Bool {
        if trail.count < 2 { return false }
        let (here, shakes) = stay(now - Self.settle, now)
        return (0...6).contains { i in
            let to = now - Self.settle - (Self.reach - Self.settle) * Double(i) / 6
            let (there, shook) = stay(to - Self.settle, to), far = hypot(here.x - there.x, here.y - there.y)
            // The calmer of the two: on the way somewhere the pointer strays a lot without shaking.
            return far >= Self.far && far >= Self.beyondShaking * min(shakes, shook)
        }
    }
}
