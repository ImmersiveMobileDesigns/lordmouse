import Testing
import Foundation
@testable import LordMouseCore

@Test func numbersAndWatching() {
    #expect(Language.instant("show numbers") == .showNumbers)
    #expect(Language.instant("Hide the numbers.") == .hideNumbers)
    #expect(Language.instant("number 5") == .number(5))
    #expect(Language.instant("click number twelve") == nil)            // only one to ten as words
    #expect(Language.instant("click number 12") == .number(12))
    #expect(Language.instant("press number five") == .number(5))
    #expect(Language.instant("press 5") == nil)                       // a button named 5
    #expect(Language.instant("let me know when the upload finishes") == .watch("the upload finishes"))
    #expect(Language.instant("tell me when the build is done") == .watch("the build is done"))
    #expect(Language.instant("tell me when my next meeting is") == nil)   // a question, not a watch
    #expect(Language.instant("watch for a reply from Sam") == .watch("a reply from Sam"))
}

@Test func schedules() throws {
    var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "UTC")!
    func at(_ s: String) -> Date { try! Date(s, strategy: .iso8601) }
    let daily = Workflow.Schedule(repeats: .daily, hour: 9, minute: 0)
    #expect(daily.next(after: at("2026-12-21T08:00:00Z"), calendar: cal) == at("2026-12-21T09:00:00Z"))
    #expect(daily.next(after: at("2026-12-21T09:30:00Z"), calendar: cal) == at("2026-12-22T09:00:00Z"))
    // 26 December 2026 is a Saturday: weekdays skip to Monday.
    let weekdays = Workflow.Schedule(repeats: .weekdays, hour: 9, minute: 0)
    #expect(weekdays.next(after: at("2026-12-25T10:00:00Z"), calendar: cal) == at("2026-12-28T09:00:00Z"))
    let weekly = Workflow.Schedule(repeats: .weekly, hour: 18, minute: 30, weekday: 6)  // Fridays
    #expect(weekly.next(after: at("2026-12-21T00:00:00Z"), calendar: cal) == at("2026-12-25T18:30:00Z"))
    let once = Workflow.Schedule(repeats: .once, hour: 7, minute: 15, day: at("2026-12-30T00:00:00Z"))
    #expect(once.next(after: at("2026-12-29T00:00:00Z"), calendar: cal) == at("2026-12-30T07:15:00Z"))
    #expect(once.next(after: at("2026-12-31T00:00:00Z"), calendar: cal) == nil)
}

@Test func workflowsByName() {
    let was = Workflows.all
    Workflows.all = [Workflow(name: "Morning setup", steps: ["open Mail", "open Calendar"])]
    #expect(Workflows.named("morning setup")?.steps.count == 2)
    #expect(Workflows.named("Run my morning setup.")?.name == "Morning setup")
    #expect(Workflows.named("do the morning setup routine")?.name == "Morning setup")
    #expect(Workflows.named("open Mail") == nil)
    Workflows.all = was
}
