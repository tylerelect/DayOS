import SwiftUI
import DayCore

struct ConflictView: View {
    let store: AppStore

    var body: some View {
        List {
            if store.unresolved.isEmpty { ContentUnavailableView("No conflicts", systemImage: "checkmark.circle") }
            ForEach(store.unresolved) { conflict in
                Section(conflict.local.title) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("What changed").font(.headline)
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
    }
}
