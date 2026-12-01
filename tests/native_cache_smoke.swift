import DayCore
import Foundation
import SwiftData

@main
struct NativeCacheSmoke {
    @MainActor
    static func main() throws {
        let args = CommandLine.arguments
        let url = URL(fileURLWithPath: args[2])
        let cache = try LocalCache(configuration: ModelConfiguration(url: url, cloudKitDatabase: .none))
        var state = try cache.load()
        switch args[1] {
        case "seed":
            state.apply(Page(cursor: 8, changes: [Change(record: .init(id: "task", kind: "task",
                title: "Old server", revision: 8))], history: "8:original"))
            let original = try require(state.records["task"])
            var draft = original
            draft.title = "Offline edit"
            state.edit(draft)
            let pending = try require(state.pending.first)
            state.markAttempted(pending.id)
            state.recoveryRequired = true
            try cache.save(state)
        case "recover":
            let pending = try require(state.pending.first)
            try check(state.history == "8:original" && state.recoveryRequired == true)
            try check(state.attempted.contains(pending.id) && pending.record.title == "Offline edit")
            var restored = SyncState()
            restored.apply(Page(cursor: 8, changes: [Change(record: .init(id: "task", kind: "task",
                title: "Restored server", revision: 8))], history: "8:restored"))
            state.reconcile(with: restored)
            try cache.save(state)
        case "review":
            let item = try require(state.recoveryQueue.first)
            let current = try require(state.records["task"])
            try check(state.pending.isEmpty && state.attempted.isEmpty && state.history == "8:restored")
            try check(state.recoveryRequired != true && state.recoveryQueue.count == 2)
            try check(item.mutation?.id == item.id && item.local.title == "Offline edit" && item.attempted)
            try check(current.title == "Restored server")
            try check(state.chooseRecovery(item.id, choice: .local, shown: current))
            try cache.save(state)
        case "verify":
            let queued = try require(state.pending.first)
            let archive = try require(state.recoveryItems?.values.first { $0.choice == .local })
            try check(queued.id != archive.id && queued.base == 8 && queued.record.title == "Offline edit")
            try check(archive.mutation?.id == archive.id && state.history == "8:restored")
        default:
            throw SmokeFailure("unknown test phase")
        }
    }

    private static func require<Value>(_ value: Value?, line: UInt = #line) throws -> Value {
        guard let value else { throw SmokeFailure("Missing expected value at line \(line)") }
        return value
    }

    private static func check(_ condition: Bool, line: UInt = #line) throws {
        guard condition else { throw SmokeFailure("Recovery check failed at line \(line)") }
    }
}

private struct SmokeFailure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
