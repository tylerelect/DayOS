import SwiftUI

/// Compact semantic status, without a network icon or a bottom overlay.
struct SyncStatusBar: View {
    let store: AppStore
    var detailed = false
    var text: String {
        if store.state.recoveryRequired == true { return "Recovery required" }
        if store.endpoint.isEmpty { return detailed ? "Not paired" : "Unpaired" }
        if store.syncing { return "Syncing" }
        if !store.connected { return "Offline" }
        if !store.state.pending.isEmpty { return "Queued edits" }
        return store.conflictAttentionCount > 0 ? "Review conflicts" : "Workspace synced"
    }
    var tint: Color {
        if store.state.recoveryRequired == true || store.conflictAttentionCount > 0 { return .orange }
        if store.endpoint.isEmpty || !store.connected && !store.syncing { return .secondary }
        return .green
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
                Text(text).font(.caption.weight(.semibold)).foregroundStyle(tint).lineLimit(1)
            }
            if detailed {
                LabeledContent("Queued edits", value: String(store.state.pending.count))
                    .font(.caption).foregroundStyle(.secondary)
                LabeledContent("Conflicts for review", value: String(store.conflictAttentionCount))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
    }
}
