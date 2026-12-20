import Foundation
import Testing
@testable import LordMouseCore

@Suite struct ScheduleTests {
    static func at(_ s: String) -> Date { try! Date(s.replacingOccurrences(of: " ", with: "T") + ":00Z", strategy: .iso8601) }
    static func place(_ zone: String) -> Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: zone)!; return c }
    static func flow(_ s: Workflow.Schedule, last: Date? = nil) -> Workflow { var w = Workflow(name: "Morning", steps: ["open Mail"], schedule: s); w.lastRun = last; return w }
    static func plan(_ r: Workflow.Schedule.Repeat, _ h: Int, _ m: Int) -> Workflow.Schedule { .init(repeats: r, hour: h, minute: m) }
    let at = Self.at, utc = Self.place("UTC"), day = 86_400.0

    @Test func missedRuns() {
        let nine = at("2026-12-21 09:00"), open = at("2026-12-20 07:00"), dayBefore = at("2026-12-20 09:00") + 12
        func due(_ last: Date?, _ now: Date, _ since: Date? = nil) -> Date? { Self.flow(Self.plan(.daily, 9, 0), last: last).due(now: now, since: since ?? open, calendar: utc) }
        #expect(due(dayBefore, nine - 1) == nil)
        for late in [0.0, 25, 300, 599] { #expect(due(dayBefore, nine + late) == nine, "\(late) s late") }
        // Asleep, locked or busy for longer than that: it waits for the next day, and then runs.
        for late in [600.0, 3600, 80_000] { #expect(due(dayBefore, nine + late) == nil, "\(late) s late") }
        #expect(due(dayBefore, nine + day + 20) == nine + day)
        #expect(due(dayBefore, nine + 40 * day + 20) == nine + 40 * day)
        // Not again after it ran or was skipped, nor after a run by hand while it waited.
        #expect(due(nine + 30, nine + 60) == nil && due(nine, nine) == nil)
        // Run by hand before its time, it still comes.
        #expect(due(nine - 60, nine + 5) == nine)
        // LordMouse was opened after its time.
        #expect(due(dayBefore, nine + 120, nine + 60) == nil)
        #expect(due(nil, nine + 120) == nine)
        // Nothing to do, or no schedule: never.
        var w = Self.flow(Self.plan(.daily, 9, 0)); w.steps = []
        #expect(w.due(now: nine, since: open, calendar: utc) == nil)
        w = Self.flow(Self.plan(.daily, 9, 0)); w.schedule = nil
        #expect(w.due(now: nine, since: open, calendar: utc) == nil)
        // A single day that was missed doesn't come back.
        let once = Self.flow(.init(repeats: .once, hour: 9, minute: 0, day: at("2026-12-21 00:00")))
        #expect([599.0, 600, day].map { once.due(now: nine + $0, since: open, calendar: utc) } == [nine, nil, nil])
    }

    @Test func theClockIsSet() {
        let nine = at("2026-12-21 09:00")
        func due(_ last: Date, _ now: Date, _ since: Date) -> Date? { Self.flow(Self.plan(.daily, 9, 0), last: last).due(now: now, since: since, calendar: utc) }
        var watch = Workflows.Watch(since: nine - 7200)
        // Forward over its time by a little: it runs. By much: it was missed.
        #expect(due(.distantPast, nine + 300, watch.look(nine + 300)) == nine)
        #expect(due(.distantPast, nine + 7200, watch.look(nine + 7200)) == nil)
        // Back to before a run: the same 9:00 comes again and isn't run twice, but the next day's is.
        #expect(watch.look(nine - 1800) == nine - 7200)
        #expect(due(nine + 15, nine + 5, watch.look(nine + 5)) == nil)
        #expect(due(nine + 15, nine + day + 5, watch.look(nine + day + 5)) == nine + day)
        // LordMouse was opened, and this one ran, with the clock a year ahead. Put right, neither holds it up.
        let year = nine + 365 * day
        var wrong = Workflows.Watch(since: year)
        #expect(due(year, nine + 5, wrong.look(nine - 600)) == nine)
        #expect(wrong.look(nine + 60) == nine - 600)
    }

    @Test func itGoesByTheClockOnTheWall() {
        let nine = Self.plan(.daily, 9, 0), from = at("2026-12-21 00:00")
        for (zone, first) in [("Europe/Berlin", "2026-12-21 08:00"), ("Asia/Kolkata", "2026-12-21 03:30"), ("America/Los_Angeles", "2026-12-21 17:00"), ("Pacific/Kiritimati", "2026-12-21 19:00")] {
            #expect(nine.next(after: from, calendar: Self.place(zone)) == at(first), "\(zone)")
        }
        // It ran at 9:00 in Berlin, and the Mac flew on to New York: 9:00 comes there as well.
        #expect(Self.flow(nine, last: at("2026-12-21 08:00") + 15).due(now: at("2026-12-21 14:01"), since: .distantPast, calendar: Self.place("America/New_York")) == at("2026-12-21 14:00"))
    }

    @Test func daylightSaving() {
        let berlin = Self.place("Europe/Berlin"), nine = Self.plan(.daily, 9, 0), night = Self.plan(.daily, 2, 30)
        // Spring: 2:00 becomes 3:00. 9:00 stays 9:00, 23 hours later. 2:30 isn't there that day, and it runs as the clock jumps.
        #expect(nine.next(after: at("2026-03-28 08:00"), calendar: berlin) == at("2026-03-29 07:00"))
        #expect(night.next(after: at("2026-03-28 12:00"), calendar: berlin) == at("2026-03-29 01:00"))
        #expect(night.next(after: at("2026-03-29 01:00"), calendar: berlin) == at("2026-03-30 00:30"))
        // Autumn: 3:00 becomes 2:00, so 2:30 comes twice. It runs the first time only.
        #expect(night.next(after: at("2026-10-24 12:00"), calendar: berlin) == at("2026-10-25 00:30"))
        #expect(nine.next(after: at("2026-10-24 12:00"), calendar: berlin) == at("2026-10-25 08:00"))
        let w = Self.flow(night, last: at("2026-10-25 00:30") + 15)
        for minute in 0..<180 { #expect(w.due(now: at("2026-10-25 00:31") + Double(minute) * 60, since: .distantPast, calendar: berlin) == nil, "again \(minute) minutes on") }
    }

    @Test func theFirstThatWasDueGoesFirst() {
        let nine = at("2026-12-21 09:00")
        func named(_ n: String, _ m: Int?, last: Date? = nil) -> Workflow { var w = Self.flow(Self.plan(.daily, 9, m ?? 0), last: last); w.name = n; if m == nil { w.schedule = nil }; return w }
        func first(_ all: [Workflow]) -> String? { Workflows.firstDue(now: nine + 240, since: .distantPast, among: all, calendar: utc)?.flow.name }
        #expect(first([named("late", 3), named("none", nil), named("early", 0)]) == "early")
        #expect(first([named("late", 3), named("early", 0, last: nine + 200)]) == "late")
        #expect(first([named("late", 3, last: nine + 230), named("early", 0, last: nine + 200)]) == nil && first([]) == nil)
    }

    @Test func theCountdownMakesWay() {
        let nine = at("2026-12-21 09:00"), w = Self.flow(Self.plan(.daily, 9, 0))
        func goes(_ late: Double, locked: Bool = false, _ all: [Workflow]? = nil) -> Bool { w.mayGoOn(due: nine, now: nine + late, locked: locked, among: all ?? [w]) }
        // One that began at the last moment still gets to its end.
        for late in [0.0, 30, 609] { #expect(goes(late), "\(late)") }
        #expect(!goes(30, locked: true) && !goes(30, []))
        var changed = w; changed.schedule?.hour = 10
        #expect(!goes(30, [changed]))
        // The Mac slept in the middle of it, or the clock was set back: it never runs hours late.
        for late in [660, 10_800, -5, -3600] as [Double] { #expect(!goes(late), "\(late)") }
    }

    /// Where a request came from is a label only LordMouse gives.
    @Test func noAgentIsCalledLikeASchedule() {
        for n in ["Scheduled", "workflow", " Workflow. "] { #expect(AgentName.clean(n, phones: []) == nil) }
        func e(_ via: String) -> History.Entry { .init(app: "Mail", request: "x", via: via, ai: "This Mac", outcomes: [], steps: []) }
        #expect([e("workflow"), e("scheduled"), e("link")].askedByPerson(phones: []).map(\.via) == ["workflow"])
    }
}
