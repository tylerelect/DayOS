import SwiftUI
import DayCore

struct RecordList: View {
    let store: AppStore
    let kind: String
    let edit: (Record) -> Void
    @State private var search = ""
    @State private var taskFilter = "All"
    @State private var deletion: Record?
    @State private var tickCopy: Record?
    @State private var generationDetails: Record?
    private var projectsByID: [String: Record] {
        store.records.reduce(into: [String: Record]()) { projects, record in
            guard ["project", "subject"].contains(record.kind), projects[record.id] == nil else { return }
            projects[record.id] = record
        }
    }
    private var items: [Record] {
        store.records.filter { store.profileIsVisible($0) && $0.kind == kind && (kind != "task" || taskFilter == "All" || (taskFilter == "Completed" ? $0.done : !$0.done)) && (search.isEmpty || $0.title.localizedStandardContains(search) || $0.body.localizedStandardContains(search)) }.sorted { a, b in
            if kind == "event" { return a.start < b.start }
            if kind == "task" { if a.done != b.done { return !a.done }; return (a.due.isEmpty ? "9999" : a.due, a.priorityRank, a.title, a.id) < (b.due.isEmpty ? "9999" : b.due, b.priorityRank, b.title, b.id) }
            return a.created > b.created
        }
    }
    var body: some View {
        let projectsByID = projectsByID
        return List {
            if kind == "task" { ProgressDashboard(store: store) }
            if kind == "task" { Picker("Tasks", selection: $taskFilter) { ForEach(["All", "Open", "Completed"], id: \.self) { Text($0) } }.pickerStyle(.segmented) }
            if items.isEmpty { ContentUnavailableView("Nothing here yet", systemImage: "tray", description: Text("Add a record or import a source from Settings.")) }
            ForEach(items) { r in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .top) {
                        if kind == "task" { Button(r.done ? "Reopen" : "Complete", systemImage: r.done ? "checkmark.circle.fill" : "circle") { _ = store.toggleReminderCompletion(r) }.labelStyle(.iconOnly).buttonStyle(.plain) }
                        if kind == "project" {
                            NavigationLink(value: NativeNavigation.Route.project(r.id)) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(r.title).font(.headline)
                                    ProjectProgressSummary(record: r, records: store.records)
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }
                        } else { Text(r.title).font(.headline).strikethrough(r.done) }
                        Spacer()
                        if kind == "overview", store.activeOverview?.id == r.id { Text("Active").font(.caption).foregroundStyle(.secondary) }
                    }
                    if !r.body.isEmpty && kind != "overview" { Text(r.body).font(.subheadline).textSelection(.enabled) }
                    if !r.due.isEmpty { Text("Due \(PlannerDates.display(r.due))").font(.caption) }
                    if let issue = r.appleAlarmIssue, !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
                    if kind == "task", let priority = r.priorityLabel { Text(priority).font(.caption).foregroundStyle(.secondary) }
                    if !r.start.isEmpty { Text(PlannerDates.display(r.start, dateOnly: PlannerDates.isAllDay(r))).font(.caption) }
                    let sourceLabel = [r.source, r.model].filter { !$0.isEmpty }.joined(separator: " · ")
                    if !sourceLabel.isEmpty { Text(sourceLabel).font(.caption).foregroundStyle(.secondary) }
                    if let project = projectsByID[r.project] { Label(project.title, systemImage: "folder").font(.caption).foregroundStyle(.secondary) }
                    AdaptiveActions {
                        if kind == "task", !r.done {
                            Button("Postpone") { store.reminderSnoozeID = r.id }.buttonStyle(.borderless)
                                .accessibilityIdentifier("postpone-record-\(r.title)")
                            Button("Reschedule work") { store.postponeID = r.id }.buttonStyle(.borderless)
                        }
                        if ["task", "project", "source"].contains(kind) { Button(kind == "source" && r.source != "Manual" ? "Link project" : "Edit") { edit(r) }.buttonStyle(.borderless) }
                        if kind == "source" { Button("Analyze locally") { Task { await store.generate(deep: false, focused: r) } }.disabled(store.generating).buttonStyle(.borderless) }
                        if kind == "overview" {
                            Button("Make active") { store.selectOverview(r) }.buttonStyle(.borderless)
                            Button("View overview") { generationDetails = r }.buttonStyle(.borderless)
                        }
                        if kind == "task", store.tickPublishEnabled, !r.done, r.source != "TickTick" {
                            Button("Copy to TickTick") { tickCopy = r }.buttonStyle(.borderless)
                        }
                        Button("Delete", role: .destructive) { deletion = r }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("delete-record-\(r.title)")
                    }
                }
                .padding(.vertical, 5)
                .confirmationDialog((deletion ?? r).appleDeletionTitle, isPresented: Binding(
                    get: { deletion?.id == r.id },
                    set: { if !$0 && deletion?.id == r.id { deletion = nil } }
                ), titleVisibility: .visible, presenting: deletion) { selected in
                    Button("Delete", role: .destructive) {
                        guard store.canEditCurrent(selected) else {
                            store.notice = "The record changed. Review it again before deleting."
                            return
                        }
                        if store.edit(selected.confirmedDeletion) { deletion = nil }
                    }.accessibilityIdentifier("confirm-delete-record-\(selected.title)")
                }
            }
        }
        .sheet(item: $tickCopy) { TickPublishView(store: store, record: $0) }
        .sheet(item: $generationDetails) { GenerationDetailsView(store: store, overview: $0) }
        .searchable(text: $search)
        .toolbar {
            if ["task", "project", "source"].contains(kind) { Button("Add", systemImage: "plus") { edit(Record(kind: kind, title: "")) } }
            if kind == "overview" { Button("Generate", systemImage: "sparkles") { Task { await store.generate(deep: false) } }.disabled(store.generating) }
        }
    }
}
