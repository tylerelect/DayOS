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
    @State private var pendingDeletion: Record?
    @State private var hasDue = false
    @State private var date = Date()
    @State private var scheduled = false
    @State private var allDay = false
    @State private var futureAppleEvents = false
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var estimate = 60
    private var overlaps: [Record] { scheduled ? PlannerDates.overlaps(store.records, excluding: draft.id, start: start, end: end) : [] }
    private var validEventRange: Bool {
        if draft.kind != "event" { return true }
        return allDay ? Calendar.current.startOfDay(for: end) > Calendar.current.startOfDay(for: start) : end > start
    }
    private func projectLabel(_ p: Record) -> String {
        let duplicates = store.records.filter { ["project", "subject"].contains($0.kind) && $0.title == p.title }
        guard duplicates.count > 1 else { return p.title }
        let origin = p.source.isEmpty ? p.kind.capitalized : p.source
        return p.title + " · " + origin + (duplicates.filter { $0.source == p.source }.count > 1 ? " · " + String(p.id.suffix(6)) : "")
    }
    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                TextField("Details", text: $draft.body, axis: .vertical).lineLimit(4...12).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                if ["task", "source"].contains(draft.kind) {
                    Picker("Project", selection: $draft.project) {
                        Text("None").tag("")
                        ForEach(store.records.filter { ["project", "subject"].contains($0.kind) }.sorted { $0.title < $1.title }) { p in Text(projectLabel(p)).tag(p.id) }
                    }
                }
                Picker(draft.kind == "event" ? "Category" : "Profile", selection: Binding(get: { draft.profile ?? "" }, set: { draft.profile = $0.isEmpty ? nil : $0 })) {
                    Text("Unassigned").tag("")
                    ForEach(["School", "Work", "Personal"], id: \.self) { Text($0).tag($0) }
                }
                if draft.kind == "task" || draft.kind == "event" {
                    Toggle("Approve Apple copy", isOn: Binding(get: { draft.appleApproved == true }, set: { draft.appleApproved = $0 }))
                    Picker("Apple destination", selection: Binding(get: { draft.appleTarget ?? (draft.kind == "event" ? "calendar" : "reminders") }, set: { draft.appleTarget = $0 })) {
                        Text("Apple Calendar").tag("calendar")
                        Text("Apple Reminders").tag("reminders")
                    }.disabled(draft.appleLink != nil)
                    if draft.appleLink != nil { Text("An existing Apple copy is linked. Its destination cannot be changed here.").font(.caption).foregroundStyle(.secondary) }
                }
                if draft.kind == "event" {
                    if draft.appleBaseline != nil && !store.originalCalendarWrites {
                        Text("Turn on original Calendar sync in Settings to send changes to Apple Calendar.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Toggle("All day", isOn: $allDay).onChange(of: allDay) { _, value in
                        if value && Calendar.current.isDate(start, inSameDayAs: end) {
                            end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
                        }
                    }
                    DatePicker("Start", selection: $start, displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    DatePicker(allDay ? "End (exclusive)" : "End", selection: $end, displayedComponents: allDay ? .date : [.date, .hourAndMinute])
                    if allDay { Text("The end date is the first day not included.").font(.caption).foregroundStyle(.secondary) }

                    if draft.appleRecurringEvent == true && draft.appleBaseline != nil {
                        Picker("Apple Calendar scope", selection: $futureAppleEvents) {
                            Text("This occurrence").tag(false)
                            Text("This and future occurrences").tag(true)
                        }
                        if futureAppleEvents {
                            Text("An authorized Apple device will apply these changes to this occurrence and later occurrences in the original series, including dates beyond DayOS’s two-year import window.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if !validEventRange { Text("End must be after start.").foregroundStyle(.red) }
                }
                if draft.kind == "task" {
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $date, displayedComponents: .date) }
                    Toggle("Completed", isOn: $draft.done)
                    Picker("Priority", selection: Binding(get: { draft.priority ?? "none" }, set: { draft.priority = $0 })) {
                        Text("None").tag("none")
                        Text("Low").tag("low")
                        Text("Medium").tag("medium")
                        Text("High").tag("high")
                    }
                    Stepper("Estimated work: \(estimate) min", value: $estimate, in: 5...10080, step: 5)
                    Toggle("Schedule work", isOn: $scheduled)
                    if scheduled {
                        DatePicker("Start", selection: $start)
                        DatePicker("End", selection: $end)
                        if end <= start { Text("End must be after start.").foregroundStyle(.red) }
                        if !overlaps.isEmpty { Text("Overlaps: " + overlaps.map(\.title).joined(separator: ", ")).foregroundStyle(.orange) }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if onSave == nil, let current = store.records.first(where: { $0.id == draft.id }),
                   ["task", "event"].contains(current.kind) {
                    let presented = pendingDeletion ?? current
                    Button("Delete…", role: .destructive) { pendingDeletion = current }
                        .confirmationDialog(presented.appleDeletionTitle, isPresented: Binding(
                            get: { pendingDeletion != nil },
                            set: { if !$0 { pendingDeletion = nil } }
                        ), titleVisibility: .visible, presenting: pendingDeletion) { selected in
                            Button("Delete", role: .destructive) {
                                guard workspaceVersion == store.workspaceVersion, store.records.contains(selected) else {
                                    store.notice = "The item changed. Review it again before deleting."
                                    return
                                }
                                if store.edit(selected.confirmedDeletion) { dismiss() }
                            }
                        } message: { selected in
                            if selected.hasLinkedAppleItem { Text("The linked item is removed when an authorized Apple device syncs.") }
                        }
                }
            }
            .navigationTitle("\(draft.kind.capitalized)")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    if draft.kind == "task" { draft.due = hasDue ? date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) : "" }
                    if draft.kind == "task" {
                        draft.start = scheduled ? start.ISO8601Format() : ""
                        draft.end = scheduled ? end.ISO8601Format() : ""
                        draft.estimatedMinutes = estimate
                    }
                    if draft.kind == "event" {
                        draft.appleFutureEvents = futureAppleEvents ? true : nil
                        draft.allDay = allDay
                        draft.start = allDay ? PlannerDates.dayKey(start) : start.ISO8601Format()
                        draft.end = allDay ? PlannerDates.dayKey(end) : end.ISO8601Format()
                        if draft.source.hasPrefix("Calendar:") { draft.calendarOverride = true }
                    }
                    if onSave?(draft) ?? store.saveDraft(draft, workspaceVersion: workspaceVersion) {
                        if onSave == nil && draft.kind == "event" {
                            Task { await store.sync(); await store.refreshSources() }
                        }
                        dismiss()
                    }
                }.disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title.utf8.count > 1000 || draft.body.utf8.count > 200000 || (draft.kind == "task" && scheduled && end <= start) || !validEventRange) }
            }
            .onAppear {
                hasDue = !draft.due.isEmpty
                estimate = max(5, min(10080, draft.estimatedMinutes ?? 60))
                if let a = PlannerDates.calendarInstant(draft.start) { scheduled = true; start = a; end = PlannerDates.calendarInstant(draft.end) ?? a.addingTimeInterval(3600) }
                allDay = PlannerDates.isAllDay(draft)
                if let parsed = try? Date(draft.due, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) { date = parsed }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 360)
        #endif
    }
}


extension Record {
    var appleDeletionTitle: String {
        if appleRecurringReminder == true { return "Delete this entire Apple Reminders series?" }
        return hasLinkedAppleItem ? "Delete from DayOS and Apple?" : "Delete from DayOS?"
    }
}
