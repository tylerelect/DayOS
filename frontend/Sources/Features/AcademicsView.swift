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
            Button(task.done ? "Reopen" : "Complete", systemImage: task.done ? "checkmark.circle.fill" : "circle") { _ = store.toggleReminderCompletion(task) }.labelStyle(.iconOnly).buttonStyle(.borderless)
            VStack(alignment: .leading) {
                Text(task.title).strikethrough(task.done)
                Text([task.due.isEmpty ? nil : "Due " + PlannerDates.display(task.due), task.priorityLabel, task.estimatedMinutes.map { "\($0) min" }, PlannerDates.instant(task.start)?.formatted()].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !task.done {
                Button("Postpone") { store.reminderSnoozeID = task.id }.buttonStyle(.borderless)
                Button("Reschedule work") { store.postponeID = task.id }.buttonStyle(.borderless)
            }
            Button("Edit", systemImage: "pencil") { edit(task) }.labelStyle(.iconOnly).buttonStyle(.borderless)
        }
    }
}

struct ReminderSnoozeView: View {
    let store: AppStore
    let record: Record
    var body: some View { PostponeView(store: store, record: record, reminderFirst: true) }
}

private enum PostponeMode: String, CaseIterable {
    case reminder = "Remind me later", move = "Reschedule work", extend = "Extend current session"
}

private struct PostponeTimeDraft {
    var relative = true
    var amount = "1"
    var unit = "Hours"
    var anchor: Date
    var absolute: Date
    var selected: Date? {
        relative ? Int(amount).flatMap { PlannerDates.postponedDate(anchor: anchor, amount: $0, unit: unit) } : absolute
    }
    init(anchor: Date, absolute: Date? = nil) {
        self.anchor = anchor; self.absolute = absolute ?? anchor.addingTimeInterval(3600)
        if absolute != nil { relative = false }
    }
}

private struct PostponeTimeFields: View {
    @Binding var draft: PostponeTimeDraft
    let extending: Bool
    var body: some View {
        Picker("Time selection", selection: $draft.relative) {
            Text(extending ? "Add" : "In").tag(true)
            Text(extending ? "New end" : "At").tag(false)
        }.pickerStyle(.segmented)
        if draft.relative {
            TextField("Amount", text: $draft.amount)
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .accessibilityIdentifier("postpone-amount")
                .onChange(of: draft.amount) { _, _ in if !extending { draft.anchor = Date() } }
            Picker("Unit", selection: $draft.unit) {
                ForEach(["Minutes", "Hours", "Days"], id: \.self) { Text($0) }
            }.onChange(of: draft.unit) { _, _ in if !extending { draft.anchor = Date() } }
            Text("From: \(draft.anchor.formatted())").font(.caption).foregroundStyle(.secondary)
            Menu("Quick choices") {
                ForEach([15, 30], id: \.self) { n in Button("\(n) minutes") { quick(n, "Minutes") } }
                ForEach([1, 2, 4], id: \.self) { n in Button("\(n) hours") { quick(n, "Hours") } }
                Button(extending ? "Add 1 day" : "Tomorrow · 9 AM") {
                    if extending { quick(1, "Days") }
                    else if let next = Calendar.current.date(byAdding: .day, value: 1, to: Date()), let morning = Calendar.current.date(bySettingHour: 9, minute: 0, second: 0, of: next) { draft.absolute = morning; draft.relative = false }
                }
                Button("3 days") { quick(3, "Days") }
            }
        } else {
            DatePicker(extending ? "New end" : "Date and time", selection: $draft.absolute)
        }
        if let selected = draft.selected { Text("Selected: \(selected.formatted(date: .abbreviated, time: .shortened))") }
        else { Text("Enter a positive whole number, up to 365 days.").foregroundStyle(.red) }
    }
    private func quick(_ amount: Int, _ unit: String) {
        if !extending { draft.anchor = Date() }
        draft.amount = String(amount); draft.unit = unit; draft.relative = true
    }
}

