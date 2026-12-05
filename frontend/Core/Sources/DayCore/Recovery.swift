import Foundation

public struct RecoveryItem: Codable, Equatable, Identifiable, Sendable {
    public enum Origin: String, Codable, Sendable {
        case pending = "Pending edit"
        case cached = "Previously synced record"
        case conflict = "Previous conflict"
        case rejected = "Rejected edit"
    }

    public let id: String
    public let local: Record
    public internal(set) var restored: Record?
    public let origin: Origin
    public let mutation: Mutation?
    public let attempted: Bool
    public let previousConflict: Conflict?
    public var rejection: Rejection?
    /// Bounded server explanation for the rejected head edit; nil for older caches.
    public var serverReason: String? = nil

    public enum Rejection: String, Codable, Sendable {
        case invalid = "The server rejected the record or request. Review the fields before retrying."
        case duplicate = "The server already used this operation ID for different content."
        case prerequisite = "An earlier edit of this record was rejected. Review this version before resubmitting."
    }
    public var choice: Choice?

    public enum Choice: String, Codable, Sendable {
        case local, server
    }
}

extension SyncState {
    /// A device migrated from the old protocol cannot prove that its cached base is current.
    public var needsHistoryOnboarding: Bool {
        history == nil && (cursor != 0 || !records.isEmpty || !conflicts.isEmpty ||
                            !attempted.isEmpty || pending.contains { $0.base != 0 })
    }

    public var recoveryQueue: [RecoveryItem] {
        (recoveryItems ?? [:]).values.filter { $0.choice == nil }.sorted {
            if ($0.origin == .rejected) != ($1.origin == .rejected) { return $0.origin == .rejected }
            if ($0.origin == .pending) != ($1.origin == .pending) { return $0.origin == .pending }
            return ($0.local.title, $0.id) < ($1.local.title, $1.id)
        }
    }

    /// Adopt a fully fetched snapshot from the new history in the same save as the recovery queue.
    public mutating func reconcile(with restored: SyncState) {
        guard recoveryRequired == true, restored.history != nil else { return }
        var items = recoveryItems ?? [:]

        func preserve(_ record: Record, origin: RecoveryItem.Origin, mutation: Mutation? = nil, conflict: Conflict? = nil) {
            let current = restored.records[record.id]
            var comparable = record
            if let current { comparable.revision = current.revision }
            guard mutation != nil || conflict != nil || comparable != current else { return }
            let id = mutation?.id ?? UUID().uuidString.lowercased()
            items[id] = RecoveryItem(id: id, local: record, restored: current, origin: origin,
                                     mutation: mutation, attempted: mutation.map { attempted.contains($0.id) } ?? false,
                                     previousConflict: conflict)
        }

        for record in records.values { preserve(record, origin: .cached) }
        for mutation in pending { preserve(mutation.record, origin: .pending, mutation: mutation) }
        for conflict in conflicts.values where restored.conflicts[conflict.id] != conflict {
            preserve(conflict.local, origin: .conflict, conflict: conflict)
            if !conflict.server.kind.isEmpty { preserve(conflict.server, origin: .conflict) }
        }

        self = restored
        recoveryItems = items
    }

    /// Keep the rejected payload and any dependent edits for review while unrelated writes proceed.
    @discardableResult
    public mutating func quarantine(_ mutation: Mutation, rejection: RecoveryItem.Rejection, reason: String? = nil) -> Int {
        guard let index = pending.firstIndex(of: mutation) else { return 0 }
        let affected = pending[index...].filter { $0.record.id == mutation.record.id }
        let ids = Set(affected.map(\.id))
        if recoveryItems == nil { recoveryItems = [:] }
        for item in affected {
            recoveryItems?[item.id] = RecoveryItem(id: item.id, local: item.record,
                restored: records[item.record.id], origin: .rejected, mutation: item,
                attempted: attempted.contains(item.id), previousConflict: nil,
                rejection: item.id == mutation.id ? rejection : .prerequisite,
                serverReason: item.id == mutation.id ? reason : nil)
        }
        pending.removeAll { ids.contains($0.id) }
        attempted.subtract(ids)
        return affected.count
    }

    /// A form opened before adopting a restored history remains a reviewable local draft.
    public mutating func preserveOpenDraft(_ record: Record) {
        let id = UUID().uuidString.lowercased()
        if recoveryItems == nil { recoveryItems = [:] }
        recoveryItems?[id] = RecoveryItem(id: id, local: record, restored: records[record.id],
                                           origin: .pending, mutation: nil, attempted: false,
                                           previousConflict: nil)
    }

    /// The chosen draft becomes a new mutation based on the exact server version the user saw.
    @discardableResult
    public mutating func chooseRecovery(_ id: String, choice: RecoveryItem.Choice, shown: Record?, replacement: Record? = nil) -> Bool {
        guard recoveryRequired != true, history != nil, var item = recoveryItems?[id],
              item.choice == nil, records[item.local.id] == shown,
              !pending.contains(where: { $0.record.id == item.local.id }) else { return false }
        if choice == .local {
            var record = replacement ?? item.local
            guard shown?.purged != true, record.purged != true, record.id == item.local.id, record.kind == item.local.kind else { return false }
            record.revision = shown?.revision ?? 0
            edit(record)
        }
        item.restored = shown
        item.choice = choice
        recoveryItems?[id] = item
        return true
    }
}
