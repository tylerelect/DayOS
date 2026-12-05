import SwiftUI
import DayCore

struct RecoveryView: View {
    let store: AppStore
    @State private var editing: ReviewDraft?

    private struct ReviewDraft: Identifiable {
        let item: RecoveryItem
        let server: Record?
        var id: String { item.id }
    }

    var body: some View {
        List {
            if store.state.recoveryRequired == true {
                Section {
                    Text("The server history changed or this device used an older sync protocol. Your local records and pending edits are still saved.")
                    Button("Load server workspace for comparison") {
                        Task { await store.loadRestoredWorkspace() }
                    }
                    .disabled(store.syncing)
                }
            } else if store.state.recoveryQueue.isEmpty {
                ContentUnavailableView("No versions to review", systemImage: "checkmark.circle")
            } else {
                Section("Review recovered versions") {
                    ForEach(store.state.recoveryQueue) { item in
                        let server = store.state.records[item.local.id]
                        VStack(alignment: .leading, spacing: 8) {
                            comparison(item, server: server)
                            if server?.purged == true {
                                Text("Permanently removed on the server. This version cannot be restored.").foregroundStyle(.secondary)
                            } else {
                            Button(item.rejection == nil ? "Submit this device’s version" : "Edit and resubmit") {
                                if item.rejection == nil {
                                    store.chooseRecovery(item, choice: .local, shown: server)
                                } else {
                                    editing = ReviewDraft(item: item, server: server)
                                }
                            }
                            .buttonStyle(.borderless)
                            }
                            Button("Keep current server version") {
                                store.chooseRecovery(item, choice: .server, shown: server)
                            }
                            .buttonStyle(.borderless)
                        }
                        .disabled(store.state.pending.contains { $0.record.id == item.local.id })
                    }
                }
            }

            let reviewed = (store.state.recoveryItems ?? [:]).values.filter { $0.choice != nil }
                .sorted { ($0.local.title, $0.id) < ($1.local.title, $1.id) }
            if !reviewed.isEmpty {
                Section("Recovery history") {
                    ForEach(reviewed) { item in
                        DisclosureGroup(item.local.title) {
                            Text(item.choice == .local ? "Queued this device’s version" : "Kept the server version")
                            comparison(item, server: item.restored)
                        }
                    }
                }
            }
        }
        .sheet(item: $editing) { draft in
            RecordEditor(store: store, draft: draft.item.local) { record in
                store.chooseRecovery(draft.item, choice: .local, shown: draft.server, replacement: record)
            }
        }
    }

    private func comparison(_ item: RecoveryItem, server: Record?) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.origin.rawValue).font(.caption).foregroundStyle(.secondary)
            if let rejection = item.rejection { Text(rejection.rawValue) }
            if let reason = item.serverReason, !reason.isEmpty {
                Text("Server: \(reason)").font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text(item.local.title).font(.headline)
            if item.local.deleted { Text("Deleted in this version").foregroundStyle(.secondary) }
            if let server {
                ForEach(item.local.differences(from: server), id: \.self) { Text($0) }
            } else {
                Text("This record is absent on the server.")
            }
            DisclosureGroup("Compare record details") {
                Text("This device").font(.headline)
                Text(item.local.body).textSelection(.enabled)
                Text("Server").font(.headline)
                Text(server?.body ?? "Record absent").textSelection(.enabled)
                if let previous = item.previousConflict {
                    Text("Previous conflict’s server version").font(.headline)
                    Text(previous.server.title)
                    Text(previous.server.body).textSelection(.enabled)
                    Text(previous.resolved ? "Previously resolved" : "Previously unresolved").font(.caption)
                }
            }
        }
    }
}
