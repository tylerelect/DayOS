import Foundation
import Testing
@testable import DayCore

struct SyncTests {
    @Test func redactedTombstoneReplacesDeletedRecord() throws {
        var state = SyncState()
        let deleted = Record(id: "removed", kind: "task", title: "Private title", deleted: true, revision: 1)
        state.applyRecord(deleted)
        var redacted = Record(id: deleted.id, kind: "task", title: "", deleted: true, revision: 2)
        redacted.purged = true
        state.applyRecord(redacted)
        #expect(state.records[deleted.id] == redacted)
        #expect(try JSONDecoder().decode(Record.self, from: JSONEncoder().encode(redacted)).purged == true)
        let prior = Conflict(id: "conflict", local: deleted, server: deleted, resolved: true)
        state.apply(Page(cursor: 3, changes: [Change(conflict: prior)]))
        let scrubbed = Conflict(id: prior.id, local: redacted, server: redacted, resolved: true)
        state.apply(Page(cursor: 4, changes: [Change(conflict: scrubbed)]))
        #expect(state.conflicts[prior.id]?.local.title == "")
        state.apply(Page(cursor: 5, changes: [Change(conflict: prior)]))
        #expect(state.conflicts[prior.id]?.local.title == "")
        state.applyRecord(deleted)
        state.edit(deleted)
        #expect(state.pending.isEmpty)
        #expect(state.records[deleted.id] == redacted)
    }
    @Test func offlineEditsCoalesce() throws {
        var state = SyncState()
        var r = Record(kind: "task", title: "First")
        state.edit(r); r.title = "Second"; state.edit(r)
        #expect(state.pending.count == 1)
        #expect(state.visible.first?.title == "Second")
        let roundtrip = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
        #expect(roundtrip.pending == state.pending)
    }
    @Test func retryAndConcurrentEdit() throws {
        var state = SyncState()
        var r = Record(kind: "task", title: "First")
        state.edit(r); let first = try #require(state.pending.first)
        state.markAttempted(first.id); r.title = "Second"; state.edit(r)
        #expect(state.pending.count == 2)
        #expect(state.pending.first == first)
        var ack = first.record; ack.revision = 3
        state.accept(first, result: SyncResult(record: ack))
        #expect(state.pending.first?.base == 3)
        #expect(state.visible.first?.title == "Second")
    }
    @Test func conflictPreservesBoth() throws {
        var state = SyncState(); let r = Record(kind: "task", title: "Local")
        state.edit(r); let m = try #require(state.pending.first)
        var remote = r; remote.title = "Remote"; remote.revision = 2
        let c = Conflict(id: m.id, local: r, server: remote)
        state.accept(m, result: SyncResult(conflict: c))
        #expect(state.visible.first?.title == "Remote")
        #expect(state.conflicts[m.id]?.local.title == "Local")
    }
    @Test func olderResponseDoesNotReplaceNewerRecord() {
        var state = SyncState(); var r = Record(kind: "task", title: "New", revision: 4)
        state.applyRecord(r); r.title = "Old"; r.revision = 1; state.applyRecord(r)
        #expect(state.visible.first?.title == "New")
    }
    @Test func staleFormDoesNotRebaseOnAnotherDevice() {
        var state = SyncState(); var old = Record(kind: "task", title: "Old", revision: 1)
        state.applyRecord(old); var latest = old; latest.title = "New"; latest.revision = 2; state.applyRecord(latest)
        old.body = "Offline edit"; state.edit(old)
        #expect(state.pending.first?.base == 1)
    }
    @Test func deletionAndResetPreserveOutbox() {
        var state = SyncState(); var r = Record(kind: "task", title: "A", revision: 4)
        state.applyRecord(r); r.deleted = true; state.edit(r)
        #expect(state.visible.isEmpty)
        state.apply(Page(cursor: 0, changes: [], reset: true))
        #expect(state.pending.count == 1)
        #expect(state.cursor == 0)
        #expect(state.recoveryRequired == true)
        #expect(state.records[r.id]?.revision == 4)
    }

    @Test func staleDraftKeepsItsOwnBaseWhenAnotherEditIsQueued() throws {
        var state = SyncState()
        var stale = Record(kind: "task", title: "Old", revision: 1)
        var fresh = stale
        fresh.title = "Current"
        fresh.revision = 2
        state.applyRecord(fresh)
        fresh.body = "New offline edit"
        state.edit(fresh)
        stale.body = "Edit from older form"
        state.edit(stale)
        #expect(state.pending.map(\.base) == [2, 1])

        let first = try #require(state.pending.first)
        fresh.revision = 3
        state.accept(first, result: SyncResult(record: fresh))
        #expect(state.pending.first?.base == 1)
        #expect(state.records[fresh.id] == fresh)
    }