struct PostponeView: View {
    let store: AppStore
    let record: Record
    @Environment(\.dismiss) private var dismiss
    @State private var showConversion = false
    @State private var confirmDelete = false
    @State private var confirmOverlap = false
    @State private var confirmed: [Record] = []
    @State private var confirmedInterval: DateInterval?
    @State private var actionError: String?
    @State private var workspaceVersion: UUID
    @State private var mode: PostponeMode
    @State private var reminder: PostponeTimeDraft
    @State private var move: PostponeTimeDraft
    @State private var extensionTime: PostponeTimeDraft
    @State private var clearSnooze = false
    @State private var reference = Date()
    init(store: AppStore, record: Record, reminderFirst: Bool = false) {
        self.store = store; self.record = record
        let now = Date(), interval = PlannerDates.scheduledInterval(record)
        _workspaceVersion = State(initialValue: store.workspaceVersion)
        _mode = State(initialValue: reminderFirst ? .reminder : .move)
        _reminder = State(initialValue: .init(anchor: now, absolute: record.reminderSnoozedUntil.flatMap(PlannerDates.instant).flatMap { $0 > now ? $0 : nil }))
        _move = State(initialValue: .init(anchor: now, absolute: interval.flatMap { $0.start > now ? $0.start : nil }))
        _extensionTime = State(initialValue: .init(anchor: interval?.end ?? now))
    }
    private var interval: DateInterval? { PlannerDates.scheduledInterval(record) }
    private var canExtend: Bool {
        guard !PlannerDates.isAllDay(record), !record.done, let interval, !record.end.isEmpty else { return false }
        return interval.start <= reference && reference < interval.end && store.canEditCurrent(record)
    }
    private var proposed: DateInterval? {
        if mode == .extend {
            guard let interval, let end = extensionTime.selected, end > interval.end else { return nil }
            return DateInterval(start: interval.start, end: end)
        }
        guard mode == .move, let selected = move.selected else { return nil }
        if PlannerDates.isAllDay(record), let interval {
            let calendar = Calendar.current, start = calendar.startOfDay(for: selected)
            let days = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
            guard days > 0, let end = calendar.date(byAdding: .day, value: days, to: start) else { return nil }
            return DateInterval(start: start, end: end)
        }
        let estimate = record.estimatedMinutes ?? 60
        let duration = interval?.duration ?? Double((1...525600).contains(estimate) ? estimate : 60) * 60
        return DateInterval(start: selected, duration: duration)
    }
    private var conflicts: [Record] {
        guard let proposed else { return [] }
        return PlannerDates.overlaps(store.records, excluding: record.id, start: proposed.start, end: proposed.end)
    }
    private var valid: Bool {
        if mode == .reminder { return clearSnooze || (reminder.selected.map { $0 > reference } ?? false) }
        guard let proposed else { return false }
        if mode == .extend { return canExtend && record.source != ProjectStudyScheduler.source }
        return PlannerDates.isAllDay(record) ? proposed.start >= Calendar.current.startOfDay(for: reference) : proposed.start > reference
    }
    private func apply(_ change: (inout Record) -> Void) {
        guard workspaceVersion == store.workspaceVersion, store.canEditCurrent(record), record.kind == "event" || store.canActOnReminder(record) else {
            actionError = "Item changed or needs review. Close and reopen it before making changes."; return
        }
        var updated = record; change(&updated)
        do { try store.persistEdit(updated); dismiss(); Task { await store.refreshTaskNotifications(force: true) } }
        catch { actionError = "Could not save: \(error.localizedDescription)" }
    }
    private func save(approved: Bool = false) {
        reference = Date()
        guard valid else { actionError = "Choose a valid future time or an active session."; return }
        if mode == .reminder { apply { $0.reminderSnoozedUntil = clearSnooze ? "" : reminder.selected?.ISO8601Format() }; return }
        guard let proposed else { return }
        if record.source == ProjectStudyScheduler.source {
            var calendar = Calendar.current
            if let zone = record.studyTimeZone.flatMap(TimeZone.init(identifier:)) { calendar.timeZone = zone }
            guard conflicts.isEmpty, mode != .extend, PlannerDates.dayKey(proposed.start, calendar: calendar) == record.due else { actionError = "Approved study bookings must stay conflict-free and on their approved day. Regenerate the study schedule instead."; return }
        }
        if approved && (confirmed != conflicts || confirmedInterval != proposed) {
            actionError = "Availability changed. Review the current overlap list and save again."; return
        }
        if !approved && !conflicts.isEmpty { confirmed = conflicts; confirmedInterval = proposed; confirmOverlap = true; return }
        apply {
            $0.start = PlannerDates.isAllDay(record) ? PlannerDates.dayKey(proposed.start) : proposed.start.ISO8601Format()
            $0.end = PlannerDates.isAllDay(record) ? PlannerDates.dayKey(proposed.end) : proposed.end.ISO8601Format()
        }
    }
    var body: some View {
        NavigationStack {
            Form {
                Text(record.title).font(.headline)
                Picker("Action", selection: $mode) {
                    if record.kind == "task" { Text(PostponeMode.reminder.rawValue).tag(PostponeMode.reminder) }
                    Text(record.kind == "event" ? "Move event" : PostponeMode.move.rawValue).tag(PostponeMode.move)
                    if (canExtend && record.source != ProjectStudyScheduler.source) || mode == .extend { Text(PostponeMode.extend.rawValue).tag(PostponeMode.extend) }
                }.accessibilityIdentifier("postpone-mode")
                if mode == .reminder {
                    PostponeTimeFields(draft: $reminder, extending: false).disabled(clearSnooze)
                    Toggle("Clear snooze", isOn: $clearSnooze)
                    if clearSnooze {
                        let cleared = { var r = record; r.reminderSnoozedUntil = ""; return r }()
                        Text("Normal reminder: \(PlannerDates.followUp(cleared)?.formatted() ?? "Not scheduled")")
                    }
                    Text("Only the reminder changes. Scheduled work and deadline stay unchanged.").foregroundStyle(.secondary)
                    if let interval { Text("Work: \(interval.start.formatted()) – \(interval.end.formatted())") }
                    if let issue = record.appleAlarmIssue, !issue.isEmpty { Text(issue).foregroundStyle(.orange) }
                    if record.hasLinkedAppleItem { Text("Supported saved Apple alarms sync on the authorized writer. Temporary Apple snoozes may not sync; separate alerts are possible.").font(.caption) }
                } else {
                    if mode == .extend { PostponeTimeFields(draft: $extensionTime, extending: true); if !canExtend { Text("The active session has ended. Choose Reschedule.").foregroundStyle(.red) } }
                    else { PostponeTimeFields(draft: $move, extending: false) }
                    if let proposed {
                        Text("Proposed: \(proposed.start.formatted()) – \(proposed.end.formatted())")
                        Text("Duration: \(Int(proposed.duration / 60)) minutes" + (interval == nil ? " (estimated new work block)" : ""))
                        if let due = PlannerDates.calendarInstant(record.due), let cutoff = Calendar.current.date(byAdding: .day, value: 1, to: due), proposed.end > cutoff { Text("Work ends after the deadline.").foregroundStyle(.orange) }
                        if conflicts.isEmpty { Text("No overlaps") }
                        else {
                            DisclosureGroup("Overlaps · \(conflicts.count)") {
                                ForEach(conflicts) { other in
                                    if let busy = PlannerDates.scheduledInterval(other) {
                                        VStack(alignment: .leading) {
                                            Text(other.title).font(.headline)
                                            Text("\(other.kind) · \(other.profile ?? "Unassigned") · \(other.source) · \(other.id.prefix(8))").font(.caption)
                                            Text("\(busy.start.formatted()) – \(busy.end.formatted())")
                                            Text("Intersection: \(max(busy.start, proposed.start).formatted()) – \(min(busy.end, proposed.end).formatted())").font(.caption)
                                            if mode == .extend, let interval { Text(busy.start < interval.end && busy.end > interval.start ? "Existing overlap" : "Introduced by extension").font(.caption) }
                                        }
                                    }
                                }
                            }.foregroundStyle(.orange)
                        }
                    }
                }
                if !record.due.isEmpty { Text("Deadline unchanged: " + PlannerDates.display(record.due)) }
                Button(record.kind == "task" ? "Convert to Calendar event…" : "Convert to reminder…") { showConversion = true }
                    .disabled(!store.canEditCurrent(record))
                if record.kind == "task" {
                    Section {
                        Button("Mark complete", systemImage: "checkmark.circle") { apply { $0.done = true; $0.reminderSnoozedUntil = "" } }.tint(.green).accessibilityIdentifier("postpone-complete")
                        Button("Delete task", systemImage: "trash", role: .destructive) { confirmDelete = true }.accessibilityIdentifier("postpone-delete")
                    }
                }
                if let actionError { Text(actionError).foregroundStyle(.red) }
            }.navigationTitle(record.kind == "event" ? "Move" : "Postpone").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!valid) }
            }
        }.confirmationDialog("Save overlapping work?", isPresented: $confirmOverlap, titleVisibility: .visible) {
            Button("Save anyway") { save(approved: true) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Review the \(confirmed.count) listed commitments. Availability is checked again before saving.") }
        .confirmationDialog(record.appleDeletionTitle, isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete task", role: .destructive) { apply { $0 = $0.confirmedDeletion } }.accessibilityIdentifier("postpone-confirm-delete")
            Button("Cancel", role: .cancel) {}
        } message: { Text(record.hasLinkedAppleItem ? "The linked item is removed when an authorized Apple device syncs." : record.title + " will move to Recently Deleted.") }
        .sheet(isPresented: $showConversion) { RecordConversionView(store: store, original: record) { dismiss() } }
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(15)); reference = Date() } }
        #if os(macOS)
        .frame(minWidth: 350, minHeight: 450)
        #endif
    }
}

