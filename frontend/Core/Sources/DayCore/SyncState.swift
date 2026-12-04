import Foundation

public struct Mutation: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var base: Int64
    public var record: Record
    public init(id: String = UUID().uuidString.lowercased(), base: Int64, record: Record) { self.id = id; self.base = base; self.record = record }
}
public struct Conflict: Codable, Identifiable, Equatable, Sendable {
    public var id: String; public var local: Record; public var server: Record; public var resolved: Bool
    public init(id: String, local: Record, server: Record, resolved: Bool = false) { self.id = id; self.local = local; self.server = server; self.resolved = resolved }
}
public struct SyncResult: Codable, Sendable {
    public var history: String?
    public var record: Record?; public var conflict: Conflict?
    public init(record: Record? = nil, conflict: Conflict? = nil) { self.record = record; self.conflict = conflict }
}
public struct Change: Codable, Sendable {
    public var record: Record?; public var conflict: Conflict?
    public init(record: Record? = nil, conflict: Conflict? = nil) { self.record = record; self.conflict = conflict }
}
public struct Page: Codable, Sendable {
    public var history: String?
    public var cursor: Int64; public var changes: [Change]; public var more: Bool; public var reset: Bool?
    public init(cursor: Int64, changes: [Change], more: Bool = false, reset: Bool? = nil, history: String? = nil) { self.history = history; self.cursor = cursor; self.changes = changes; self.more = more; self.reset = reset }
}
public struct Resolution: Codable, Sendable {
    public var id: String; public var choice: String; public var expected: Int64
    public init(id: String, choice: String, expected: Int64) { self.id = id; self.choice = choice; self.expected = expected }
}
public struct SyncState: Codable, Equatable, Sendable {
    public var cursor: Int64 = 0
    public var history: String?
    // Optional fields keep previously encoded states readable.
    public var recoveryRequired: Bool?
    public var recoveryItems: [String: RecoveryItem]?
    public var records: [String: Record] = [:]
    public var pending: [Mutation] = []
    public var conflicts: [String: Conflict] = [:]
    // IDs that may already have reached the server. Never reuse an attempted ID with changed payload.
    public var attempted: Set<String> = []
    public init() {}
    /// Overlay queued edits on the server replica so offline changes remain visible.
    public var allRecords: [Record] {
        var result = records
        for m in pending where result[m.record.id]?.purged != true { result[m.record.id] = m.record }
        return Array(result.values)
    }
    public var visible: [Record] { allRecords.filter { !$0.deleted } }
    /// Coalesce only unsent edits with the same base revision. Attempted mutations are immutable.
    public mutating func edit(_ updated: Record) {
        edit(updated, coalescingAt: pending.lastIndex(where: { $0.record.id == updated.id }))
    }
    /// Batch import path: caller supplies the latest pending index for this record.
    public mutating func edit(_ updated: Record, coalescingAt index: Int?) {
        guard records[updated.id]?.purged != true, updated.purged != true else { return }
        var record = updated
        if record.deleted {
            record.appleFutureEvents = nil
        } else {
            record.appleDeleteRequested = nil
            record.appleDeleteSeries = nil
            record.appleOriginalRemoved = nil
            record.appleCopyRemoved = nil
        }
        if let last = index, pending.indices.contains(last), pending[last].record.id == record.id,
           !attempted.contains(pending[last].id),
           pending[last].base == record.revision {
            pending[last].record = record
        } else {
            pending.append(Mutation(base: record.revision, record: record))
        }
    }
    public mutating func markAttempted(_ id: String) { attempted.insert(id) }
    /// Acknowledge a receipt without rebasing edits onto an unrelated remote revision.
    public mutating func accept(_ mutation: Mutation, result: SyncResult) {
        guard let index = pending.firstIndex(where: { $0.id == mutation.id }) else { return }
        pending.remove(at: index); attempted.remove(mutation.id)
        if let history = result.history { self.history = history }
        if let record = result.record {
            applyRecord(record)
            // Only rebase unsent successors on this acknowledged edit, never on another device's edit.
            for i in pending.indices where pending[i].record.id == record.id && pending[i].base == mutation.base && !attempted.contains(pending[i].id) {
                pending[i].base = record.revision; pending[i].record.revision = record.revision
            }
        }
        if let conflict = result.conflict { applyConflict(conflict); applyRecord(conflict.server) }
    }
    public mutating func applyRecord(_ record: Record) {
        guard records[record.id]?.purged != true else { return }
        if !record.kind.isEmpty && (records[record.id]?.revision ?? -1) <= record.revision { records[record.id] = record }
    }
    private mutating func applyConflict(_ conflict: Conflict) {
        // A retried mutation can return the original receipt after a newer feed entry arrived.
        if let known = conflicts[conflict.id],
           (known.local.purged == true || known.server.purged == true) &&
           conflict.local.purged != true && conflict.server.purged != true { return }
        if let known = conflicts[conflict.id],
           (known.resolved && conflict.local.purged != true && conflict.server.purged != true) ||
            known.server.revision > conflict.server.revision { return }
        conflicts[conflict.id] = conflict
    }
    public mutating func apply(_ page: Page) {
        if page.reset == true {
            recoveryRequired = true
            return
        }
        if let history = page.history { self.history = history }
        for change in page.changes {
            if let r = change.record { applyRecord(r) }
            if let c = change.conflict { applyConflict(c) }
        }
        cursor = page.cursor
    }
    public mutating func applyResolution(_ result: SyncResult) {
        if let history = result.history { self.history = history }
        if let r = result.record { applyRecord(r) }
        if let c = result.conflict { applyConflict(c); applyRecord(c.server) }
    }
}