    @Test func replayedReceiptCannotReopenResolvedConflict() throws {
        var state = SyncState()
        let submitted = Record(kind: "task", title: "Offline")
        state.edit(submitted)
        let mutation = try #require(state.pending.first)
        state.markAttempted(mutation.id)
        let server = Record(id: submitted.id, kind: "task", title: "Server", revision: 2)
        let receipt = Conflict(id: mutation.id, local: submitted, server: server)
        var resolved = receipt
        resolved.resolved = true
        state.apply(Page(cursor: 4, changes: [Change(conflict: resolved)]))
        state.accept(mutation, result: SyncResult(conflict: receipt))
        #expect(state.pending.isEmpty)
        #expect(state.conflicts[mutation.id] == resolved)
    }

    @Test func conflictDifferencesIncludeHiddenAppleAndCompletionFields() {
        let submitted = Record(id: "same", kind: "task", title: "Task", done: true, source: "Manual")
        var server = submitted
        server.revision = 8
        server.completedAt = "2026-12-03T10:00:00Z"
        server.appleIdentity = "event-original"
        server.appleBaseline = "baseline-a"
        server.appleIssue = "Changed in Apple"
        server.appleTarget = "reminders"
        let differences = submitted.differences(from: server)
        #expect(differences.contains { $0.contains("Completion history") })
        #expect(differences.contains { $0.contains("Apple item identity") && $0.contains("event-original") })
        #expect(differences.contains { $0.contains("Apple sync baseline") && $0.contains("baseline-a") })
        #expect(differences.contains { $0.contains("Apple review issue") && $0.contains("Changed in Apple") })
        #expect(differences.contains { $0.contains("Apple destination") && $0.contains("reminders") })
    }

    @Test func calendarIdentityIgnoresDeviceLocalIdentifiersAndSeparatesOccurrences() {
        let source = CalendarIdentity.source("icloud-account", title: "iCloud", type: "caldav")
        let firstContainer = CalendarIdentity.container(source: source, title: "Personal", type: "local")
        let secondContainer = CalendarIdentity.container(source: source, title: "Personal", type: "local")
        #expect(firstContainer == secondContainer)

        let firstDevice = CalendarIdentity.event(source: source, calendar: "Personal", externalID: "portable-event",
                                                 fallback: "ignored", recurrence: "weekly", occurrence: "2026-12-03T15:00:00Z")
        let secondDevice = CalendarIdentity.event(source: source, calendar: "Personal", externalID: "portable-event",
                                                  fallback: "ignored", recurrence: "weekly", occurrence: "2026-12-03T15:00:00Z")
        #expect(firstDevice == secondDevice)
        #expect(firstDevice != CalendarIdentity.event(source: source, calendar: "Personal", externalID: "portable-event",
                                                      fallback: "ignored", recurrence: "weekly", occurrence: "2026-12-10T15:00:00Z"))
        #expect(firstDevice != CalendarIdentity.event(source: source, calendar: "Work", externalID: "portable-event",
                                                      fallback: "ignored", recurrence: "weekly", occurrence: "2026-12-03T15:00:00Z"))
        #expect(CalendarIdentity.event(source: source, calendar: "Personal", externalID: "",
                                       fallback: "same content", recurrence: "", occurrence: "") ==
                 CalendarIdentity.event(source: source, calendar: "Personal", externalID: "",
                                        fallback: "same content", recurrence: "", occurrence: ""))
    }

    @Test func repeatedCalendarImportCoalescesAndLargeImportRemainsOneOperationPerRecord() {
        let source = CalendarIdentity.source("icloud-account", title: "iCloud", type: "caldav")
        let first = CalendarIdentity.event(source: source, calendar: "Personal", externalID: "shared-id",
                                           fallback: "", recurrence: "", occurrence: "")
        let second = CalendarIdentity.event(source: source, calendar: "Personal", externalID: "shared-id",
                                            fallback: "", recurrence: "", occurrence: "")
        #expect(first == second)

        var state = SyncState()
        var indexes: [String: Int] = [:]
        let repeated = Record(id: "calendar-shared", kind: "event", title: "Imported once")
        state.edit(repeated, coalescingAt: indexes[repeated.id])
        indexes[repeated.id] = state.pending.count - 1
        state.edit(repeated, coalescingAt: indexes[repeated.id])
        #expect(state.pending.count == 1)

        for index in 0..<2_500 {
            let record = Record(id: "event-\(index)", kind: "event", title: "Event \(index)")
            state.edit(record, coalescingAt: indexes[record.id])
            indexes[record.id] = state.pending.count - 1
        }
        #expect(state.pending.count == 2_501)
    }

    @Test func importedTextFitsWireLimitsWithoutBreakingUTF8() {
        let title = String(repeating: "a", count: 999) + "🙂"
        let body = String(repeating: "🙂", count: 50_001)
        var record = Record(kind: "source", title: title, body: body, source: title,
                            model: String(repeating: "é", count: 129))
        record.fitImportedTextToWireLimits()
        #expect(record.title == String(repeating: "a", count: 999))
        #expect(record.source == record.title)
        #expect(record.body == String(repeating: "🙂", count: 50_000))
        #expect(record.model == String(repeating: "é", count: 128))
    }
}

