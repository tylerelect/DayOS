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
