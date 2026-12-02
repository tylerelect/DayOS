import SwiftUI

/// Only meaningful sync state changes are shown here. A successful heartbeat
/// must never insert/remove a view, resize the bar or animate an icon.
struct SyncStatusBar: View {
    let store: AppStore
    private var pending: Int { store.state.pending.count }
    private var recovery: Bool { store.state.recoveryRequired == true }
    private var text: String {
        if recovery { return "Review recovery" }
        if !store.unresolved.isEmpty { return "Review conflicts" }
        if store.endpoint.isEmpty { return "Not paired" }
        if !store.connected { return "Offline" }
        return pending > 0 ? "Changes pending" : "Synced"
    }
    private var symbol: String {
        if recovery || !store.unresolved.isEmpty { return "exclamationmark.triangle" }
        if !store.connected { return "wifi.slash" }
        return pending > 0 ? "arrow.triangle.2.circlepath" : "checkmark.circle"
    }
    private var tint: Color {
        if recovery || !store.unresolved.isEmpty { return .orange }
        if !store.connected { return .secondary }
        return pending > 0 ? .accentColor : .green
    }
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.body.weight(.medium)).foregroundStyle(tint)
                .frame(width: 26, height: 24)
                .accessibilityHidden(true)
            Text(text).font(.footnote.weight(.medium)).lineLimit(1)
            Spacer(minLength: 8)
            Text(pending > 0 ? "\(pending) pending" : "")
                .font(.caption.monospacedDigit()).lineLimit(1).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .transaction { $0.animation = nil; $0.disablesAnimations = true }
        .accessibilityElement(children: .combine)
    }
}
