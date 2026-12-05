import Foundation
import Testing
@testable import DayCore

struct ReminderLinkTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var record: Record {
        Record(id: "assignment-1", kind: "task", title: "Study", due: "2027-01-20", start: start.ISO8601Format(), end: start.addingTimeInterval(3600).ISO8601Format())
    }
    @Test func markerRoundTripsAndRejectsUnmanagedURLs() throws {
        let marker = ReminderLink(id: record.id, baseline: ReminderProjection(record))
        #expect(ReminderLink(url: marker.url) == marker)
        #expect(URLComponents(url: try #require(marker.url), resolvingAgainstBaseURL: false)?.queryItems?.count == 3)
        #expect(ReminderLink(url: URL(string: "https://example.com/task")) == nil)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=2&minute=0")) == nil)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=0&minute=999999999999")) == nil)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=0&minute=0&unexpected=x")) == nil)
        let legacy = try #require(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=0&minute=0#copy=abc")))
        #expect(!legacy.hasSnoozeBaseline)
        #expect(legacy.snoozeFromAlarm(alarmMinute: 60, scheduleMinute: 0) == .unsupported)
        #expect(legacy.snoozeFromAlarm(alarmMinute: 0, scheduleMinute: 0) == .snooze(nil))
        let snoozedBaseline = ReminderProjection(done: false, date: Date(timeIntervalSince1970: 0), snoozedUntil: Date(timeIntervalSince1970: 60))
        let versioned = ReminderLink(id: "x", baseline: snoozedBaseline)
        #expect(versioned.snoozeFromAlarm(alarmMinute: nil, scheduleMinute: 0) == .unsupported)
    }
    @Test func snoozeRoundTripsAndMergesIndependentlyFromSchedule() throws {
        var baseline = ReminderProjection(record)
        var dayOS = baseline
        dayOS.snoozeMinute = Int64(start.addingTimeInterval(3600).timeIntervalSince1970 / 60)
        let link = ReminderLink(id: record.id, baseline: baseline)
        #expect(ReminderLink(url: link.url) == link)
        #expect(ReminderLink(url: URL(string: "dayos-reminder://task?id=assignment-1&done=0&minute=30000000"))?.baseline.snoozeMinute == nil)
        #expect(link.merge(dayOS: dayOS, apple: baseline) == .merged(dayOS))
        var apple = baseline
        apple.snoozeMinute = Int64(start.addingTimeInterval(7200).timeIntervalSince1970 / 60)
        #expect(link.merge(dayOS: dayOS, apple: apple) == .conflict)
        let updated = ReminderLink.apply(dayOS, to: record)
        #expect(updated.due == record.due && updated.start == record.start && updated.end == record.end)
        #expect(PlannerDates.instant(updated.reminderSnoozedUntil ?? "") == start.addingTimeInterval(3600))
        baseline.snoozeMinute = dayOS.snoozeMinute
        #expect(ReminderLink(url: ReminderLink(id: record.id, baseline: baseline).url)?.baseline == baseline)
    }
    @Test func fractionalSecondSnoozeWireValueParsesAtAlarmMinutePrecision() {
        var fractional = record
        fractional.reminderSnoozedUntil = "2026-12-04T12:34:56.789Z"
        let projection = ReminderProjection(fractional)
        let parsed = PlannerDates.instant("2026-12-04T12:34:56.789Z")
        #expect(parsed != nil)
        #expect(projection.snoozeMinute == parsed.map { Int64($0.timeIntervalSince1970 / 60) })
    }
    @Test func appleCompletionAndReopen() {
        let baseline = ReminderProjection(record)
        let link = ReminderLink(id: record.id, baseline: baseline)
        var completed = baseline; completed.done = true
        #expect(link.merge(dayOS: baseline, apple: completed) == .merged(completed))
        let updated = ReminderLink.apply(completed, to: record)
        #expect(updated.done && updated.start == record.start && updated.due == record.due)
        let next = ReminderLink(id: record.id, baseline: completed)
        #expect(next.merge(dayOS: completed, apple: baseline) == .merged(baseline))
        #expect(!ReminderLink.apply(baseline, to: updated).done)
    }
    @Test func applePostponeMovesSessionAndKeepsDeadline() throws {
        let baseline = ReminderProjection(record)
        let nextEnd = start.addingTimeInterval(7200)
        let apple = ReminderProjection(done: false, date: nextEnd)
        let link = ReminderLink(id: record.id, baseline: baseline)
        #expect(link.merge(dayOS: baseline, apple: apple) == .merged(apple))
        let updated = ReminderLink.apply(apple, to: record)
        #expect(PlannerDates.instant(updated.start) == start.addingTimeInterval(3600))
        #expect(PlannerDates.instant(updated.end) == nextEnd)
        #expect(updated.due == record.due && !updated.done)
        #expect(ReminderProjection(updated) == apple)
    }
    @Test func reminderSnoozeDoesNotChangeAppleDueProjection() {
        var snoozed = record
        snoozed.reminderSnoozedUntil = start.addingTimeInterval(7200).ISO8601Format()
        let projected = ReminderProjection(snoozed)
        #expect(projected.minute == ReminderProjection(record).minute)
        #expect(projected.snoozeMinute == Int64(start.addingTimeInterval(7200).timeIntervalSince1970 / 60))
    }
    @Test func simultaneousDateEditsConflictButIndependentEditsMerge() {
        let baseline = ReminderProjection(record)
        let local = ReminderProjection(done: false, date: start.addingTimeInterval(5400))
        let remote = ReminderProjection(done: false, date: start.addingTimeInterval(7200))
        let link = ReminderLink(id: record.id, baseline: baseline)
        #expect(link.merge(dayOS: local, apple: remote) == .conflict)
        var checked = baseline; checked.done = true
        var expected = local; expected.done = true
        #expect(link.merge(dayOS: local, apple: checked) == .merged(expected))
        #expect(link.merge(dayOS: local, apple: local) == .merged(local))
        #expect(link.merge(dayOS: baseline, apple: .init(done: false, date: nil)) == .conflict)
    }
    @Test func absentManagedAlarmOnScheduledCopyIsNeverInterpreted() throws {
        let schedule: Int64 = 30_000_000
        let versioned = ReminderLink(id: "x", baseline: ReminderProjection(done: false, date: Date(timeIntervalSince1970: Double(schedule) * 60)))
        let legacy = try #require(ReminderLink(url: URL(string: "dayos-reminder://task?id=x&done=0&minute=\(schedule)")))
        for link in [versioned, legacy] {
            // No alarm while still scheduled: removal and provider behavior are indistinguishable.
            #expect(link.snoozeFromAlarm(alarmMinute: nil, scheduleMinute: schedule) == .unsupported)
            #expect(link.snoozeFromAlarm(alarmMinute: nil, scheduleMinute: nil) == .snooze(nil))
            #expect(link.snoozeFromAlarm(alarmMinute: schedule, scheduleMinute: schedule) == .snooze(nil))
        }
        // Only a versioned link can read a divergent single alarm as a snooze.
        #expect(versioned.snoozeFromAlarm(alarmMinute: schedule + 30, scheduleMinute: schedule) == .snooze(schedule + 30))
        #expect(legacy.snoozeFromAlarm(alarmMinute: schedule + 30, scheduleMinute: schedule) == .unsupported)
        // A moved schedule whose alarm still equals the acknowledged snooze keeps that snooze.
        var snoozed = versioned.baseline; snoozed.snoozeMinute = schedule + 60
        let pinned = ReminderLink(id: "x", baseline: snoozed)
        #expect(pinned.snoozeFromAlarm(alarmMinute: schedule + 60, scheduleMinute: schedule + 10) == .snooze(schedule + 60))
    }
    @Test func completionAndSnoozeConflictsAreFieldIndependent() {
        let baseline = ReminderProjection(record)
        let link = ReminderLink(id: record.id, baseline: baseline)
        var localDone = baseline; localDone.done = true
        var appleSnooze = baseline; appleSnooze.snoozeMinute = (baseline.minute ?? 0) + 30
        var expected = localDone; expected.snoozeMinute = appleSnooze.snoozeMinute
        #expect(link.merge(dayOS: localDone, apple: appleSnooze) == .merged(expected))
        var localSnooze = baseline; localSnooze.snoozeMinute = (baseline.minute ?? 0) + 15
        #expect(link.merge(dayOS: localSnooze, apple: appleSnooze) == .conflict)
        // Apple clearing a schedule DayOS still has is ambiguous, even with no other change.
        #expect(link.merge(dayOS: baseline, apple: ReminderProjection(done: true, date: nil)) == .conflict)
    }
    @Test func minutePrecisionAndNoSchedule() {
        let a = ReminderProjection(done: false, date: start.addingTimeInterval(5))
        let b = ReminderProjection(done: false, date: start.addingTimeInterval(35))
        #expect(a == b)
        let empty = ReminderProjection(done: false, date: nil)
        let link = ReminderLink(id: "a", baseline: empty)
        #expect(link.merge(dayOS: empty, apple: empty) == .merged(empty))
        #expect(ReminderLink(url: link.url) == link)
    }
}

