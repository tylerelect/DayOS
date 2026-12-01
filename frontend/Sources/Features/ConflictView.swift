import SwiftUI
import DayCore

struct ConflictView: View {
    let store: AppStore
    var body: some View {
        List {
            if store.unresolved.isEmpty { ContentUnavailableView("No conflicts", systemImage: "checkmark.circle") }
            ForEach(store.unresolved) { c in
                Section(c.local.title) {
                    Text("Summary of differences").font(.headline)
                    ForEach(c.local.differences(from: c.server), id: \.self) { Text($0) }
                    DisclosureGroup("Compare both versions") {
                        Text("Submitted version").font(.headline); Text(c.local.title); Text(c.local.body).textSelection(.enabled)
                        Text("Server version").font(.headline); Text(c.server.title); Text(c.server.body).textSelection(.enabled)
                    }
                    Button("Keep submitted version") { Task { await store.resolve(c, choice: "local") } }.disabled(!store.connected || store.syncing)
                    Button("Keep server version") { Task { await store.resolve(c, choice: "server") } }.disabled(!store.connected || store.syncing)
                }
            }
        }
    }
}
