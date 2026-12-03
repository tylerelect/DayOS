import Foundation
import Testing
@testable import DayCore

struct CalendarDailyPlanTests {
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Detroit")!; return c }
    @Test func allDayDatesRemainLocalAndEndIsExclusive() throws {
        let day = try #require(PlannerDates.calendarInstant("2026-12-02", calendar: calendar))
        var r = Record(kind: "event", title: "All-day event", start: "2026-12-02", end: "2026-12-04")
        r.allDay = true; r.calendarOverride = true
        #expect(PlannerDates.isAllDay(r, calendar: calendar))
        #expect(PlannerDates.onDay(r, day: day, calendar: calendar))
        #expect(PlannerDates.onDay(r, day: day.addingTimeInterval(86400), calendar: calendar))
        #expect(!PlannerDates.onDay(r, day: day.addingTimeInterval(172800), calendar: calendar))
        #expect(CalendarLayout.blocks([r], day: day, calendar: calendar).isEmpty)
        #expect(try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(r)) == r)
    }
    @Test func daylightSavingAndInstantMarkersUseWallClock() throws {
        let day = try #require(PlannerDates.instant("2026-03-08T12:00:00Z"))
        let r = Record(kind: "event", title: "Morning", start: "2026-03-08T12:00:00Z", end: "2026-03-08T13:00:00Z")
        let marker = Record(kind: "event", title: "Instant", start: "2026-03-08T15:00:00Z", end: "2026-03-08T15:00:00Z")
        let blocks = CalendarLayout.blocks([r,marker], day: day, calendar: calendar)
        #expect(blocks.first?.startMinute == 480)
        #expect(blocks.first?.endMinute == 540)
        #expect(blocks.last?.endMinute == 665)
    }
    @Test func dailyPlanUsesLiveTasksAndNotStaleAI() throws {
        let now = try #require(PlannerDates.instant("2026-12-02T17:00:00Z"))
        let overdue = Record(kind: "task", title: "Homework", due: "2026-12-01")
        let due = Record(kind: "task", title: "Assignment", due: "2026-12-02")
        let scheduled = Record(kind: "task", title: "Workout", start: "2026-12-02T19:00:00Z", end: "2026-12-02T20:00:00Z")
        let event = Record(kind: "event", title: "Meeting", start: "2026-12-02T19:30:00Z", end: "2026-12-02T20:30:00Z")
        let old = Record(kind: "overview", title: "Old analysis", body: "No tasks")
        let done = Record(kind: "task", title: "Already done", due: "2026-12-01", done: true)
        let plan = DailyPlan(records: [overdue,due,scheduled,event,old,done], now: now, calendar: calendar)
        #expect(plan.overdue == [overdue]); #expect(plan.dueToday == [due]); #expect(plan.scheduled == [scheduled]); #expect(plan.remainingEvents == [event])
    }
    @Test func evidenceGateRejectsInventedOrGenericTasks() {
        let source = Record(kind: "source", title: "Homework", body: "Submit Java exercise by 2026-12-04.")
        #expect(SuggestionEvidence.isSupported(title: "Submit Java exercise", quote: "Submit Java exercise", source: source))
        #expect(!SuggestionEvidence.isSupported(title: "Review project assignments", quote: "Submit Java exercise", source: source))
        #expect(!SuggestionEvidence.isSupported(title: "Do laundry", quote: "invented evidence", source: source))
        #expect(SuggestionEvidence.explicitDue("2026-12-05", source: source).isEmpty)
        #expect(SuggestionEvidence.explicitDue("2026-12-04", source: source) == "2026-12-04")
    }
    @Test func priorityOrdersTasksWithTheSameDeadline() throws {
        let now = try #require(PlannerDates.instant("2026-12-02T17:00:00Z"))
        var low = Record(id: "low", kind: "task", title: "Alpha", due: "2026-12-02")
        low.priority = "low"
        var high = Record(id: "high", kind: "task", title: "Zulu", due: "2026-12-02")
        high.priority = "high"
        let earlier = Record(id: "earlier", kind: "task", title: "Earlier", due: "2026-12-01")
        let plan = DailyPlan(records: [low, high, earlier], now: now, calendar: calendar)
        #expect(plan.overdue.map(\.id) == ["earlier"])
        #expect(plan.dueToday.map(\.id) == ["high", "low"])
    }
}
