import Foundation
import Testing
@testable import DayCore

@Test func appleReconciliationRequiresCurrentBaselineOrPinnedChoice() {
    var record = Record(kind: "event", title: "Synthetic event")
    record.appleBaseline = "base"
    #expect(AppleReconciliation.decide(record, current: "base", observed: "apple", canWrite: false) == .importApple)
    #expect(AppleReconciliation.decide(record, current: "local", observed: "base", canWrite: true) == .writeApple)
    #expect(AppleReconciliation.decide(record, current: "local", observed: "base", canWrite: false) == .wait)
    #expect(AppleReconciliation.decide(record, current: "local", observed: "apple", canWrite: true) == .conflict)

    record.appleResolution = "dayos"
    record.appleObserved = "apple"
    #expect(AppleReconciliation.decide(record, current: "local", observed: "apple", canWrite: true) == .writeApple)
    #expect(AppleReconciliation.decide(record, current: "local", observed: "newer", canWrite: true) == .conflict)
}

@Test func appleDeletionRequiresExplicitIntentAndCurrentVersion() {
    var record = Record(kind: "task", title: "Synthetic reminder", deleted: true)
    record.appleBaseline = "base"
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: true) == .wait)
    record.appleDeleteRequested = true
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: false) == .wait)
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: true) == .removeApple)
    #expect(AppleReconciliation.decide(record, current: "base", observed: "changed", canWrite: true) == .conflict)
    record.appleResolution = "apple"
    record.appleObserved = "changed"
    #expect(AppleReconciliation.decide(record, current: "base", observed: "changed", canWrite: false) == .importApple)
}


@Test func bulkDeletionRequiresSeparateRecurringReminderConsent() {
    var record = Record(kind: "task", title: "Synthetic repeating reminder", deleted: true)
    record.appleBaseline = "base"
    record.appleRecurringReminder = true
    record.appleDeleteRequested = true
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: true) == .conflict)
    record.appleDeleteSeries = true
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: true) == .removeApple)
    record.appleOriginalRemoved = true
    #expect(AppleReconciliation.decide(record, current: "base", observed: "base", canWrite: true) == .wait)

    record.deleted = false
    var state = SyncState()
    state.edit(record)
    let restored = state.pending.first?.record
    #expect(restored?.appleDeleteRequested == nil)
    #expect(restored?.appleDeleteSeries == nil)
    #expect(restored?.appleOriginalRemoved == nil)
}


@Test func recurringCompletionHistoryRequiresAcknowledgedLaterOccurrence() {
    var completed = Record(kind: "task", title: "Synthetic repeating reminder", due: "2026-12-03", done: true)
    completed.appleRecurringReminder = true
    completed.appleBaseline = "completed"
    var next = completed
    next.done = false
    next.due = "2026-12-10"
    #expect(AppleReconciliation.shouldArchiveCompletion(completed, next: next, current: "completed"))
    #expect(!AppleReconciliation.shouldArchiveCompletion(completed, next: next, current: "pending"))
    next.due = completed.due
    #expect(!AppleReconciliation.shouldArchiveCompletion(completed, next: next, current: "completed"))
}

@Test func originalAlarmDecisionNeverOverwritesUnreviewedDivergence() {
    let a = OriginalReminderAlarm.value(Date(timeIntervalSince1970: 1_800_000_000))
    let b = OriginalReminderAlarm.value(Date(timeIntervalSince1970: 1_800_003_600))
    let none = OriginalReminderAlarm.none
    #expect(OriginalReminderAlarm.decide(baseline: a, local: b, observed: OriginalReminderAlarm.unsupported) == .unsupported)
    // First observation adopts only when DayOS has nothing or already agrees.
    #expect(OriginalReminderAlarm.decide(baseline: nil, local: none, observed: a) == .adopt)
    #expect(OriginalReminderAlarm.decide(baseline: nil, local: a, observed: a) == .adopt)
    #expect(OriginalReminderAlarm.decide(baseline: nil, local: b, observed: a) == .review)
    #expect(OriginalReminderAlarm.decide(baseline: "", local: b, observed: a) == .review)
    #expect(OriginalReminderAlarm.decide(baseline: OriginalReminderAlarm.inactive, local: b, observed: a) == .review)
    // Known baseline: one side changed -> follow it; both changed -> review.
    #expect(OriginalReminderAlarm.decide(baseline: a, local: a, observed: b) == .adopt)
    #expect(OriginalReminderAlarm.decide(baseline: a, local: b, observed: a) == .write)
    #expect(OriginalReminderAlarm.decide(baseline: a, local: none, observed: a) == .write)
    #expect(OriginalReminderAlarm.decide(baseline: a, local: b, observed: none) == .review)
    #expect(OriginalReminderAlarm.decide(baseline: none, local: none, observed: none) == .adopt)
}

@Test func originalAlarmValuesUseMinutePrecision() {
    let base = Date(timeIntervalSince1970: 1_800_000_000)
    #expect(OriginalReminderAlarm.value(base) == OriginalReminderAlarm.value(base.addingTimeInterval(59)))
    #expect(OriginalReminderAlarm.value(base) != OriginalReminderAlarm.value(base.addingTimeInterval(60)))
    #expect(OriginalReminderAlarm.value(nil) == OriginalReminderAlarm.none)
    #expect(OriginalReminderAlarm.date(OriginalReminderAlarm.none) == nil)
    #expect(OriginalReminderAlarm.date(OriginalReminderAlarm.value(base)) == base)
    var record = Record(kind: "task", title: "Synthetic reminder")
    #expect(OriginalReminderAlarm.localValue(record) == OriginalReminderAlarm.none)
    record.reminderSnoozedUntil = base.addingTimeInterval(30).ISO8601Format()
    #expect(OriginalReminderAlarm.localValue(record) == OriginalReminderAlarm.value(base))
}

@Test func originalAlarmReviewIsPinnedAndStrictlyParsed() throws {
    let a = OriginalReminderAlarm.value(Date(timeIntervalSince1970: 1_800_000_000))
    let review = OriginalReminderAlarm.Review(baseline: nil, local: a, observed: OriginalReminderAlarm.none, container: "list", choice: "apple")
    let parsed = try #require(OriginalReminderAlarm.Review(review.encoded))
    #expect(parsed == review && parsed.baseline == "")
    #expect(OriginalReminderAlarm.Review("v1||\(a)|v1:none|list|other") == nil)
    #expect(OriginalReminderAlarm.Review("v1||\(a)|v1:none||apple") == nil)
    #expect(OriginalReminderAlarm.Review("v1||garbage|v1:none|list|") == nil)
    #expect(OriginalReminderAlarm.Review("v2||\(a)|v1:none|list|") == nil)
    #expect(OriginalReminderAlarm.Review(nil) == nil)
    // A choice does not change identity; any changed pair or list invalidates it.
    var chosen = review; chosen.choice = "dayos"
    #expect(review.matches(chosen))
    #expect(!review.matches(OriginalReminderAlarm.Review(baseline: nil, local: a, observed: a, container: "list")))
    #expect(!review.matches(OriginalReminderAlarm.Review(baseline: nil, local: a, observed: OriginalReminderAlarm.none, container: "moved")))
    var record = Record(kind: "task", title: "Synthetic reminder")
    record.reminderSnoozedUntil = OriginalReminderAlarm.date(a)?.ISO8601Format()
    record.appleContainer = "list"
    #expect(review.matches(record))
    record.appleContainer = "moved"
    #expect(!review.matches(record))
    record.appleContainer = "list"; record.reminderSnoozedUntil = ""
    #expect(!review.matches(record))
}
