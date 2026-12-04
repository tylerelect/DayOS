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

struct PostponeView: View {
    let store: AppStore
    let record: Record
    @Environment(\.dismiss) private var dismiss
    @State private var extend = false
    @State private var minutes = 30
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    private var proposedStart: Date { extend ? (PlannerDates.instant(record.start) ?? start) : start }
    private var proposedEnd: Date { extend ? max(Date(), PlannerDates.instant(record.end) ?? Date()).addingTimeInterval(Double(minutes)*60) : end }
    private func move(to date: Date) {
        let duration = max(300, end.timeIntervalSince(start))
        start = date
        end = date.addingTimeInterval(duration)
    }
    private var canExtend: Bool { PlannerDates.instant(record.start) != nil }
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
            }.navigationTitle("Postpone task").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") {
                    guard store.records.contains(record) else { store.notice = "Task changed. Reopen it to reschedule."; dismiss(); return }
                    var r = record; r.start = proposedStart.ISO8601Format(); r.end = proposedEnd.ISO8601Format()
                    if store.edit(r) { dismiss() }
                }.disabled(proposedEnd <= proposedStart) }
            }
        }.onAppear { extend = PlannerDates.instant(record.start) != nil; start = max(Date(), PlannerDates.instant(record.start) ?? Date()); end = start.addingTimeInterval(Double(record.estimatedMinutes ?? 60)*60) }
        #if os(macOS)
        .frame(minWidth: 300, minHeight: 350)
        #endif
    }
}
