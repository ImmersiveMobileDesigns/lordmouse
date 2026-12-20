import Foundation

/// What can be gone on with: the latest task that was cut short, and the latest that ended some other way with something left to do.
public struct LeftTasks: Sendable {
    public private(set) var tasks: [Unfinished] = []
    private let place: Kept?
    /// Nothing at all was asked since the latest of them. Then a bare "carry on" can be about it.
    public private(set) var isLast = true
    /// The one that was cut short when LordMouse closed last, which it tells about when it opens.
    public private(set) var cutNow: Unfinished?
    public init() { place = nil }
    /// `place`: where they are written. Tests put their own here.
    init(place: Kept) { self.place = place }

    /// What there is when LordMouse opens. A task that still counts as running was cut short.
    public static func atStart(_ now: Date = Date()) -> LeftTasks { read(.real, now) }
    static func read(_ place: Kept, _ now: Date = Date()) -> LeftTasks {
        var k = LeftTasks(place: place)
        // What macOS doesn't let it read now is left as it is, for the next time. A task kept in plain words by an old version is known, and stays there.
        if place.isLocked { if let u = place.read(), u.isFresh(now) { k.tasks = [u]; k.cutNow = u }; return k }
        k.tasks = place.readOthers().filter { $0.isFresh(now) }
        if let u = place.read(), u.isFresh(now) { k.add(u); k.cutNow = u } else { k.save() }
        place.forget()
        return k
    }

    /// `cut`: only one that was cut short, which the menu offers. The others ended in front of the person.
    public func latest(cut: Bool = false, _ now: Date = Date()) -> Unfinished? { History.keepDays > 0 ? tasks.last { $0.isFresh(now) && (!cut || $0.end == .cut) } : nil }
    /// One of each is enough. The newest comes last.
    public mutating func add(_ u: Unfinished) {
        tasks.removeAll { ($0.end == .cut) == (u.end == .cut) || $0.request == u.request }
        tasks.append(u); isLast = true
        save()
    }
    /// It was gone on with, done anew, or the person wants to hear no more of it.
    public mutating func drop(_ request: String) {
        let n = Language.norm(request), left = tasks.filter { Language.norm($0.request) != n }
        if left.count != tasks.count { tasks = left; save() }
    }
    public mutating func clear() { tasks = []; cutNow = nil; save() }
    /// Something else was asked.
    public mutating func movedOn() { isLast = false }

    /// History was turned off.
    public static func erase() { Kept.real.forgetAll() }

    private func save() { place?.write(History.keepDays > 0 ? tasks.compactMap(\.sifted) : []) }
}
