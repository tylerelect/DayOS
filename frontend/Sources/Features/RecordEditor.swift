import SwiftUI
import DayCore

struct RecordEditor: View {
    let store: AppStore
    let onSave: ((Record) -> Bool)?
    @State private var draft: Record
    @State private var workspaceVersion: UUID
    init(store: AppStore, draft: Record, onSave: ((Record) -> Bool)? = nil) {
        self.store = store
        self.onSave = onSave
        _draft = State(initialValue: draft)
        _workspaceVersion = State(initialValue: store.workspaceVersion)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var hasDue = false
    @State private var date = Date()
    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                TextField("Details", text: $draft.body, axis: .vertical).lineLimit(4...12).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                if ["task", "source"].contains(draft.kind) {
                    Picker("Project", selection: $draft.project) {
                        Text("None").tag("")
                        ForEach(store.records.filter { $0.kind == "project" }.sorted { $0.title < $1.title }) { p in Text(p.title).tag(p.id) }
                    }
                }
                if draft.kind == "task" {
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $date, displayedComponents: .date) }
                    Toggle("Completed", isOn: $draft.done)
                }
            }
            .navigationTitle("\(draft.kind.capitalized)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if draft.kind == "task" { draft.due = hasDue ? date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) : "" }
                    if onSave?(draft) ?? store.saveDraft(draft, workspaceVersion: workspaceVersion) { dismiss() }
                }.disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title.utf8.count > 1000 || draft.body.utf8.count > 200000) }
            }
            .onAppear {
                hasDue = !draft.due.isEmpty
                if let parsed = try? Date(draft.due, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) { date = parsed }
            }
        }.frame(minWidth: 320, minHeight: 360)
    }
}
