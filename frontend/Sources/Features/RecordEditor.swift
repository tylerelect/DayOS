import SwiftUI
import UniformTypeIdentifiers
import EventKit
import DayCore

struct RecordEditor: View {
    let store: AppStore
    let onSave: ((Record) -> Bool)?
    private let original: Record
    @State private var draft: Record
    @State private var workspaceVersion: UUID
    /// `original` is the saved base for stale checks; it differs from `draft` only for calendar drags.
    init(store: AppStore, draft: Record, original: Record? = nil, onSave: ((Record) -> Bool)? = nil) {
        self.store = store
        self.onSave = onSave
        self.original = original ?? draft
        _draft = State(initialValue: draft)
        _workspaceVersion = State(initialValue: store.workspaceVersion)
    }
    @Environment(\.dismiss) private var dismiss
    @State private var pendingDeletion: Record?
    @State private var showConversion = false
    @State private var confirmOverlap = false
    @State private var confirmedOverlaps: [PlannerDates.OverlapDetail] = []
    @State private var hasDue = false
    @State private var date = Date()
    @State private var scheduled = false
    @State private var allDay = false
    @State private var futureAppleEvents = false
    @State private var start = Date()
    @State private var end = Date().addingTimeInterval(3600)
    @State private var estimate = 60
    @State private var remindOn = false
    @State private var remindAt = Date()
    /// Reminder time loaded at open; unchanged values are kept as saved.
    @State private var remindInitial: Date?
    @State private var plan = ProjectPlan()
    @State private var planText = ""
    @State private var studyHistoryText = ""
    @State private var hadPlan = false
    @State private var initialized = false
    @State private var courseText = ""
    @State private var courseImporting = false
    @State private var workloadImporting = false
    @State private var courseWorking = false
    @State private var courseStatus = ""
    @State private var showCourseImport = false
    @State private var confirmCourseReplacement = false
    @State private var pendingMerge: PendingCourseMerge?
    private func convertCourseText() {
        guard let result = ProjectPlan.sectionSummaries(courseText) else { courseStatus = "No valid section summaries, or conflicting rows. Review the recognized text."; return }
        var converted = plan; converted.items = result.items
        planText = converted.tsv
        courseStatus = "Prepared \(result.items.count) sections; \(result.skipped) incomplete headers skipped. Review all counts and durations before saving."
    }
    private func mergeCourseText() {
        guard let result = ProjectPlan.sectionSummaries(courseText), let current = ProjectPlan.parse(planText), let merged = ProjectPlan.mergeCourseSections(existing: current, incoming: result.items) else { courseStatus = "Could not merge. Review the current draft and recognized text."; return }
        pendingMerge = PendingCourseMerge(base: planText, merge: merged)
        courseStatus = "Incomplete headers skipped: \(result.skipped). Review the merge before applying."
    }
    /// Applies a reviewed merge only if neither the workspace nor the draft rows changed since review.
    private func applyPendingMerge() {
        guard let pending = pendingMerge else { return }
        pendingMerge = nil
        guard store.workspaceVersion == workspaceVersion, planText == pending.base else { courseStatus = "Workspace or workload draft changed. Merge again to review."; return }
        var converted = plan; converted.items = pending.merge.items; planText = converted.tsv
        let m = pending.merge
        courseStatus = "Applied: added \(m.added), updated \(m.updated), retained \(m.retained), conflicts kept unchanged \(m.conflicts). Review before saving."
    }
    private var parsedPlan: ProjectPlan? {
        guard let items = ProjectPlan.parse(planText) else { return nil }
        guard let history = ProjectPlan.parseHistory(studyHistoryText) else { return nil }
        var result = plan; result.items = items; result.history = history; result.rowSchema = 1
        return result.valid ? result : nil
    }
    private var overlaps: [PlannerDates.OverlapDetail] { (draft.kind == "task" && scheduled || draft.kind == "event") ? PlannerDates.overlapDetails(store.records, excluding: draft.id, start: allDay ? Calendar.current.startOfDay(for: start) : start, end: allDay ? Calendar.current.startOfDay(for: end) : end) : [] }
    private var validEventRange: Bool {
        if draft.kind != "event" { return true }
        return allDay ? Calendar.current.startOfDay(for: end) > Calendar.current.startOfDay(for: start) : end > start
    }
    private var appleDestination: String { draft.appleTarget ?? (draft.kind == "event" ? "calendar" : "reminders") }
    private func canDefaultAppleCopy() -> Bool {
        guard onSave == nil, original.revision == 0, original.source == "Manual", original.title.isEmpty,
              (original.parent ?? "").isEmpty, (original.recurrence ?? "").isEmpty,
              original.appleLink == nil, original.appleBaseline == nil, original.appleIdentity == nil,
              original.appleApproved == nil, !store.records.contains(where: { $0.id == original.id }),
              ["task", "event"].contains(original.kind) else { return false }
        let entity: EKEntityType = appleDestination == "calendar" ? .event : .reminder
        let enabled = entity == .event ? store.calendarWritesEnabled : store.appleReminders.mode == .writer
        return enabled && EKEventStore.authorizationStatus(for: entity) == .fullAccess &&
            EKEventStore().calendars(for: entity).filter { $0.title == "DayOS" && $0.allowsContentModifications }.count == 1
    }
    private func projectLabel(_ p: Record) -> String {
        let duplicates = store.records.filter { ["project", "subject"].contains($0.kind) && $0.title == p.title }
        let category = p.kind == "subject" ? "Subject" : "Project"
        guard duplicates.count > 1 else { return p.title + " · " + category }
        let origin = p.source.isEmpty ? p.kind.capitalized : p.source
        return p.title + " · " + origin + (duplicates.filter { $0.source == p.source }.count > 1 ? " · " + String(p.id.suffix(6)) : "")
    }
    private func save(approved: Bool = false) {
        if onSave == nil, workspaceVersion == store.workspaceVersion {
            let current = store.allWorkspaceRecords.first { $0.id == original.id }
            if store.blockedRecordIDs.contains(original.id) || store.pendingPurges.contains(original.id) || current?.purged == true || (current != nil && current != original) || (original.revision > 0 && current == nil) {
                store.notice = "Item changed or needs review. Your draft remains open."; return
            }
        }
        let remindChanged = remindOn != (remindInitial != nil) || (remindOn && remindAt != remindInitial)
        // Saved at minute precision, matching the picker and Apple alarm comparison.
        let remindMinute = Calendar.current.dateInterval(of: .minute, for: remindAt)?.start ?? remindAt
        if draft.kind == "task" && remindOn && remindChanged && remindMinute <= Date() { store.notice = "Choose a future reminder time."; return }
        if validEventRange && (draft.kind == "event" || scheduled && end > start) {
            let current = overlaps
            // Intentional overlaps need explicit confirmation of the exact current list.
            if approved && confirmedOverlaps != current { store.notice = "Availability changed. Review the current overlap list and save again."; return }
            if !approved && !current.isEmpty { confirmedOverlaps = current; confirmOverlap = true; return }
        }
        draft.title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if draft.kind == "task" || draft.kind == "project" { draft.due = hasDue ? date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) : "" }
        if draft.kind == "project" {
            if workspaceVersion == store.workspaceVersion && onSave == nil && (original.revision > 0 || store.records.contains(where: { $0.id == original.id })) && !store.records.contains(original) {
                store.notice = "Project changed. Close and reopen the editor to review the latest plan."
                return
            }
            guard let updated = parsedPlan else { return }
            draft.projectPlan = hadPlan || updated.enabled || !updated.items.isEmpty ? updated : nil
        }
        if draft.kind == "task" {
            draft.start = scheduled ? start.ISO8601Format() : ""
            draft.end = scheduled ? end.ISO8601Format() : ""
            draft.estimatedMinutes = estimate
            // Only the reminder field changes; deadline and scheduled work are written above as usual.
            if remindChanged { draft.reminderSnoozedUntil = remindOn ? remindMinute.ISO8601Format() : "" }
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
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                if !["task", "event", "project"].contains(draft.kind) {
                    TextField("Details", text: $draft.body, axis: .vertical).lineLimit(2...6).disabled(draft.kind == "source" && draft.source != "Manual" && onSave == nil)
                }
                if draft.kind == "event", let association = store.records.first(where: { $0.id == draft.project }) { Text("Linked: " + projectLabel(association)).font(.caption) }
                if ["task", "source"].contains(draft.kind) {
                    Picker("Project / subject", selection: $draft.project) {
                        Text("None").tag("")
                        ForEach(store.records.filter { ["project", "subject"].contains($0.kind) }.sorted { $0.title < $1.title }) { p in Text(projectLabel(p)).tag(p.id) }
                    }
                }
                Picker(draft.kind == "event" ? "Category" : "Profile", selection: Binding(get: { draft.profile ?? "" }, set: { draft.profile = $0.isEmpty ? nil : $0 })) {
                    Text("Unassigned").tag("")
                    ForEach(["School", "Work", "Personal"], id: \.self) { Text($0).tag($0) }
                }
                if onSave == nil && ["task", "event"].contains(original.kind) && store.records.contains(original) {
                    Button(original.kind == "task" ? "Convert to Calendar event…" : "Convert to reminder…") { showConversion = true }
                    Text("Conversion uses the saved item; other unsaved changes in this editor are not included.").font(.caption).foregroundStyle(.secondary)
                }
                if ["task", "event"].contains(draft.kind) {
                    if draft.appleBaseline != nil && draft.appleLink == nil {
                        Text("Original Apple item · selected fields sync on the authorized writer.").font(.caption).foregroundStyle(.secondary)
                    } else {
                        Toggle(appleDestination == "calendar" ? "Publish copy to Apple Calendar" : "Publish copy to Apple Reminders", isOn: Binding(get: { draft.appleApproved == true }, set: { draft.appleApproved = $0 }))
                    }
                }
                if let issue = draft.appleAlarmIssue, !issue.isEmpty { Text(issue).font(.caption).foregroundStyle(.orange) }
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
                    OverlapDetailList(details: overlaps)
                }
                if draft.kind == "project" {
                    Toggle("Target date", isOn: $hasDue)
                    if hasDue { DatePicker("Finish by", selection: $date, displayedComponents: .date) }
                    Toggle("Track workload", isOn: $plan.enabled)
                    if store.records.contains(where: { $0.id == original.id }) { Toggle("Project completed", isOn: $draft.done) }
                    if plan.enabled {
                        DisclosureGroup("Workload settings and import") {
                            Stepper("Extra study: \(plan.extraMinutes) min", value: $plan.extraMinutes, in: 0...1440)
                            Toggle("Extra time per lesson (otherwise per section)", isOn: $plan.extraPerLesson)
                            Stepper("Playback: \(plan.speedPercent)%", value: $plan.speedPercent, in: 50...300, step: 25)
                            ForEach(Array(["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"].enumerated()), id: \.offset) { day in
                                Toggle(day.element, isOn: Binding(get: { plan.effectiveMask & (1 << day.offset) != 0 }, set: { _ in plan.toggleWeekday(day.offset) }))
                            }
                            Stepper("Daily capacity: \(plan.dailyCapacity ?? 0) min", value: Binding(get: { plan.dailyCapacity ?? 0 }, set: { plan.dailyCapacity = $0 }), in: 0...1440, step: 5)
                            Text("Zero capacity disables the finish forecast. Targets are recommendations, not calendar bookings.").font(.caption).foregroundStyle(.secondary)
                            Text("Workload import (tab-separated): Section, Title, Count, Completed, Minutes, optional Completed minutes, Work kind (course/independent), Study allowance (-1 inherited, 0 none). File imports merge; review manual changes before Save.").font(.caption)
                            Button("Import workload file") { workloadImporting = true }
                            if !courseStatus.isEmpty { Text(courseStatus).font(.caption).foregroundStyle(.secondary) }
                            TextEditor(text: $planText).font(.system(.caption, design: .monospaced)).frame(minHeight: 150).accessibilityLabel("Project workload TSV")
                            if let parsedPlan { Text("\(parsedPlan.items.count) workload rows") } else { Text("Invalid workload rows or limits.").foregroundStyle(.red) }
                            DisclosureGroup("Edit study history") {
                                Text("One row per day: date, actual minutes, credited workload minutes (tab-separated). This does not change lesson progress.").font(.caption)
                                TextEditor(text: $studyHistoryText).font(.system(.caption, design: .monospaced)).frame(minHeight: 100).accessibilityLabel("Study history TSV")
                                if ProjectPlan.parseHistory(studyHistoryText) == nil { Text("Invalid study history rows.").foregroundStyle(.red) }
                            }
                            DisclosureGroup("Import course screenshot / text", isExpanded: $showCourseImport) {
                                Button("Recognize screenshot on device") { courseImporting = true }.disabled(courseWorking)
                                TextEditor(text: $courseText).frame(minHeight: 100).accessibilityLabel("Recognized course text")
                                Button("Replace workload draft from text…") { if planText.isEmpty { convertCourseText() } else { confirmCourseReplacement = true } }.disabled(courseWorking || courseText.isEmpty)
                                Button("Merge sections into workload draft") { mergeCourseText() }.disabled(courseWorking || courseText.isEmpty)
                                Text("Recognizes section summaries only. Merge preserves exact lessons and existing progress; Replace starts a new draft. Review before Save.").font(.caption).foregroundStyle(.secondary)
                                if courseWorking { ProgressView() }
                            }
                        }
                    }
                }
                if draft.kind == "task" {
                    Toggle("Due date", isOn: $hasDue)
                    if hasDue { DatePicker("Due", selection: $date, displayedComponents: .date) }
                    if store.records.contains(where: { $0.id == original.id }) { Toggle("Completed", isOn: $draft.done) }
                }
                if ["task", "event", "project"].contains(draft.kind) {
                    DisclosureGroup("More") {
                        TextField("Notes", text: $draft.body, axis: .vertical).lineLimit(2...6)
                        if ["task", "event"].contains(draft.kind) && (draft.appleBaseline == nil || draft.appleLink != nil) {
                            Picker("Apple destination", selection: Binding(get: { appleDestination }, set: { target in
                                if target != appleDestination { draft.appleTarget = target; draft.appleApproved = false }
                            })) {
                                Text("Apple Calendar").tag("calendar")
                                Text("Apple Reminders").tag("reminders")
                            }.disabled(draft.appleLink != nil)
                            if draft.appleLink != nil { Text("An existing Apple copy is linked. Its destination cannot be changed here.").font(.caption).foregroundStyle(.secondary) }
                        }
                        if draft.kind == "task" {
                        Picker("Priority", selection: Binding(get: { draft.priority ?? "none" }, set: { draft.priority = $0 })) {
                            Text("None").tag("none")
                            Text("Low").tag("low")
                            Text("Medium").tag("medium")
                            Text("High").tag("high")
                        }
                        Toggle("Remind me at", isOn: $remindOn).onChange(of: remindOn) { _, on in if on && remindInitial == nil && remindAt <= Date() { remindAt = Date().addingTimeInterval(3600) } }
                        if remindOn {
                            DatePicker("Reminder time", selection: $remindAt, displayedComponents: [.date, .hourAndMinute])
                            if remindAt <= Date() && remindAt != remindInitial { Text("Choose a future reminder time.").foregroundStyle(.red) }
                        }
                        Text("DayOS asks at this time. Deadline and scheduled work stay unchanged.").font(.caption).foregroundStyle(.secondary)
                        Stepper("Estimated work: \(estimate) min", value: $estimate, in: 5...10080, step: 5)
                        Toggle("Schedule work", isOn: $scheduled).onChange(of: scheduled) { _, on in
                            // New schedule starts with the 30-minute default; a saved range keeps its own length.
                            if on && draft.start.isEmpty { end = start.addingTimeInterval(30 * 60) }
                        }
                        if scheduled {
                            DatePicker("Start", selection: Binding(get: { start }, set: { end = PlannerDates.endAfterMovingStart(oldStart: start, oldEnd: end, newStart: $0); start = $0 }))
                            DatePicker("End", selection: $end)
                            if end <= start { Text("End must be after start.").foregroundStyle(.red) }
                            OverlapDetailList(details: overlaps)
                        }
                        }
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
                                guard workspaceVersion == store.workspaceVersion, store.state.recoveryRequired != true, store.canEditCurrent(selected) else {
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
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draft.title.utf8.count > 1000 || draft.body.utf8.count > 200000 || (draft.kind == "task" && scheduled && end <= start) || !validEventRange || (draft.kind == "project" && parsedPlan == nil)) }
            }
            .confirmationDialog("Save overlapping work?", isPresented: $confirmOverlap, titleVisibility: .visible) {
                Button("Save anyway") { save(approved: true) }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Review the \(confirmedOverlaps.count) listed commitments. Availability is checked again before saving.") }
            .sheet(isPresented: $showConversion) { RecordConversionView(store: store, original: original) { dismiss() } }
            .sheet(item: $pendingMerge) { pending in
                CourseMergeReview(merge: pending.merge, accept: applyPendingMerge, keep: { pendingMerge = nil; courseStatus = "Kept existing workload rows. Nothing was merged." }, cancel: { pendingMerge = nil; courseStatus = "" })
            }
            .confirmationDialog("Replace all workload rows?", isPresented: $confirmCourseReplacement, titleVisibility: .visible) {
                Button("Replace workload draft", role: .destructive) { convertCourseText() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Existing course progress, independent rows and overrides in this draft would be replaced. Use Merge to retain them.") }
            .fileImporter(isPresented: $courseImporting, allowedContentTypes: [.image]) { result in
                Task {
                    courseWorking = true; defer { courseWorking = false }
                    do {
                        let url = try result.get(); let scoped = url.startAccessingSecurityScopedResource(); defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 25_000_000 else { throw AppError(message: "Choose an image under 25 MB.") }
                        let text = try await Capture.recognize(Data(contentsOf: url))
                        guard store.workspaceVersion == workspaceVersion else { throw AppError(message: "Workspace changed. Reopen the project.") }
                        courseText = text; courseStatus = "Review recognized text, then convert it to workload rows."
                    } catch { courseStatus = error.localizedDescription }
                }
            }
            .fileImporter(isPresented: $workloadImporting, allowedContentTypes: [.plainText, .tabSeparatedText]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    guard store.workspaceVersion == workspaceVersion else { throw AppError(message: "Workspace changed. Reopen the project.") }
                    guard let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= 600_000,
                          let contents = String(data: try Data(contentsOf: url), encoding: .utf8),
                          ProjectPlan.parse(contents) != nil else {
                        throw AppError(message: "Choose a valid UTF-8 workload file under 600 KB.")
                    }
                    guard let current = ProjectPlan.parse(planText), let incoming = ProjectPlan.parse(contents),
                          let merged = ProjectPlan.mergeCourseSections(existing: current, incoming: incoming) else { throw AppError(message: "Could not merge workload. Review the current draft.") }
                    pendingMerge = PendingCourseMerge(base: planText, merge: merged)
                    courseStatus = "Review the imported workload before applying."
                } catch { courseStatus = error.localizedDescription }
            }
            .onAppear {
                guard !initialized else { return }; initialized = true
                if canDefaultAppleCopy() { draft.appleApproved = true }
                if draft.kind == "project" {
                    hadPlan = draft.projectPlan != nil
                    plan = draft.projectPlan ?? ProjectPlan()
                    studyHistoryText = plan.historyTSV
                    if !hadPlan { plan.enabled = false }
                    planText = plan.tsv
                }
                hasDue = !draft.due.isEmpty
                estimate = max(5, min(10080, draft.estimatedMinutes ?? 60))
                if draft.kind == "task", let saved = draft.reminderSnoozedUntil.flatMap(PlannerDates.instant), saved > Date() { remindOn = true; remindAt = saved; remindInitial = saved }
                if let a = PlannerDates.calendarInstant(draft.start) { scheduled = true; start = a; end = PlannerDates.calendarInstant(draft.end) ?? PlannerDates.scheduledInterval(draft)?.end ?? a.addingTimeInterval(3600) }
                allDay = PlannerDates.isAllDay(draft)
                if let parsed = try? Date(draft.due, strategy: Date.ISO8601FormatStyle(timeZone: .current).year().month().day().dateSeparator(.dash)) { date = parsed }
            }
        }
        #if os(macOS)
        .frame(minWidth: 320, minHeight: 360)
        #endif
    }
}

