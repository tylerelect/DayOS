import Foundation
import SwiftData
import DayCore

@Model
final class CacheRow {
    @Attribute(.unique) var key: String
    var payload: Data
    init(key: String, payload: Data) { self.key = key; self.payload = payload }
}
private struct CacheMetadata: Codable, Sendable {
    var cursor: Int64
    var history: String?
    var recoveryRequired: Bool?
    var pendingOrder: [String]
    var attempted: Set<String>
}

struct CacheSavePlan: Sendable {
    let updates: [String: Data]
    let deletions: [String]
}

/// Per-record SwiftData rows, with the cursor and durable outbox in the same save transaction.
@MainActor
final class LocalCache {
    private let container: ModelContainer
    private let context: ModelContext
    private var rows: [String: CacheRow] = [:]
    private var previous = SyncState()
    init(configuration: ModelConfiguration = ModelConfiguration(cloudKitDatabase: .none)) throws {
        container = try ModelContainer(for: CacheRow.self, configurations: configuration)
        context = ModelContext(container)
        context.autosaveEnabled = false
    }
    func load() throws -> SyncState {
        rows = Dictionary(uniqueKeysWithValues: try context.fetch(FetchDescriptor<CacheRow>()).map { ($0.key, $0) })
        guard let meta = rows["meta"] else {
            guard rows.isEmpty else { throw AppError(message: "Workspace metadata is missing; data was not erased.") }
            return SyncState()
        }
        let decoder = JSONDecoder()
        let m = try decoder.decode(CacheMetadata.self, from: meta.payload)
        var state = SyncState(); state.cursor = m.cursor; state.attempted = m.attempted
        state.history = m.history; state.recoveryRequired = m.recoveryRequired
        for (key, row) in rows {
            if key.hasPrefix("r:") { let r = try decoder.decode(Record.self, from: row.payload); state.records[r.id] = r }
            if key.hasPrefix("recovery:") {
                let item = try decoder.decode(RecoveryItem.self, from: row.payload)
                if state.recoveryItems == nil { state.recoveryItems = [:] }
                state.recoveryItems?[item.id] = item
            }
            if key.hasPrefix("c:") { let c = try decoder.decode(Conflict.self, from: row.payload); state.conflicts[c.id] = c }
        }
        for id in m.pendingOrder {
            guard let row = rows["m:" + id] else { throw AppError(message: "A pending edit is missing; data was not erased.") }
            state.pending.append(try decoder.decode(Mutation.self, from: row.payload))
        }
        previous = state; return state
    }
    nonisolated static func prepare(from previous: SyncState, to state: SyncState) throws -> CacheSavePlan {
        let encoder = JSONEncoder()
        var updates: [String: Data] = [:]; var deletions: [String] = []
        func collect<T: Codable & Equatable>(_ old: [String: T], _ next: [String: T], prefix: String) throws {
            for (id, value) in next where old[id] != value { updates[prefix + id] = try encoder.encode(value) }
            for id in old.keys where next[id] == nil { deletions.append(prefix + id) }
        }
        if previous.records != state.records { try collect(previous.records, state.records, prefix: "r:") }
        if previous.conflicts != state.conflicts { try collect(previous.conflicts, state.conflicts, prefix: "c:") }
        if previous.pending != state.pending {
            try collect(Dictionary(uniqueKeysWithValues: previous.pending.map { ($0.id, $0) }), Dictionary(uniqueKeysWithValues: state.pending.map { ($0.id, $0) }), prefix: "m:")
        }
        if previous.recoveryItems != state.recoveryItems { try collect(previous.recoveryItems ?? [:], state.recoveryItems ?? [:], prefix: "recovery:") }
        updates["meta"] = try encoder.encode(CacheMetadata(cursor: state.cursor, history: state.history, recoveryRequired: state.recoveryRequired, pendingOrder: state.pending.map(\.id), attempted: state.attempted))
        return CacheSavePlan(updates: updates, deletions: deletions)
    }
    func save(_ state: SyncState) throws {
        try apply(Self.prepare(from: previous, to: state), state: state)
    }
    /// The caller validates the generation before applying a prepared diff.
    func apply(_ plan: CacheSavePlan, state: SyncState) throws {
        var nextRows = rows
        do {
            for (key, data) in plan.updates {
                if let row = rows[key] { row.payload = data }
                else { let row = CacheRow(key: key, payload: data); context.insert(row); nextRows[key] = row }
            }
            for key in plan.deletions { if let row = rows[key] { context.delete(row); nextRows.removeValue(forKey: key) } }
            try context.save(); rows = nextRows; previous = state
        } catch {
            context.rollback()
            if let restored = try? context.fetch(FetchDescriptor<CacheRow>()) { rows = Dictionary(uniqueKeysWithValues: restored.map { ($0.key, $0) }) }
            throw error
        }
    }
}