/// Review a type change separately from editing or publication. Protected records may
/// only be copied to a new, unlinked manual record; they are never retired implicitly.
struct RecordConversionView: View {
    let store: AppStore
    let original: Record
    let onSaved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var workspace: UUID
    @State private var start: Date
    @State private var end: Date
    @State private var allDay = false
    @State private var scheduled: Bool
    @State private var hasDue = false
    @State private var due = Date()
    @State private var copy = false
    @State private var acceptedLoss = false
    @State private var warning: String?
    init(store: AppStore, original: Record, onSaved: @escaping () -> Void) {
        self.store = store; self.original = original; self.onSaved = onSaved
        _workspace = State(initialValue: store.workspaceVersion)
        let interval = PlannerDates.scheduledInterval(original), allDayOriginal = PlannerDates.isAllDay(original)
        let a = interval?.start ?? Date().addingTimeInterval(3600)
        _start = State(initialValue: a)
        let estimate = original.estimatedMinutes ?? 60
        _end = State(initialValue: interval?.end ?? a.addingTimeInterval(Double((1...525600).contains(estimate) ? estimate : 60) * 60))
        _scheduled = State(initialValue: original.kind == "task" || (interval != nil && !allDayOriginal))
        _copy = State(initialValue: !original.canConvertInPlace || original.revision <= 0 || store.allWorkspaceRecords.contains { $0.parent == original.id })
    }
    private var targetEvent: Bool { original.kind == "task" }
    private var eligible: Bool { original.canConvertInPlace && original.revision > 0 && !store.pendingRecordIDs.contains(original.id) && !store.allWorkspaceRecords.contains { $0.parent == original.id } }
    private var a: Date { allDay && targetEvent ? Calendar.current.startOfDay(for: start) : start }
    private var b: Date { allDay && targetEvent ? Calendar.current.startOfDay(for: end) : end }
    private var conflicts: [PlannerDates.OverlapDetail] { targetEvent || scheduled ? PlannerDates.overlapDetails(store.records, excluding: copy || !eligible ? "" : original.id, start: a, end: b) : [] }
    var body: some View {
        NavigationStack {
            Form {
                Text(original.title).font(.headline)
                Text("\(original.kind.capitalized) → \(targetEvent ? "Calendar event" : "Reminder/task")")
                if !original.body.isEmpty { Text(original.body) }
                Text("Profile: \(original.profile ?? "Unassigned")")
                if let project = store.records.first(where: { $0.id == original.project }) { Text("Linked \(project.kind): \(project.title) (retained)") }
                if eligible { Toggle("Create a separate unlinked record instead", isOn: $copy) }
                else { Text("In-place conversion is unavailable for linked, generated, recurring, completed, child, or unsynced records. A new unlinked record keeps the original intact.") }
                if targetEvent {
                    Toggle("All day", isOn: $allDay)
                    Text("Task deadline, estimate, priority and reminder alarm do not transfer to an event. No Apple publication is enabled.")
                } else {
                    Toggle("Schedule work", isOn: $scheduled)
                    if PlannerDates.isAllDay(original) { Text("All-day event: select an explicit work interval or a date-only deadline. No midnight work block is created automatically.") }
                    Toggle("Set deadline", isOn: $hasDue)
                    if hasDue { DatePicker("Deadline", selection: $due, displayedComponents: .date) }
                    Text("The new reminder has no snooze or automatic Apple publication. The timed duration supplies an estimated workload if scheduled.")
                }
                if targetEvent || scheduled {
                    DatePicker("Start", selection: $start, displayedComponents: targetEvent && allDay ? .date : [.date, .hourAndMinute])
                    DatePicker(targetEvent && allDay ? "Exclusive end" : "End", selection: $end, displayedComponents: targetEvent && allDay ? .date : [.date, .hourAndMinute])
                    OverlapDetailList(details: conflicts)
                }
                Toggle("I reviewed the type, field changes and any overlaps", isOn: $acceptedLoss)
                if let warning { Text(warning).foregroundStyle(.red) }
            }.navigationTitle("Convert item").toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(!acceptedLoss || ((targetEvent || scheduled) && b <= a)) }
            }
            .onChange(of: start) { _, _ in acceptedLoss = false }
            .onChange(of: end) { _, _ in acceptedLoss = false }
            .onChange(of: allDay) { _, _ in acceptedLoss = false }
            .onChange(of: scheduled) { _, _ in acceptedLoss = false }
            .onChange(of: copy) { _, _ in acceptedLoss = false }
            .onChange(of: conflicts) { _, _ in acceptedLoss = false }
        }
        #if os(macOS)
        .frame(minWidth: 360, minHeight: 420)
        #endif
    }
    private func save() {
        guard workspace == store.workspaceVersion, store.canEditCurrent(original), !store.pendingRecordIDs.contains(original.id), acceptedLoss else { warning = "The saved item or workspace changed. Reopen it to review."; return }
        guard copy || eligible else { warning = "Eligibility changed. Review again or choose a separate record."; return }
        let inPlace = eligible && !copy, hasRange = targetEvent || scheduled
        guard !hasRange || b > a else { return }
        let estimate = hasRange && !targetEvent ? max(1, Int((b.timeIntervalSince(a)/60).rounded(.up))) : nil
        guard (estimate ?? 0) <= 525600 else { warning = "Work duration exceeds the supported estimate."; return }
        let next = original.convertedDraft(inPlace: inPlace, start: hasRange ? (targetEvent && allDay ? PlannerDates.dayKey(a) : a.ISO8601Format()) : "", end: hasRange ? (targetEvent && allDay ? PlannerDates.dayKey(b) : b.ISO8601Format()) : "", allDay: allDay, due: hasDue ? PlannerDates.dayKey(due) : "", estimate: estimate)
        do { try store.persistEdit(next); dismiss(); onSaved() }
        catch { warning = error.localizedDescription }
    }
}

/// Individual overlap review rows shared by the editor and conversion sheet.
struct OverlapDetailList: View {
    let details: [PlannerDates.OverlapDetail]
    var body: some View {
        if details.isEmpty { Text("No overlaps") }
        else {
            DisclosureGroup("Overlaps · \(details.count)") {
                ForEach(details) { detail in
                    VStack(alignment: .leading) {
                        Text(detail.record.title).font(.headline)
                        Text("\(detail.record.kind) · \(detail.record.profile ?? "Unassigned") · \(detail.record.source) · \(detail.shortID)").font(.caption)
                        Text("Intersection: \(detail.start.formatted()) – \(detail.end.formatted())" + (detail.allDay ? " · all day" : "")).font(.caption)
                    }
                }
            }.foregroundStyle(.orange)
        }
    }
}
