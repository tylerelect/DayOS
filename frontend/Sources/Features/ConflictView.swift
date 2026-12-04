import SwiftUI
import DayCore

struct ConflictView: View {
    let store: AppStore

    @State private var appleDeletion: Record?

    var body: some View {
        List {
            if store.unresolved.isEmpty && store.appleConflicts.isEmpty { ContentUnavailableView("No conflicts", systemImage: "checkmark.circle") }
            ForEach(store.appleConflicts) { record in
                Section(record.title) {
                    Text(record.appleIssue ?? "")
                    if record.calendarCopyNeedsManualReview {
                        Text(record.deleted ? "Restore the DayOS item before reviewing its Calendar copy." : "Resolve the unsupported change in Calendar, then refresh.").foregroundStyle(.secondary)
                    } else if record.appleResolution != nil {
                        Text("Waiting for an authorized Apple device").foregroundStyle(.secondary)
                    } else {
                        Button("Keep Apple version") { chooseAppleVersion("apple", record: record) }
                        if record.deleted {
                            Button("Delete Apple item", role: .destructive) { appleDeletion = record }
                                .confirmationDialog(record.appleRecurringReminder == true ? "Delete the entire Apple Reminders series?" : "Delete the changed Apple item?", isPresented: Binding(
                                    get: { appleDeletion?.id == record.id },
                                    set: { if !$0 { appleDeletion = nil } }
                                )) {
                                    Button("Delete from Apple", role: .destructive) { chooseAppleVersion("dayos", record: record) }
                                }
                        } else {
                            Button("Keep DayOS version") { chooseAppleVersion("dayos", record: record) }
                        }
                    }
                }
            }
            ForEach(store.unresolved) { conflict in
                Section(conflict.local.title) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What changed").font(.headline)
                        Text("Server revision \(conflict.server.revision) · Submitted revision \(conflict.local.revision)")
                            .font(.caption).foregroundStyle(.secondary)
                        ForEach(conflict.local.differences(from: conflict.server), id: \.self) { difference in
                            Text(difference)
                        }
                        DisclosureGroup("Compare both versions") {
                            VStack(alignment: .leading, spacing: 8) {
                                version("Submitted version", conflict.local)
                                Divider()
                                version("Server version", conflict.server)
                            }
                            .padding(.vertical, 8)
                        }
                        Button("Keep submitted version") { Task { await store.resolve(conflict, choice: "local") } }
                            .disabled(!store.connected || store.syncing)
                        Button("Keep server version") { Task { await store.resolve(conflict, choice: "server") } }
                            .disabled(!store.connected || store.syncing)
                    }
                    .padding(.vertical, 6)
                }
            }
        }
    }

    private func chooseAppleVersion(_ choice: String, record: Record) {
        guard store.appleConflicts.contains(record) else { return }
        var updated = record
        updated.appleResolution = choice
        if choice == "dayos" && record.deleted && record.appleRecurringReminder == true {
            updated.appleDeleteSeries = true
        }
        _ = store.edit(updated)
    }

    @ViewBuilder private func version(_ title: String, _ record: Record) -> some View {
        Text(title).font(.headline)
        Text(record.title)
        if !record.body.isEmpty { Text(record.body).textSelection(.enabled) }
        if !record.start.isEmpty || !record.end.isEmpty {
            let allDay = PlannerDates.isAllDay(record)
            let times = [record.start, record.end].filter { !$0.isEmpty }.map { value in
                PlannerDates.calendarInstant(value)?.formatted(date: .abbreviated, time: allDay ? .omitted : .shortened) ?? value
            }
            Text((allDay ? "All day · " : "") + times.joined(separator: " – "))
                .font(.subheadline).foregroundStyle(.secondary)
        }
        DisclosureGroup("All fields and sync metadata") {
            let fields: [(String, String)] = [
                ("Type", record.kind), ("Project", record.project), ("Due", record.due),
                ("Completed", record.done ? "Yes" : "No"), ("Deleted", record.deleted ? "Yes" : "No"),
                ("Permanently removed", record.purged == true ? "Yes" : "No"),
                ("Priority", record.priority ?? "None"), ("Profile", record.profile ?? "None"),
                ("Repeat", record.recurrence ?? "None"), ("Parent", record.parent ?? "None"),
                ("Planned minutes", record.estimatedMinutes.map { String($0) } ?? "None"),
                ("All day", PlannerDates.isAllDay(record) ? "Yes" : "No"),
                ("Calendar override", record.calendarOverride == true ? "Yes" : "No"),
                ("Created", record.created), ("Completion history", record.completedAt ?? "None"),
                ("Source", record.source), ("Model", record.model),
                ("Apple copy baseline", record.appleCopyBaseline ?? "None"),
                ("Apple copy removed", record.appleCopyRemoved.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Apple item identity", record.appleIdentity ?? "None"),
                ("Apple calendar or list", record.appleContainer ?? "None"),
                ("Observed Apple version", record.appleObserved ?? "None"),
                ("Apple review issue", record.appleIssue ?? "None"),
                ("Apple resolution", record.appleResolution ?? "None"),
                ("Apple sync baseline", record.appleBaseline ?? "None"),
                ("Apple event repeats", record.appleRecurringEvent.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Future occurrences", record.appleFutureEvents.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Apple completion source", record.appleCompletionOf ?? "None"),
                ("Apple reminder repeats", record.appleRecurringReminder.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Delete Apple series", record.appleDeleteSeries.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Apple original removed", record.appleOriginalRemoved.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Apple copy link", record.appleLink ?? "None"),
                ("Apple copy approved", record.appleApproved.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Apple destination", record.appleTarget ?? "None"),
                ("Apple deletion requested", record.appleDeleteRequested.map { $0 ? "Yes" : "No" } ?? "Unspecified"),
                ("Revision", String(record.revision))
            ]
            ForEach(fields, id: \.0) { label, value in
                LabeledContent(label, value: value).textSelection(.enabled)
            }
        }
    }
}
