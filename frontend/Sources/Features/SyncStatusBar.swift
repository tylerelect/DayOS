import SwiftUI

/// Compact semantic status, without a network icon or a bottom overlay.
struct SyncStatusBar: View {
    let store: AppStore
    var detailed = false
    var text: String {
        if store.state.recoveryRequired == true { return "Recovery required" }
        if (!store.unresolved.isEmpty || !store.appleConflicts.isEmpty) { return "Conflicts" }
        if store.endpoint.isEmpty { return detailed ? "Not paired" : "Unpaired" }
        if store.syncing { return "Syncing" }
        if !store.connected { return "Offline" }
        return store.state.pending.isEmpty ? "Synced" : "Pending"
    }
    var tint: Color {
        if store.state.recoveryRequired == true || (!store.unresolved.isEmpty || !store.appleConflicts.isEmpty) { return .orange }
        if store.endpoint.isEmpty || !store.connected && !store.syncing { return .secondary }
        return .green
    }
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
            Text(text).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
            if detailed {
                Spacer()
                Text("\(store.state.pending.count) queued edits · \(store.conflictAttentionCount) conflicts")
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}
