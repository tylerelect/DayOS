import SwiftUI
import DayCore

struct TodayView: View {
    let store: AppStore
    let edit: (Record) -> Void
    @State private var details: Record?
    private var tasks: [Record] { store.records.filter { $0.kind == "task" && !$0.done }.sorted { ($0.due.isEmpty ? "9999" : $0.due) < ($1.due.isEmpty ? "9999" : $1.due) } }
    private var events: [Record] {
        store.records.filter { r in
            guard r.kind == "event", let date = try? Date(r.start, strategy: .iso8601) else { return false }
            return Calendar.current.isDateInToday(date)
        }.sorted { $0.start < $1.start }
    }
    var body: some View {
        List {
            Section {
                Text(Date().formatted(date: .complete, time: .omitted)).foregroundStyle(.secondary)
                HStack { Label("\(tasks.count) open", systemImage: "checklist"); Spacer(); Label("\(events.count) events", systemImage: "calendar") }.font(.subheadline)
                if let active = store.activeOverview {
                    Text(active.body).textSelection(.enabled)
                    Button("Generation details") { details = active }.buttonStyle(.borderless)
                    Text("\(active.model) · \(active.created) · \(active.source)").font(.caption).foregroundStyle(.secondary)
                } else { Text("Generate your first overview from the records on this device.").foregroundStyle(.secondary) }
                Button("Generate with Apple Intelligence", systemImage: "sparkles") { Task { await store.generate(deep: false) } }.disabled(store.generating)
                #if os(macOS)
                Button("Deep analysis with MLX", systemImage: "cpu") { Task { await store.generate(deep: true) } }.disabled(store.generating)
                #else
                Button("Request analysis on Mac", systemImage: "laptopcomputer") {
                    store.requestMacAnalysis(regenerating: store.activeOverview)
                }
                #endif
                if store.generating { ProgressView("Generating locally…") }
            } header: { Text("Daily briefing") }
            if !store.macAnalysisRequests.isEmpty {
                Section("Mac analysis requests") {
                    ForEach(store.macAnalysisRequests.prefix(10)) { request in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(request.created).font(.caption).foregroundStyle(.secondary)
                            if request.done {
                                if request.body.isEmpty {
                                    Text("Cancelled")
                                } else if let result = store.records.first(where: { $0.id == request.body && $0.kind == "overview" }) {
                                    Button("View result") { details = result }.buttonStyle(.borderless)
                                } else {
                                    Text("Result unavailable on this device")
                                }
                            } else {
                                Text(request.source.isEmpty ? "New briefing" : "Regenerate using the Mac’s current workspace")
                                #if os(macOS)
                                Button("Run with local MLX") {
                                    Task { await store.generate(deep: true, request: request) }
                                }
                                .disabled(store.generating)
                                .buttonStyle(.borderless)
                                #endif
                                Button("Cancel request", role: .destructive) {
                                    store.cancelMacAnalysis(request)
                                }
                                .buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }
            Section("Suggested actions · review before adding") {
                let suggestions = store.records.filter { $0.kind == "suggestion" && !$0.done && $0.source == store.activeOverview?.id }
                if suggestions.isEmpty { Text("No new suggestions in the active overview.").foregroundStyle(.secondary) }
                ForEach(suggestions) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.title).font(.headline); Text(r.body).font(.subheadline)
                        if !r.due.isEmpty { Text("Suggested due: \(r.due)").font(.caption) }
                        HStack {
                            Button("Add task") { store.acceptSuggestion(r) }.buttonStyle(.borderless)
                            Button("Dismiss") { var v = r; v.done = true; _ = store.edit(v) }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            Section("Next tasks") {
                if tasks.isEmpty { Text("No open tasks.").foregroundStyle(.secondary) }
                ForEach(tasks.prefix(12)) { r in
                    HStack {
                        Button("Complete", systemImage: "circle") { var v = r; v.done = true; _ = store.edit(v) }.labelStyle(.iconOnly).buttonStyle(.plain)
                        Button { edit(r) } label: { VStack(alignment: .leading) { Text(r.title); if !r.due.isEmpty { Text(r.due).font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain)
                    }
                }
                Button("New task", systemImage: "plus") { edit(Record(kind: "task", title: "")) }
            }
            Section("Calendar today") {
                if events.isEmpty { Text("No imported events today.").foregroundStyle(.secondary) }
                ForEach(events) { r in VStack(alignment: .leading) { Text(r.title); if let d = try? Date(r.start, strategy: .iso8601) { Text(d.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary) } } }
            }
        }
        .sheet(item: $details) { GenerationDetailsView(store: store, overview: $0) }
    }
}
