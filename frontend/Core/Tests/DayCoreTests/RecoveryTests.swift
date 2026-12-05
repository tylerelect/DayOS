import Foundation
import Testing
@testable import DayCore

struct RecoveryTests {
    @Test func oldCacheWithDraftsRequiresReview() throws {
        let legacy = Data(#"{"cursor":14,"records":{},"pending":[],"conflicts":{},"attempted":[]}"#.utf8)
        let migrated = try JSONDecoder().decode(SyncState.self, from: legacy)
        #expect(migrated.needsHistoryOnboarding)
        var fresh = SyncState()
        fresh.edit(Record(kind: "task", title: "First offline draft"))
        #expect(!fresh.needsHistoryOnboarding)
        fresh.markAttempted(try #require(fresh.pending.first).id)
        #expect(fresh.needsHistoryOnboarding)
    }

    @Test func recoveryPreservesAttemptedEditsAndDisplacedSyncedRecords() throws {
        var local = SyncState()
        local.cursor = 8
        local.history = "8:old-history"
        let original = Record(id: "task", kind: "task", title: "Before restore", revision: 8)
        local.applyRecord(original)
        var draft = original
        draft.title = "Offline edit"
        local.edit(draft)
        let operation = try #require(local.pending.first)
        local.markAttempted(operation.id)
        local.recoveryRequired = true

        var restored = SyncState()
        let different = Record(id: "task", kind: "task", title: "Restored branch", revision: 8)
        restored.apply(Page(cursor: 8, changes: [Change(record: different)], history: "8:new-history"))
        local.reconcile(with: restored)

        let saved = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(local))
        #expect(saved.pending.isEmpty)
        #expect(saved.history == "8:new-history")
        #expect(saved.visible == [different])
        #expect(saved.recoveryQueue.count == 2)
        let item = try #require(saved.recoveryQueue.first)
        #expect(item.mutation == operation)
        #expect(item.attempted)
        #expect(item.restored == different)

        let staleChoice = local.chooseRecovery(item.id, choice: .local, shown: original)
        #expect(staleChoice == false)
        let accepted = local.chooseRecovery(item.id, choice: .local, shown: different)
        #expect(accepted)
        let queued = try #require(local.pending.first)
        #expect(queued.id != operation.id)
        #expect(queued.base == different.revision)
        #expect(queued.record.title == draft.title)
        #expect(local.recoveryItems?[item.id]?.mutation == operation)
        #expect(local.recoveryItems?[item.id]?.choice == .local)
    }

    @Test func keepServerArchivesLocalVersionWithoutQueueingWrite() throws {
        var local = SyncState()
        local.edit(Record(kind: "task", title: "Pending only"))
        local.recoveryRequired = true
        var restored = SyncState()
        restored.apply(Page(cursor: 0, changes: [], history: "0:new-history"))
        local.reconcile(with: restored)
        let item = try #require(local.recoveryQueue.first)
        let accepted = local.chooseRecovery(item.id, choice: .server, shown: nil)
        #expect(accepted)
        #expect(local.pending.isEmpty)
        #expect(local.recoveryQueue.isEmpty)
        #expect(local.recoveryItems?[item.id]?.local.title == "Pending only")
    }

    @Test func rejectedWritePreservesRelatedEditsAndUnblocksOtherRecords() throws {
        var state = SyncState()
        state.history = "0:checkpoint"
        var bad = Record(id: "one", kind: "task", title: "Rejected")
        state.edit(bad)
        let attempted = try #require(state.pending.first)
        state.markAttempted(attempted.id)
        state.edit(Record(id: "two", kind: "task", title: "Unrelated"))
        bad.title = "Successor draft"
        state.edit(bad)

        let count = state.quarantine(attempted, rejection: .invalid)
        #expect(count == 2)
        #expect(state.pending.map(\.record.id) == ["two"])
        let archive = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
        let rejected = try #require(archive.recoveryItems?[attempted.id])
        #expect(rejected.mutation == attempted)
        #expect(rejected.attempted)
        #expect(archive.recoveryQueue.contains { $0.rejection == .prerequisite && $0.local == bad })

        var corrected = rejected.local
        corrected.title = "Fixed record"
        let queued = state.chooseRecovery(rejected.id, choice: .local, shown: nil, replacement: corrected)
        #expect(queued)
        let replacement = try #require(state.pending.last)
        #expect(replacement.id != attempted.id)
        #expect(replacement.record == corrected)
        #expect(state.recoveryItems?[attempted.id]?.mutation == attempted)
    }

    // Source-only regression fixture (not executed in the handoff session).
    @Test func quarantineKeepsServerReasonOnHeadItemOnly() throws {
        var state = SyncState()
        state.history = "0:checkpoint"
        var bad = Record(id: "one", kind: "task", title: "Rejected")
        state.edit(bad)
        let head = try #require(state.pending.first)
        state.markAttempted(head.id)
        bad.title = "Successor draft"
        state.edit(bad)
        let successor = try #require(state.pending.last)

        #expect(state.quarantine(head, rejection: .invalid, reason: "study booking overlaps another block") == 2)
        let archive = try JSONDecoder().decode(SyncState.self, from: JSONEncoder().encode(state))
        #expect(archive.recoveryItems?[head.id]?.serverReason == "study booking overlaps another block")
        #expect(archive.recoveryItems?[successor.id]?.rejection == .prerequisite)
        #expect(archive.recoveryItems?[successor.id]?.serverReason == nil)
    }

    // Source-only regression fixture (not executed in the handoff session).
    @Test func recoveryItemWithoutServerReasonDecodes() throws {
        let item = RecoveryItem(id: "r1", local: Record(id: "one", kind: "task", title: "Old cache"), restored: nil,
                                origin: .rejected, mutation: nil, attempted: false, previousConflict: nil, rejection: .invalid)
        var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        object.removeValue(forKey: "serverReason")
        let legacy = try JSONDecoder().decode(RecoveryItem.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.serverReason == nil)
        #expect(legacy.rejection == .invalid)
        #expect(legacy.local.title == "Old cache")
    }
}
