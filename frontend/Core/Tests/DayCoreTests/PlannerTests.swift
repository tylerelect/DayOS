import Foundation
import Testing
@testable import DayCore

struct PlannerTests {
    let utc = TimeZone(secondsFromGMT: 0)!
    private var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = utc; return c }
    @Test func heatmapUsesConsecutiveLocalCalendarDaysAcrossDST() throws {
        var local = Calendar(identifier: .gregorian)
        local.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let now = try #require(PlannerDates.instant("2026-11-10T17:00:00Z"))
        let days = PlannerDates.activityDays(ending: now, calendar: local)
        #expect(days.count == 84)
        #expect(Set(days.map { PlannerDates.dayKey($0, calendar: local) }).count == 84)
        #expect(days.last == local.startOfDay(for: now))
        for (a, b) in zip(days, days.dropFirst()) {
            #expect(local.dateComponents([.day], from: a, to: b).day == 1)
        }
    }
    @Test func taskFollowupExcludesEventsAndCompletedWork() throws {
        let start = try #require(PlannerDates.instant("2026-12-01T14:00:00Z"))
        var r = Record(kind: "task", title: "Workout", start: start.ISO8601Format(), end: start.addingTimeInterval(3600).ISO8601Format())
        #expect(PlannerDates.followUp(r, calendar: calendar) == start.addingTimeInterval(3600))
        r.done = true; #expect(PlannerDates.followUp(r, calendar: calendar) == nil)
        r.done = false; r.kind = "event"; #expect(PlannerDates.followUp(r, calendar: calendar) == nil)
        r.kind = "task"; r.deleted = true; #expect(PlannerDates.followUp(r, calendar: calendar) == nil)
    }
    @Test func scheduleAndDeadlineAreIndependent() throws {
        let r = Record(kind: "task", title: "Homework", due: "2026-12-05", start: "2026-12-01T14:00:00Z", end: "2026-12-01T15:00:00Z")
        let day = try #require(PlannerDates.instant("2026-12-01T12:00:00Z"))
        #expect(PlannerDates.onDay(r, day: day, calendar: calendar))
        #expect(PlannerDates.onDay(r, day: day.addingTimeInterval(4 * 86400), calendar: calendar))
        #expect(!PlannerDates.onDay(r, day: day.addingTimeInterval(86400), calendar: calendar))
    }
    @Test func academicMetadataRoundTripsAndOldRecordsDecode() throws {
        var r = Record(kind: "task", title: "Study", project: "subject-a")
        let old = try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(r))
        #expect(old.estimatedMinutes == nil && old.parent == nil)
        r.parent = "assignment-a"; r.estimatedMinutes = 45; r.completedAt = "2026-12-01T15:00:00Z"; r.done = true
        #expect(try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(r)) == r)
        #expect(PlannerDates.completions([r], calendar: calendar)["2026-12-01"] == 1)
    }
    @Test func taskPriorityRoundTripsAndAppearsInConflictDifferences() throws {
        let legacy = try JSONDecoder().decode(Record.self, from: Data(#"{"id":"old","kind":"task","title":"Old","body":"","project":"","due":"","start":"","end":"","done":false,"deleted":false,"source":"Manual","model":"","created":"2026-12-01T00:00:00Z","revision":0}"#.utf8))
        #expect(legacy.priority == nil)
        var updated = legacy
        updated.priority = "high"
        #expect(try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(updated)).priority == "high")
        #expect(updated.differences(from: legacy).contains("Priority: None → High"))
        updated.priority = "none"
        #expect(updated.differences(from: legacy).isEmpty == false)
    }
    @Test func overlapBoundariesAndCompletedWork() throws {
        let start = try #require(PlannerDates.instant("2026-12-01T14:00:00Z"))
        let event = Record(id: "meeting", kind: "event", title: "Meeting", start: start.ISO8601Format(), end: start.addingTimeInterval(3600).ISO8601Format())
        #expect(PlannerDates.overlaps([event], excluding: "other", start: start.addingTimeInterval(1800), end: start.addingTimeInterval(7200)).count == 1)
        #expect(PlannerDates.overlaps([event], excluding: "other", start: start.addingTimeInterval(3600), end: start.addingTimeInterval(7200)).isEmpty)
        #expect(PlannerDates.overlaps([event], excluding: "meeting", start: start, end: start.addingTimeInterval(3600)).isEmpty)
    }
    @Test func timelineSeparatesOverlaps() throws {
        let day = try #require(PlannerDates.instant("2026-12-01T12:00:00Z"))
        let a = Record(id: "a", kind: "event", title: "Meeting", start: "2026-12-01T12:00:00Z", end: "2026-12-01T13:00:00Z")
        let b = Record(id: "b", kind: "task", title: "Workout", start: "2026-12-01T12:30:00Z", end: "2026-12-01T13:30:00Z")
        let blocks = CalendarLayout.blocks([a,b], day: day, calendar: calendar)
        #expect(blocks.count == 2)
        #expect(blocks.map(\.lane) == [0,1])
        #expect(blocks.allSatisfy { $0.laneCount == 2 })
        #expect(blocks.first?.startMinute == 720)
    }
    @Test func taskDetectionDoesNotTreatMeetingsAsTasks() throws {
        let now = try #require(PlannerDates.instant("2026-12-01T12:00:00Z"))
        let exercise = Record(id: "gym", kind: "event", title: "Workout", start: "2026-12-01T14:00:00Z", end: "2026-12-01T15:00:00Z")
        var meeting = exercise; meeting.id = "meeting"; meeting.title = "Study meeting"
        #expect(CalendarTaskDetection.candidates([exercise,meeting], knownIDs: [], now: now) == [exercise])
        let task = CalendarTaskDetection.task(from: exercise)
        #expect(task.kind == "task" && task.estimatedMinutes == 60 && task.id == "work-gym")
        #expect(CalendarTaskDetection.candidates([exercise,meeting], knownIDs: [task.id], now: now).isEmpty)
    }
}

extension PlannerTests {
    @Test func proposedIntervalsAndCivilDays() throws {
        let at: (String) throws -> Date = { try #require(PlannerDates.instant("2026-12-04T\($0):00Z")) }
        let a = Record(id: "exercise-a", kind: "event", title: "Exercise", start: "2026-12-04T13:45:00Z", end: "2026-12-04T14:15:00Z")
        let b = Record(id: "exercise-b", kind: "event", title: "Exercise", start: "2026-12-04T15:00:00Z", end: "2026-12-04T16:00:00Z")
        var fallback = Record(id: "fallback", kind: "task", title: "Other", start: "2026-12-04T16:00:00Z"); fallback.estimatedMinutes = 30
        var allDay = Record(id: "day", kind: "event", title: "Away", start: "2026-12-05", end: "2026-12-06"); allDay.allDay = true
        let records = [a,b,fallback,allDay]
        let first = try at("13:30"), firstEnd = try at("14:00"), second = try at("15:00"), secondEnd = try at("15:30"), adjacent = try at("14:15"), adjacentEnd = try at("14:45"), last = try at("16:10"), lastEnd = try at("16:20")
        #expect(PlannerDates.overlaps(records, excluding: "other", start: first, end: firstEnd, calendar: calendar).map(\.id) == [a.id])
        #expect(PlannerDates.overlaps(records, excluding: "other", start: second, end: secondEnd, calendar: calendar).map(\.id) == [b.id])
        #expect(PlannerDates.overlaps(records, excluding: "other", start: adjacent, end: adjacentEnd, calendar: calendar).isEmpty)
        #expect(PlannerDates.overlaps(records, excluding: "other", start: last, end: lastEnd, calendar: calendar).map(\.id) == [fallback.id])
        #expect(PlannerDates.overlaps(records, excluding: "other", start: first.addingTimeInterval(86400), end: firstEnd.addingTimeInterval(86400), calendar: calendar).map(\.id) == [allDay.id])
        var detroit = Calendar(identifier: .gregorian); detroit.timeZone = try #require(TimeZone(identifier: "America/Detroit"))
        let spring = try #require(PlannerDates.instant("2026-03-07T15:00:00Z"))
        let next = try #require(PlannerDates.postponedDate(anchor: spring, amount: 1, unit: "Days", calendar: detroit))
        #expect(next.timeIntervalSince(spring) == 23*3600)
        #expect(PlannerDates.postponedDate(anchor: spring, amount: 0, unit: "Days", calendar: detroit) == nil)
    }
    @Test func explicitConversionDraftPreservesIdentityButNotTaskAlarm() {
        var task = Record(id: "conversion", kind: "task", title: "Study", project: "p", due: "2026-12-04", revision: 8)
        task.reminderSnoozedUntil = "2026-12-04T18:00:00Z"; task.priority = "high"
        let event = task.convertedDraft(inPlace: true, start: "2026-12-04T15:00:00Z", end: "2026-12-04T16:00:00Z")
        #expect(event.id == task.id && event.kind == "event" && event.project == task.project)
        #expect(event.conversionIntent == "v1:task:8" && event.due.isEmpty && event.reminderSnoozedUntil == "" && event.priority == nil)
        task.appleLink = "owned"
        #expect(!task.canConvertInPlace)
        #expect(task.convertedDraft(inPlace: false, start: event.start, end: event.end).appleLink == nil)
    }
}