struct CalendarCopyReconciliationTests {
    @Test func reviewPinIncludesIdentityAndBaseline() {
        func payload(record: String = "record", desired: String = "local", observed: String = "apple",
                     baseline: String? = "base", calendar: String = "calendar", item: String = "item",
                     event: String = "event", occurrence: String? = "anchor", zone: String? = "UTC") -> String {
            AppleCopyReconciliation.reviewPayload(recordID: record, desired: desired, observed: observed,
                baseline: baseline, calendarID: calendar, itemID: item, eventID: event,
                occurrence: occurrence, timeZone: zone)
        }
        let original = payload()
        for changed in [payload(record: "other"), payload(desired: "new local"), payload(observed: "new Apple"),
                        payload(baseline: nil), payload(calendar: "other"), payload(item: "replacement"),
                        payload(event: "replacement"), payload(occurrence: "next"), payload(zone: "Europe/Paris")] {
            #expect(changed != original)
        }
        #expect(payload() == original)
        #expect(payload(desired: "a|b", observed: "c") != payload(desired: "a", observed: "b|c"))
    }

    @Test func reviewSurvivesPendingOverlayEncoding() throws {
        var record = Record(id: "copy", kind: "event", title: "Local title")
        record.appleIssue = "Calendar copy changed in Apple: Local title"
        record.appleObserved = "copy-review-v2-synthetic"
        record.appleCopyBaseline = "previous"
        record.appleResolution = "dayos"
        var state = SyncState()
        state.edit(record)
        let restored = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
        #expect(restored.allRecords.first == record)
        #expect(restored.allRecords.first?.hasCalendarCopyReview == true)
        #expect(restored.allRecords.first?.appleResolution == "dayos")
    }

