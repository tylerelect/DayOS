import SwiftUI
import DayCore

struct AcademicsView: View {
    let store: AppStore
    let edit: (Record) -> Void
    private var visibleRecords: [Record] { store.records.filter { store.profileIsVisible($0) } }
    var body: some View {
        List {
            Button("New subject", systemImage: "plus") { edit(Record(kind: "subject", title: "")) }
            ForEach(visibleRecords.filter { $0.kind == "subject" }.sorted { $0.title < $1.title }) { subject in
                let tasks = visibleRecords.filter { $0.kind == "task" && $0.project == subject.id && ($0.parent ?? "").isEmpty }
                Section {
                    ProgressView(value: tasks.isEmpty ? 0 : Double(tasks.filter(\.done).count) / Double(tasks.count))
                    ForEach(tasks) { task in
                        taskRow(task)
                        let sessions = visibleRecords.filter { $0.kind == "task" && $0.parent == task.id }
                        if !sessions.isEmpty {
                            let planned = sessions.reduce(0) { $0 + ($1.estimatedMinutes ?? 0) }
                            let completed = sessions.filter(\.done).reduce(0) { $0 + ($1.estimatedMinutes ?? 0) }
                            Text("Study sessions: \(completed) of \(planned) planned minutes confirmed").font(.caption).foregroundStyle(.secondary)
                        }
                        ForEach(sessions) { session in taskRow(session).padding(.leading, 18) }
                        Button("Plan study session", systemImage: "calendar.badge.plus") {
                            var session = Record(kind: "task", title: "Study: " + task.title, project: subject.id)
                            session.parent = task.id; session.estimatedMinutes = 60
                            session.start = Date().ISO8601Format(); session.end = Date().addingTimeInterval(3600).ISO8601Format()
                            edit(session)
                        }.font(.caption)
                    }
                    Button("New assignment or exam", systemImage: "plus") { edit(Record(kind: "task", title: "", project: subject.id)) }
                } header: { HStack { Text(subject.title); Spacer(); Button("Edit subject") { edit(subject) }.font(.caption) } }
            }
        }
    }
    private func taskRow(_ task: Record) -> some View {
        HStack {
            Button(task.done ? "Reopen" : "Complete", systemImage: task.done ? "checkmark.circle.fill" : "circle") { var r = task; r.done.toggle(); _ = store.edit(r) }.labelStyle(.iconOnly).buttonStyle(.borderless)
            VStack(alignment: .leading) {
                Text(task.title).strikethrough(task.done)
                Text([task.due.isEmpty ? nil : "Due " + PlannerDates.display(task.due), task.priorityLabel, task.estimatedMinutes.map { "\($0) min" }, PlannerDates.instant(task.start)?.formatted()].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !task.done { Button("Postpone") { store.postponeID = task.id }.buttonStyle(.borderless) }
            Button("Edit", systemImage: "pencil") { edit(task) }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

struct ReminderSnoozeView: View {
    let store: AppStore
    let record: Record
    @Environment(\.dismiss) private var dismiss
    @State private var actionError: String?
    @State private var workspaceVersion: UUID
    @State private var snoozeDate = Date().addingTimeInterval(3600)
    @State private var clearSnooze = false
    init(store: AppStore, record: Record) {
        self.store = store; self.record = record
        _workspaceVersion = State(initialValue: store.workspaceVersion)
    }
    private func snooze(until: Date?) {
        guard workspaceVersion == store.workspaceVersion, store.state.recoveryRequired != true,
              store.records.contains(record), !record.done, record.appleIssue == nil else {
            actionError = "Task changed or needs review. Close and reopen it before making changes."
            return
        }
        if let until, until <= Date() {
            actionError = "Choose a reminder time in the future."
            return
        }
        guard store.snoozeReminder(record, until: until) else {
            actionError = "Task changed or needs review. Close and reopen it before making changes."
            return
        }
        dismiss()
    }
    var body: some View {
        NavigationStack {
            Form {
                Text(record.title).font(.headline)
                if let until = record.reminderSnoozedUntil.flatMap(PlannerDates.instant) {
                    Text("Next reminder: \(until.formatted(date: .abbreviated, time: .shortened))").font(.caption).foregroundStyle(.secondary)
                }
                if record.appleLink != nil {
                    Label("Saved alarm times sync with the managed Apple copy when supported. Temporary Apple notification snoozes may not sync; unusual alarm setups use a DayOS alert.", systemImage: "bell.badge")
                        .font(.caption).foregroundStyle(.secondary)
                } else if record.appleBaseline != nil {
                    Label("This original Apple reminder is unchanged. Its alert may still fire at the original time.", systemImage: "exclamationmark.bell")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Button("15 minutes") { select(Date().addingTimeInterval(15 * 60)) }
                Button("30 minutes") { select(Date().addingTimeInterval(30 * 60)) }
                Button("1 hour") { select(Date().addingTimeInterval(3600)) }
                if let laterToday = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date()), laterToday > Date() {
                    Button("Later today · 6:00 PM") { select(laterToday) }
                }
                let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date().addingTimeInterval(86400)
                Button("Tomorrow · 9:00 AM") {
                    select(Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: tomorrow) ?? tomorrow)
                }
                DatePicker("Custom date and time", selection: $snoozeDate, in: Date()...)
                    .onChange(of: snoozeDate) { _, _ in clearSnooze = false }
                Text(clearSnooze ? "The snooze will be cleared." : "Next reminder: \(snoozeDate.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
                if record.reminderSnoozedUntil.map({ !$0.isEmpty }) == true {
                    Button("Clear snooze") { clearSnooze = true }
                }
                if let actionError { Text(actionError).foregroundStyle(.red).accessibilityLabel(actionError) }
            }
            .navigationTitle("Snooze reminder")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { snooze(until: clearSnooze ? nil : snoozeDate) }
                        .disabled(!clearSnooze && snoozeDate <= Date())
                }
            }
        }
        .onAppear {
            snoozeDate = record.reminderSnoozedUntil.flatMap(PlannerDates.instant).flatMap { $0 > Date() ? $0 : nil }
                ?? Calendar.current.date(byAdding: .hour, value: 1, to: Date()) ?? Date().addingTimeInterval(3600)
        }
        #if os(macOS)
        .frame(minWidth: 300, minHeight: 300)
        #endif
    }
    private func select(_ date: Date) { snoozeDate = date; clearSnooze = false }
}

struct PostponeView: View {
    let store: AppStore
    let record: Record
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var actionError: String?
    @State private var workspaceVersion: UUID
    init(store: AppStore, record: Record) { self.store = store; self.record = record; _workspaceVersion = State(initialValue: store.workspaceVersion) }
    @State private var extend = false
    @State private var minutes = 30
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    private var plannedStart: Date? { PlannerDates.instant(record.start) }
    private var plannedEnd: Date? {
        if let end = PlannerDates.instant(record.end) { return end }
        return plannedStart?.addingTimeInterval(Double(max(1, record.estimatedMinutes ?? 60)) * 60)
    }
    private var scheduleDuration: TimeInterval {
        if let start = plannedStart, let end = plannedEnd, end > start { return end.timeIntervalSince(start) }
        return Double(max(1, record.estimatedMinutes ?? 60)) * 60
    }
    private var proposedStart: Date { extend ? (PlannerDates.instant(record.start) ?? start) : start }
    private var proposedEnd: Date { extend ? (plannedEnd ?? Date()).addingTimeInterval(Double(minutes)*60) : end }
    private func move(to date: Date) {
        let duration = max(300, end.timeIntervalSince(start))
        start = date
        end = date.addingTimeInterval(duration)
    }
    private var canExtend: Bool {
        guard !record.done, !record.deleted, record.appleIssue == nil,
              store.records.contains(record), !store.blockedRecordIDs.contains(record.id),
              let start = plannedStart, let end = PlannerDates.instant(record.end) else { return false }
        return start <= Date() && Date() < end
    }
    private func apply(_ change: (inout Record) -> Void) {
        guard workspaceVersion == store.workspaceVersion, store.state.recoveryRequired != true,
              store.records.contains(record), !record.done, record.appleIssue == nil,
              !store.unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }) else {
            actionError = "Task changed or needs review. Close and reopen it before making changes."
            return
        }
        var updated = record
        change(&updated)
        do {
            try store.persistEdit(updated)
            dismiss()
            Task { await store.refreshTaskNotifications(force: true) }
        } catch { actionError = "Could not save: \(error.localizedDescription)" }
    }
    var body: some View {
        NavigationStack {
            Form {
                Text(record.title).font(.headline)
                if canExtend {
                    Picker("Postpone", selection: $extend) {
                        Text("Extend current session").tag(true)
                        Text("Reschedule").tag(false)
                    }
                }
                if extend { Stepper("Add \(minutes) minutes", value: $minutes, in: 5...1440, step: 5) }
                else {
                    Menu("Quick times") {
                        Button("In one hour") { move(to: Date().addingTimeInterval(3600)) }
                        Button("Tomorrow") {
                            if let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) { move(to: tomorrow) }
                        }
                    }
                    DatePicker("Start", selection: $start)
                    DatePicker("End", selection: $end)
                }
                Text(extend ? "New end: \(proposedEnd.formatted())" : "New time: \(proposedStart.formatted()) – \(proposedEnd.formatted())")
                let conflicts = PlannerDates.overlaps(store.records, excluding: record.id, start: proposedStart, end: proposedEnd)
                if !conflicts.isEmpty { Text("Overlaps: " + conflicts.map(\.title).joined(separator: ", ")).foregroundStyle(.orange) }
                if !record.due.isEmpty { Text("Deadline unchanged: " + PlannerDates.display(record.due)) }
                Section {
                    Button("Mark complete", systemImage: "checkmark.circle") { apply { $0.done = true } }
                        .accessibilityIdentifier("postpone-complete")
                    Button("Delete task", systemImage: "trash", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("postpone-delete")
                } footer: { Text("Deleting moves the task to Recently Deleted in DayOS.") }
                if let actionError { Text(actionError).foregroundStyle(.red).accessibilityLabel(actionError) }
            }.navigationTitle("Postpone task").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    let newStart = proposedStart.ISO8601Format(), newEnd = proposedEnd.ISO8601Format()
                    apply { $0.start = newStart; $0.end = newEnd }
                }.disabled(proposedEnd <= proposedStart) }
            }
        }.confirmationDialog(record.appleDeletionTitle, isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete task", role: .destructive) { apply { $0 = $0.confirmedDeletion } }
                .accessibilityIdentifier("postpone-confirm-delete")
            Button("Cancel", role: .cancel) {}
        } message: { Text(record.hasLinkedAppleItem ? "The linked item is removed when an authorized Apple device syncs." : record.title + " will move to Recently Deleted.") }
        .onAppear {
            start = max(Date(), plannedStart ?? Date())
            end = start.addingTimeInterval(scheduleDuration)
            extend = canExtend
        }
        #if os(macOS)
        .frame(minWidth: 300, minHeight: 350)
        #endif
    }
}
