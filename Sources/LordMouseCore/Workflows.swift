import AppKit

/// Saved requests that run by name ("run my morning setup"), from the menu, or on a schedule.
public struct Workflow: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    /// Requests, done in order, each like something typed into LordMouse.
    public var steps: [String]
    public var schedule: Schedule?
    public var lastRun: Date?

    public init(name: String, steps: [String], schedule: Schedule? = nil) { self.name = name; self.steps = steps; self.schedule = schedule }

    public struct Schedule: Codable, Equatable, Sendable {
        public enum Repeat: String, Codable, CaseIterable, Sendable {
            case daily, weekdays, weekly, once
            public var title: String { switch self { case .daily: "Every day"; case .weekdays: "Weekdays"; case .weekly: "Every week"; case .once: "Once" } }
        }
        public var repeats: Repeat
        public var hour: Int, minute: Int
        /// For weekly: 1 is Sunday. For once: the day.
        public var weekday: Int = 2
        public var day: Date?
        public init(repeats: Repeat, hour: Int, minute: Int, weekday: Int = 2, day: Date? = nil) {
            self.repeats = repeats; self.hour = hour; self.minute = minute; self.weekday = weekday; self.day = day
        }

        /// The next time after `after` that this should run.
        public func next(after: Date, calendar: Calendar = .current) -> Date? {
            var c = DateComponents(); c.hour = hour; c.minute = minute; c.second = 0
            switch repeats {
            case .once:
                guard let day else { return nil }
                var d = calendar.dateComponents([.year, .month, .day], from: day); d.hour = hour; d.minute = minute
                let t = calendar.date(from: d)
                return t.flatMap { $0 > after ? $0 : nil }
            case .daily: return Self.first(c, after: after, calendar)
            case .weekly: c.weekday = weekday; return Self.first(c, after: after, calendar)
            case .weekdays:
                var t = after
                for _ in 0..<8 {
                    guard let n = Self.first(c, after: t, calendar) else { return nil }
                    if !calendar.isDateInWeekend(n) { return n }
                    t = n
                }
                return nil
            }
        }
        /// When the clock shows this next. In autumn an hour comes twice in one night, and only the first time counts: else it would run again.
        private static func first(_ c: DateComponents, after: Date, _ calendar: Calendar) -> Date? {
            var t = after
            while let n = calendar.nextDate(after: t, matching: c, matchingPolicy: .nextTime) {
                guard let once = calendar.nextDate(after: calendar.startOfDay(for: n).addingTimeInterval(-1), matching: c, matchingPolicy: .nextTime), once < n else { return n }
                t = n
            }
            return nil
        }
        public var summary: String {
            let time = DateComponents(calendar: .current, hour: hour, minute: minute).date?.formatted(date: .omitted, time: .shortened) ?? "\(hour):\(minute)"
            switch repeats {
            case .daily: return "Every day at \(time)"
            case .weekdays: return "Weekdays at \(time)"
            case .weekly: return "Every \(Calendar.current.weekdaySymbols[(weekday - 1) % 7]) at \(time)"
            case .once: return "On \(day?.formatted(date: .abbreviated, time: .omitted) ?? "a day") at \(time)"
            }
        }
    }

    /// How long after its time a run may still start.
    static let grace = 600.0
    /// How much later than that a countdown may end: it takes a while itself, and it may begin at the last moment.
    static let slack = 60.0

    /// The time this should have started and still may: within the last ten minutes, since LordMouse was opened (`since`), and not one
    /// that has run, was skipped, or was over already when the schedule was set. Nil: nothing to start now.
    public func due(now: Date = Date(), since start: Date, calendar: Calendar = .current) -> Date? {
        guard let schedule, !steps.isEmpty else { return nil }
        // A date well ahead of now is from when the clock was wrong. It must not hold up the schedule until then.
        let last = lastRun.flatMap { $0 <= now.addingTimeInterval(86_400) ? $0 : nil } ?? .distantPast
        // Counted from ten minutes ago, so a time that was missed is over and doesn't stand in the way of the next one.
        guard let t = schedule.next(after: max(now.addingTimeInterval(-Self.grace), start, last), calendar: calendar), t <= now else { return nil }
        return t
    }
    /// Whether a countdown for this may go on: nothing can be pressed on a locked screen, a workflow that was changed or deleted
    /// meanwhile isn't this one any more, and after a sleep in the middle of it its time is long over.
    public func mayGoOn(due: Date, now: Date = Date(), locked: Bool, among all: [Workflow] = Workflows.all) -> Bool {
        let late = now.timeIntervalSince(due)
        return !locked && all.contains(self) && late >= 0 && late < Self.grace + Self.slack
    }
}

public enum Workflows {
    static var d: UserDefaults { .standard }
    public static var all: [Workflow] {
        get { (d.data(forKey: "workflows")).flatMap { try? JSONDecoder().decode([Workflow].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "workflows") }
    }
    /// It may have run while it was being changed: the later time counts, or it would run once more.
    public static func save(_ w: Workflow) {
        var a = all, w = w
        if let i = a.firstIndex(where: { $0.id == w.id }) { w.lastRun = [w.lastRun, a[i].lastRun].compactMap { $0 }.max(); a[i] = w } else { a.append(w) }
        all = a
    }
    public static func delete(_ id: UUID) { all = all.filter { $0.id != id } }
    public static func ran(_ id: UUID, at t: Date = Date()) { var a = all; if let i = a.firstIndex(where: { $0.id == id }) { a[i].lastRun = t; all = a } }

    /// Which times count: those since LordMouse was opened, or since the clock was set back to before that.
    public struct Watch: Sendable {
        public private(set) var since: Date
        public init(since: Date = Date()) { self.since = since }
        public mutating func look(_ now: Date = Date()) -> Date { since = min(since, now); return since }
    }
    /// The one whose time came first, and that time.
    public static func firstDue(now: Date = Date(), since start: Date, among all: [Workflow] = all, calendar: Calendar = .current) -> (flow: Workflow, at: Date)? {
        all.compactMap { w in w.due(now: now, since: start, calendar: calendar).map { (w, $0) } }.min { $0.1 < $1.1 }
    }

    static let runs = ["run the ", "run my ", "run ", "do the ", "do my ", "start the ", "start my ", "start ", "play my ", "play "]
    /// The workflow a request names: "morning setup", "run morning setup", "do my morning setup".
    public static func named(_ request: String) -> Workflow? { named(request, among: all) }
    static func named(_ request: String, among all: [Workflow]) -> Workflow? {
        var n = Language.norm(request)
        for p in runs where n.hasPrefix(p) { n = String(n.dropFirst(p.count)); break }
        for s in [" workflow", " routine", " shortcut"] where n.hasSuffix(s) { n = String(n.dropLast(s.count)) }
        if let w = all.first(where: { Language.norm($0.name) == n }) { return w }
        // "Starte Morgenroutine", "朝の準備を起動して".
        guard let f = Words.find(request), f.say == .start else { return nil }
        return all.first { Words.plain($0.name) == Words.plain(f.x) }
    }
}