    @Test func baselineAndPinnedChoices() {
        func decision(_ desired: String = "local", _ observed: String = "apple", appleUnchanged: Bool = false, dayOSUnchanged: Bool = false, reviewing: Bool = false, choice: String? = nil, representable: Bool = true, safe: Bool = true) -> AppleCopyReconciliation {
            AppleCopyReconciliation.decide(desired: desired, observed: observed,
                appleUnchanged: appleUnchanged, dayOSUnchanged: dayOSUnchanged,
                reviewing: reviewing, pinnedChoice: choice, representable: representable, safeToWrite: safe)
        }
        #expect(decision("same", "same", reviewing: true) == .acknowledge)
        #expect(decision(appleUnchanged: true) == .writeApple)
        #expect(decision(dayOSUnchanged: true) == .importApple)
        #expect(decision() == .review)
        #expect(decision(appleUnchanged: true, reviewing: true) == .review)
        #expect(decision(reviewing: true, choice: "apple") == .importApple)
        #expect(decision(reviewing: true, choice: "dayos") == .writeApple)
        #expect(decision(reviewing: true, choice: "dayos", safe: false) == .review)
        #expect(decision(reviewing: true, choice: "dayos", representable: false) == .review)
        #expect(decision(reviewing: true, choice: "apple", representable: false) == .review)
        #expect(decision(dayOSUnchanged: true, representable: false) == .review)
        #expect(decision(appleUnchanged: true, safe: false) == .review)
        // A task's local schedule edit may be written when Apple is unchanged;
        // Apple schedule changes must not be converted into a task deadline.
        #expect(decision(appleUnchanged: true, representable: false) == .writeApple)
    }
}
