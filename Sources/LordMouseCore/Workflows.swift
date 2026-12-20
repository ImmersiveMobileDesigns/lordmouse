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
            case .daily: return calendar.nextDate(after: after, matching: c, matchingPolicy: .nextTime)
            case .weekly: c.weekday = weekday; return calendar.nextDate(after: after, matching: c, matchingPolicy: .nextTime)
            case .weekdays:
                var t = after
                for _ in 0..<8 {
                    guard let n = calendar.nextDate(after: t, matching: c, matchingPolicy: .nextTime) else { return nil }
                    if !calendar.isDateInWeekend(n) { return n }
                    t = n
                }
                return nil
            }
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

    /// Due now: its time came since it last ran (or since it was saved), within the last 10 minutes.
    public func due(now: Date = Date(), since start: Date) -> Bool {
        guard let schedule, !steps.isEmpty, let t = schedule.next(after: max(lastRun ?? start, start).addingTimeInterval(-1)) else { return false }
        return t <= now && now.timeIntervalSince(t) < 600
    }
}

public enum Workflows {
    static var d: UserDefaults { .standard }
    public static var all: [Workflow] {
        get { (d.data(forKey: "workflows")).flatMap { try? JSONDecoder().decode([Workflow].self, from: $0) } ?? [] }
        set { d.set(try? JSONEncoder().encode(newValue), forKey: "workflows") }
    }
    public static func save(_ w: Workflow) { var a = all; if let i = a.firstIndex(where: { $0.id == w.id }) { a[i] = w } else { a.append(w) }; all = a }
    public static func delete(_ id: UUID) { all = all.filter { $0.id != id } }
    public static func ran(_ id: UUID, at t: Date = Date()) { var a = all; if let i = a.firstIndex(where: { $0.id == id }) { a[i].lastRun = t; all = a } }

    /// The workflow a request names: "morning setup", "run morning setup", "do my morning setup".
    public static func named(_ request: String) -> Workflow? {
        var n = Language.norm(request)
        for p in ["run the ", "run my ", "run ", "do the ", "do my ", "start the ", "start my ", "play my ", "play "] where n.hasPrefix(p) { n = String(n.dropFirst(p.count)); break }
        for s in [" workflow", " routine", " shortcut"] where n.hasSuffix(s) { n = String(n.dropLast(s.count)) }
        return all.first { Language.norm($0.name) == n }
    }
}