extension SyncTests {
    @Test func frozenWriteWindowReplaysUnacknowledgedPayloadsAfterPartialFailure() throws {
        var state = SyncState()
        for index in 0..<50 { state.edit(Record(id: "frozen-\(index)", kind: "task", title: "Item \(index)")) }
        let frozen = state.pendingBatch(limit: 50)
        #expect(frozen.count == 50)
        state.markAttempted(frozen)
        let firstChunk = Array(frozen.prefix(48)).map { mutation -> (Mutation, SyncResult) in
            var acknowledged = mutation.record; acknowledged.revision = 1
            return (mutation, SyncResult(record: acknowledged))
        }
        state.acceptBatch(firstChunk)
        #expect(state.pending.count == 2)
        #expect(state.attempted == Set(frozen.suffix(2).map(\.id)))
        #expect(state.pending.map(\.id) == frozen.suffix(2).map(\.id))
        let replay = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
        #expect(replay == state)
    }

    @Test func batchedReceiptsPreserveAttemptedOperationsAndRebaseSuccessors() throws {
        var state = SyncState()
        let records = (0..<3).map { Record(id: "batch-\($0)", kind: "task", title: "Original") }
        for r in records { state.edit(r) }
        let batch = state.pendingBatch(limit: 24)
        #expect(batch.count == 3)
        state.markAttempted(batch)
        var successor = records[0]; successor.title = "Edited during send"
        state.edit(successor)
        let receipts = batch.prefix(2).enumerated().map { index, mutation in
            var record = mutation.record; record.revision = Int64(index + 1)
            return (mutation, SyncResult(record: record))
        }
        var sequential = state
        for (mutation, result) in receipts { sequential.accept(mutation, result: result) }
        state.acceptBatch(receipts)
        #expect(state == sequential)
        #expect(state.attempted == Set([batch[2].id]))
        #expect(state.pending.last?.base == 1)
        #expect(state.pending.last?.record.title == successor.title)
        #expect(try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state)) == state)
    }

    @Test func pendingBatchSkipsSameRecordSuccessorWithoutUnderfilling() {
        var state = SyncState()
        var first = Record(id: "first", kind: "task", title: "A")
        state.edit(first)
        state.markAttempted(state.pending[0].id)
        first.title = "B"
        state.edit(first)
        state.edit(Record(id: "second", kind: "task", title: "C"))

        let batch = state.pendingBatch(limit: 2)
        #expect(batch.map { $0.record.id } == ["first", "second"])
        #expect(batch.first?.record.title == "A")
    }

    @Test func largeReceiptWindowAcknowledgesWithoutPerMutationStateChurn() {
        var state = SyncState()
        var pendingIndices: [String: Int] = [:]
        for index in 0..<10_000 {
            let record = Record(id: "large-\(index)", kind: "task", title: "Item \(index)")
            state.edit(record, coalescingAt: pendingIndices[record.id])
            pendingIndices[record.id] = state.pending.count - 1
        }
        let frozen = state.pendingBatch(limit: 10_000)
        state.markAttempted(frozen)
        let receipts = frozen.map { mutation -> (Mutation, SyncResult) in
            var record = mutation.record
            record.revision = 1
            return (mutation, SyncResult(record: record))
        }
        state.acceptBatch(receipts)
        #expect(state.pending.isEmpty)
        #expect(state.attempted.isEmpty)
        #expect(state.records.count == 10_000)
    }

    @Test func exactUnchangedEditsDoNotEnqueueAndCountsUseProjection() {
        var state = SyncState()
        let record = Record(id: "unchanged", kind: "task", title: "Same", revision: 1)
        state.applyRecord(record); state.edit(record)
        #expect(state.pending.isEmpty)
        var draft = record; draft.title = "Changed"
        state.edit(draft); state.markAttempted(state.pending)
        state.edit(draft)
        #expect(state.pending.count == 1)
        state.conflicts["actual"] = Conflict(id: "actual", local: draft, server: record)
        state.conflicts["resolved"] = Conflict(id: "resolved", local: record, server: record, resolved: true)
        let projection = WorkspaceProjection(state: state)
        #expect(projection.conflictAttentionCount == 1)
        #expect(projection.pendingRecordIDs == Set([record.id]))
    }
}
