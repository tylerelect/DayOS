import SwiftUI
import DayCore

struct RecordDeleteConfirmation: View {
    let record: Record
    let cancel: () -> Void
    let confirm: () -> Void

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Image(systemName: "trash.circle.fill")
                    .font(.system(size: 54))
                    .foregroundStyle(.red)
                    .accessibilityHidden(true)
                Text("Are you sure you want to delete \(record.title)?")
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text(record.hasLinkedAppleItem
                     ? "This moves the item to Recently Deleted. Its linked Apple item is removed when an authorized device syncs."
                     : "This moves the item to Recently Deleted. You can restore it there.")
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Spacer()
                Button(role: .destructive, action: confirm) {
                    Text("Delete").frame(maxWidth: .infinity, minHeight: 48)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                Button("Cancel", action: cancel)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(24)
            .navigationTitle("Delete item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) } }
        }
        .modifier(ThemeTint())
    }
}
