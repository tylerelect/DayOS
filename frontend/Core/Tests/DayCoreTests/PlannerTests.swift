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

/// Phase 2 overlap detail fixtures. Source only; owner runs.
extension PlannerTests {
    private func at(_ time: String, day: String = "2026-12-04") throws -> Date { try #require(PlannerDates.instant("\(day)T\(time):00Z")) }
    private var exerciseA: Record { Record(id: "exercise-a", kind: "event", title: "Exercise", start: "2026-12-04T13:45:00Z", end: "2026-12-04T14:15:00Z") }
    private var exerciseB: Record { Record(id: "exercise-b", kind: "event", title: "Exercise", start: "2026-12-04T15:00:00Z", end: "2026-12-04T16:00:00Z") }
    private func detailIDs(_ records: [Record], _ a: Date, _ b: Date, excluding id: String = "other", calendar: Calendar? = nil) -> [String] {
        PlannerDates.overlapDetails(records, excluding: id, start: a, end: b, calendar: calendar ?? self.calendar).map(\.record.id)
    }

    @Test func overlapDetailsHandoffFixture() throws {
        let records = [exerciseA, exerciseB]
        #expect(detailIDs(records, try at("13:30"), try at("14:00")) == ["exercise-a"])
        #expect(detailIDs(records, try at("15:00"), try at("15:30")) == ["exercise-b"])
        #expect(detailIDs(records, try at("13:30", day: "2026-12-05"), try at("14:00", day: "2026-12-05")).isEmpty)
        #expect(detailIDs(records, try at("14:15"), try at("14:45")).isEmpty)
        // Extension anchored at the original 13:30 end.
        #expect(detailIDs(records, try at("13:00"), try at("14:00")) == ["exercise-a"])
        #expect(detailIDs(records, try at("13:00"), try at("15:30")) == ["exercise-a", "exercise-b"])
    }

    @Test func overlapDetailsClipIntersectionToProposal() throws {
        let t1300 = try at("13:00"), t1330 = try at("13:30"), t1345 = try at("13:45"), t1400 = try at("14:00"), t1415 = try at("14:15"), t1500 = try at("15:00"), t1530 = try at("15:30")
        let moved = PlannerDates.overlapDetails([exerciseA], excluding: "other", start: t1330, end: t1400, calendar: calendar)
        #expect(moved.count == 1)
        #expect(moved.first?.start == t1345 && moved.first?.end == t1400)
        #expect(moved.first?.shortID == "exercise")
        let through = PlannerDates.overlapDetails([exerciseB, exerciseA], excluding: "other", start: t1300, end: t1530, calendar: calendar)
        #expect(through.map(\.start) == [t1345, t1500])
        #expect(through.map(\.end) == [t1415, t1530])
    }

    @Test func overlapDetailsSortAndKeepDistinctIdenticalRecords() throws {
        var second = exerciseA; second.id = "dup-2"
        var first = exerciseA; first.id = "dup-1"
        #expect(detailIDs([exerciseB, second, first], try at("13:00"), try at("16:00")) == ["dup-1", "dup-2", "exercise-b"])
    }

    @Test func overlapDetailsAllDayExclusiveEnd() throws {
        var away = Record(id: "away", kind: "event", title: "Away", start: "2026-12-05", end: "2026-12-06"); away.allDay = true
        #expect(detailIDs([away], try at("00:00", day: "2026-12-06"), try at("01:00", day: "2026-12-06")).isEmpty)
        let late = PlannerDates.overlapDetails([away], excluding: "other", start: try at("23:30", day: "2026-12-05"), end: try at("00:30", day: "2026-12-06"), calendar: calendar)
        let midnight = try at("00:00", day: "2026-12-06")
        #expect(late.map(\.record.id) == ["away"])
        #expect(late.first?.end == midnight)
        #expect(late.first?.allDay == true)
    }

    @Test func overlapDetailsStartOnlyAndInvalidRanges() throws {
        var estimated = Record(id: "estimated", kind: "task", title: "Read", start: "2026-12-04T16:00:00Z"); estimated.estimatedMinutes = 30
        let fallback = Record(id: "fallback", kind: "task", title: "Write", start: "2026-12-04T16:00:00Z")
        var badEstimate = fallback; badEstimate.id = "bad-estimate"; badEstimate.estimatedMinutes = 0
        let reversed = Record(id: "reversed", kind: "task", title: "Reversed", start: "2026-12-04T16:00:00Z", end: "2026-12-04T15:00:00Z")
        let invalid = Record(id: "invalid", kind: "event", title: "Invalid", start: "2026-12-04T16:00:00Z", end: "not a date")
        let dueOnly = Record(id: "due-only", kind: "task", title: "Due", due: "2026-12-04")
        let records = [estimated, fallback, badEstimate, reversed, invalid, dueOnly]
        let early = PlannerDates.overlapDetails(records, excluding: "other", start: try at("16:20"), end: try at("16:40"), calendar: calendar)
        #expect(early.map(\.record.id) == ["bad-estimate", "estimated", "fallback"])
        let estimateEnd = try at("16:30")
        #expect(early.first { $0.id == "estimated" }?.end == estimateEnd)
        #expect(detailIDs(records, try at("16:50"), try at("17:10")) == ["bad-estimate", "fallback"])
        #expect(detailIDs(records, try at("15:00"), try at("15:59")).isEmpty)
    }

    @Test func overlapDetailsProfilesAndExclusions() throws {
        var work = exerciseA; work.id = "work"; work.profile = "Work"
        var done = Record(id: "done", kind: "task", title: "Done", start: exerciseA.start, end: exerciseA.end); done.done = true
        var deleted = exerciseA; deleted.id = "deleted"; deleted.deleted = true
        var purged = exerciseA; purged.id = "purged"; purged.purged = true
        var mine = exerciseA; mine.id = "self"
        let records = [work, done, deleted, purged, mine]
        #expect(detailIDs(records, try at("13:00"), try at("14:00"), excluding: "self") == ["work"])
        #expect(PlannerDates.overlapDetails(records, excluding: "self", start: try at("14:00"), end: try at("13:00"), calendar: calendar).isEmpty)
    }

    @Test func overlapDetailsElapsedAcrossSpringForward() throws {
        var newYork = Calendar(identifier: .gregorian); newYork.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        // 01:30 EST – 03:30 EDT on 2026-03-08 is one elapsed hour.
        let event = Record(id: "dst", kind: "event", title: "Night shift", start: "2026-03-08T06:30:00Z", end: "2026-03-08T07:30:00Z")
        let hits = PlannerDates.overlapDetails([event], excluding: "other", start: try at("06:00", day: "2026-03-08"), end: try at("08:00", day: "2026-03-08"), calendar: newYork)
        #expect(hits.count == 1)
        #expect(hits.first.map { $0.end.timeIntervalSince($0.start) } == 3600)
        var day = Record(id: "dst-day", kind: "event", title: "Trip", start: "2026-03-08", end: "2026-03-09"); day.allDay = true
        #expect(PlannerDates.scheduledInterval(day, calendar: newYork)?.duration == 23 * 3600)
    }

    @Test func overlapDetailsMatchOverlapsForPreviewAndSave() throws {
        var away = Record(id: "away", kind: "event", title: "Away", start: "2026-12-05", end: "2026-12-06"); away.allDay = true
        let records = [exerciseB, exerciseA, away]
        let windows = [(try at("13:30"), try at("14:00")), (try at("13:00"), try at("15:30")), (try at("14:15"), try at("14:45")), (try at("23:00"), try at("02:00", day: "2026-12-05"))]
        for (a, b) in windows {
            #expect(PlannerDates.overlapDetails(records, excluding: "other", start: a, end: b, calendar: calendar).map(\.record) == PlannerDates.overlaps(records, excluding: "other", start: a, end: b, calendar: calendar))
        }
    }
}

// Source-only regression fixture (not executed in the handoff session).
extension PlannerTests {
    @Test func movingTaskStartKeepsDurationOrDefaultsToThirtyMinutes() throws {
        let at: (String) throws -> Date = { try #require(PlannerDates.instant($0)) }
        let oldStart = try at("2026-12-04T13:00:00Z"), oldEnd = try at("2026-12-04T14:30:00Z")
        // 1.5 h is kept, including across midnight into the next date.
        #expect(PlannerDates.endAfterMovingStart(oldStart: oldStart, oldEnd: oldEnd, newStart: try at("2026-12-04T23:00:00Z")) == (try at("2026-12-05T00:30:00Z")))
        // Invalid or empty range falls back to 30 minutes.
        #expect(PlannerDates.endAfterMovingStart(oldStart: oldEnd, oldEnd: oldStart, newStart: try at("2026-12-04T23:45:00Z")) == (try at("2026-12-05T00:15:00Z")))
        #expect(PlannerDates.endAfterMovingStart(oldStart: oldStart, oldEnd: oldStart, newStart: oldStart) == oldStart.addingTimeInterval(1800))
        // Elapsed duration across DST end (New York, 2026-11-01 01:00 EDT -> +90 min = 01:30 EST).
        let ny = try at("2026-11-01T05:00:00Z")
        #expect(PlannerDates.endAfterMovingStart(oldStart: oldStart, oldEnd: oldEnd, newStart: ny) == (try at("2026-11-01T06:30:00Z")))
    }
}