struct PendingCourseMerge: Identifiable {
    let id = UUID()
    /// Draft TSV the merge was computed from; applying is refused if it changed.
    let base: String
    let merge: ProjectCourseMerge
}

/// Side-by-side review of a workload merge. Nothing changes until Accept.
struct CourseMergeReview: View {
    let merge: ProjectCourseMerge
    let accept: () -> Void, keep: () -> Void, cancel: () -> Void
    private func summary(_ items: [ProjectWorkItem]) -> String {
        guard !items.isEmpty else { return "None" }
        let count = items.reduce(0) { $0 + $1.count }, done = items.reduce(0) { $0 + $1.completed }
        let minutes = items.reduce(0) { $0 + $1.minutes }, credit = items.reduce(0) { $0 + $1.creditedMinutes }
        return "\(items.count) rows · \(done)/\(count) items · \(minutes) min · \(Int(credit.rounded())) min credited"
    }
    var body: some View {
        NavigationStack {
            List {
                Text("Added \(merge.added) · updated \(merge.updated) · retained \(merge.retained) · conflicts \(merge.conflicts)")
                ForEach(Array(merge.rows.enumerated()), id: \.offset) { _, row in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(row.outcome.capitalized + " · " + (row.incoming.first.map { $0.section.isEmpty ? $0.title : $0.section } ?? row.key)).font(.headline)
                        Text("Existing: " + summary(row.existing)).font(.caption)
                        Text("Incoming: " + summary(row.incoming)).font(.caption)
                        if row.outcome == "conflict" { Text("Existing values are kept. Totals or progress disagree; edit this row manually if needed.").font(.caption).foregroundStyle(.orange) }
                    }.accessibilityElement(children: .combine)
                }
                Section { Button("Keep existing", action: keep) }
            }
            .navigationTitle("Review import")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: cancel) }
                ToolbarItem(placement: .confirmationAction) { Button("Accept reviewed incoming", action: accept) }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 420)
        #endif
    }
}

extension Record {
    var appleDeletionTitle: String {
        if appleRecurringReminder == true { return "Delete this entire Apple Reminders series?" }
        return hasLinkedAppleItem ? "Delete from DayOS and Apple?" : "Delete from DayOS?"
    }
}
