import SwiftUI
import DayCore

struct ProjectProgressSummary: View {
    let record: Record
    let records: [Record]
    var body: some View {
        if let plan = record.projectPlan, plan.enabled {
            let m = plan.metrics(deadline: record.due)
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: m.fraction) { Text("Workload progress") } currentValueLabel: { Text("\(m.percent)%").monospacedDigit() }
                Text(m.summary).font(.caption).foregroundStyle(.secondary)
                if m.count > 0 && m.remainingMinutes > 0 {
                    if let daily = m.dailyMinutes { Text("\(daily) min / study day · \(m.days) days left").font(.caption) }
                    else if !record.due.isEmpty { Text("No study days remain before deadline").font(.caption).foregroundStyle(.orange) }
                    if let forecast = m.forecast { Text("Estimated finish: \(forecast.formatted(date: .abbreviated, time: .omitted))").font(.caption) }
                    if let shortfall = m.shortfall { Text(shortfall > 0 ? "Capacity shortfall: " + ProjectMetrics.duration(shortfall) : "Within planned capacity").font(.caption).foregroundStyle(shortfall > 0 ? Color.orange : Color.secondary) }
                }
            }
        } else {
            let tasks = records.filter { !$0.deleted && $0.purged != true && $0.kind == "task" && $0.project == record.id && ($0.parent ?? "").isEmpty }
            if !tasks.isEmpty {
                let done = tasks.filter(\.done).count
                ProgressView(value: Double(done), total: Double(tasks.count)) { Text("\(done)/\(tasks.count) tasks") } currentValueLabel: { Text("\(Int((100 * Double(done)/Double(tasks.count)).rounded()))%") }
            }
        }
    }
}

/// Project detail, progress actions, study logging and explicitly approved scheduling.
struct ProjectDetailView: View {
    private static let milestoneSource = "DayOS milestone"
    let store: AppStore
    let id: String
    let edit: (Record) -> Void
    @State private var studyDate = Date()
    @State private var actual = 30
    @State private var earned = 30
    @State private var showSchedule = false
    @State private var startHour = 9
    @State private var endHour = 21
    @State private var reference = Date()
    @State private var workspace: UUID?
    @State private var pendingBatch: [ProjectStudySlot] = []
    @State private var showMilestoneEditor = false
    @State private var milestoneOriginal: Record?
    @State private var milestoneTitle = ""
    @State private var milestoneNotes = ""
    @State private var milestoneHasDate = false
    @State private var milestoneDate = Date()
    @State private var workloadTitle = ""
    @State private var workloadSection = ""
    @State private var workloadMinutes = "60"
    @State private var workloadMinuteDrafts: [String: String] = [:]
    var body: some View {
        List {
            if let record = store.records.first(where: { $0.id == id }) {
                Section {
                    if !record.body.isEmpty { Text(record.body) }
                    if !record.due.isEmpty { Text("Target: \(PlannerDates.display(record.due))") }
                    ProjectProgressSummary(record: record, records: store.records)
                    if let p = record.projectPlan, p.enabled {
                        let m = p.metrics(deadline: record.due)
                        Text("Total planned work: \(ProjectMetrics.duration(m.totalMinutes))").font(.caption)
                        Text("\(p.extraMinutes) extra min per \(p.extraPerLesson ? "item" : "section") · \(p.speedPercent)% playback · \(p.weekdayNames)").font(.caption).foregroundStyle(.secondary)
                    }
                    Button("Edit project / import workload") { edit(record) }
                }
                Section("Milestones") {
                    Text("Add your own project milestones. They are separate from course progress and have no estimated duration.")
                        .font(.caption).foregroundStyle(.secondary)
                    let milestones = store.records.filter { $0.project == id && $0.kind == "task" && $0.source == Self.milestoneSource && !$0.deleted && $0.purged != true }.sorted {
                        if $0.due.isEmpty != $1.due.isEmpty { return !$0.due.isEmpty }
                        return $0.due == $1.due ? $0.title.localizedStandardCompare($1.title) == .orderedAscending : $0.due < $1.due
                    }
                    if milestones.isEmpty { Text("No milestones yet. Add the checkpoints that matter to you.").foregroundStyle(.secondary) }
                    ForEach(milestones) { milestone in
                        HStack {
                            Button { editMilestone(milestone) } label: {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(milestone.title).strikethrough(milestone.done)
                                    if !milestone.due.isEmpty { Text("Target · \(PlannerDates.display(milestone.due))").font(.caption).foregroundStyle(.secondary) }
                                    if !milestone.body.isEmpty { Text(milestone.body).font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                                }.frame(maxWidth: .infinity, alignment: .leading)
                            }.buttonStyle(.plain)
                            Button(milestone.done ? "Reopen" : "Complete") { completeMilestone(milestone) }
                                .buttonStyle(.borderless)
                        }
                    }
                    Button("Add milestone", systemImage: "plus") { newMilestone() }
                        .accessibilityIdentifier("add-project-milestone")
                }
                if let plan = record.projectPlan, plan.enabled {
                    Section("Additional workload") {
                        Text("Add practical labs, exam preparation, review, or other work with your own time estimate. These rows count toward workload progress; avoid duplicating work already listed.")
                            .font(.caption).foregroundStyle(.secondary)
                        TextField("Work name", text: $workloadTitle)
                        TextField("Section (for example, Labs)", text: $workloadSection)
                        TextField("Estimated minutes", text: $workloadMinutes).keyboardType(.numberPad)
                        Button("Add workload item", systemImage: "plus") { addWorkloadItem(record) }
                    }
                    Section("Study history") {
                        Text(plan.studyHistory(deadline: record.due).summary).font(.caption)
                        DatePicker("Date", selection: $studyDate, in: ...Date(), displayedComponents: .date)
                        Stepper("Actual: \(actual) min", value: $actual, in: 1...1440)
                        Stepper("Workload credited: \(earned) min", value: $earned, in: 0...525600)
                        Button("Log study time") { log(record) }
                        Text("Log actual time and estimated work completed. Logging does not check off lessons. Correct past days in Edit project.").font(.caption).foregroundStyle(.secondary)
                        ForEach(Array((plan.history ?? []).sorted { $0.date > $1.date }.prefix(14)), id: \.date) { entry in
                            Text("\(entry.date) · \(entry.actual)m actual · \(entry.earned)m credited").font(.caption)
                        }
                    }
                    Section("Calendar study plan") {
                        DisclosureGroup("Find available study blocks", isExpanded: $showSchedule) {
                            Stepper("From \(startHour):00", value: $startHour, in: 0...23)
                            Stepper("Until \(endHour):00", value: $endHour, in: 1...24)
                            Button("Refresh availability") { reference = Date() }
                            Text("Next 14 days, all synced profiles. Check unsynced or recurring commitments before booking. Only selected DayOS tasks are created.").font(.caption).foregroundStyle(.secondary)
                            let slots = ProjectStudyScheduler.slots(project: record, records: store.records, now: reference, startHour: startHour, endHour: endHour)
                            if !slots.isEmpty {
                                Text("Proposed: \(ProjectMetrics.duration(Double(slots.reduce(0) { $0 + $1.minutes }))) in \(slots.count) blocks").font(.caption)
                                Button("Book all shown blocks…") { pendingBatch = slots }
                            }
                            if slots.isEmpty { Text("No additional blocks found. Check study days, deadline, capacity and time window.").font(.caption) }
                            ForEach(slots) { slot in
                                Button { pendingBatch = [slot] } label: {
                                    VStack(alignment: .leading) {
                                        Text(slot.start.formatted(date: .abbreviated, time: .shortened) + " – " + slot.end.formatted(date: .omitted, time: .shortened))
                                        Text("\(slot.minutes) min · Book study task").font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        }
                    }
                    let groups = plan.items.indices.reduce(into: [String]()) { names, i in
                        let name = plan.items[i].section.isEmpty ? plan.items[i].title : plan.items[i].section
                        if !names.contains(name) { names.append(name) }
                    }
                    ForEach(groups, id: \.self) { group in
                        let indices = plan.items.indices.filter { (plan.items[$0].section.isEmpty ? plan.items[$0].title : plan.items[$0].section) == group }
                        let count = indices.reduce(0) { $0 + plan.items[$1].count }, done = indices.reduce(0) { $0 + plan.items[$1].completed }
                        DisclosureGroup("\(group) · \(done)/\(count)") {
                            ForEach(indices, id: \.self) { i in
                                let item = plan.items[i]
                                let draftKey = workloadMinuteKey(i, item)
                                VStack(alignment: .leading, spacing: 6) {
                                    HStack {
                                        VStack(alignment: .leading) {
                                            Text(item.title).strikethrough(item.completed == item.count)
                                            Text("\(item.completed)/\(item.count) completed").font(.caption).foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if item.completed > 0 { Button("Reopen one", systemImage: "minus.circle") { change(record, index: i, delta: -1) }.labelStyle(.iconOnly).buttonStyle(.borderless) }
                                        if item.completed < item.count { Button("Complete one", systemImage: "plus.circle") { change(record, index: i, delta: 1) }.labelStyle(.iconOnly).buttonStyle(.borderless) }
                                    }
                                    HStack {
                                        Text("Estimated minutes").font(.caption).foregroundStyle(.secondary)
                                        TextField("Minutes", text: Binding(
                                            get: { workloadMinuteDrafts[draftKey] ?? String(item.minutes) },
                                            set: { workloadMinuteDrafts[draftKey] = $0 }
                                        ))
                                        .keyboardType(.numberPad)
                                        .frame(width: 72)
                                        .accessibilityLabel("Estimated minutes for \(item.title)")
                                        Button("Save minutes") { updateWorkloadMinutes(record, index: i, item: item, draftKey: draftKey) }
                                            .buttonStyle(.borderless)
                                    }
                                }
                            }
                        }
                    }
                } else {
                    Section("Course workload") {
                        Text("Enable workload tracking before adding timed labs, exam preparation, or other planned work.")
                            .font(.caption).foregroundStyle(.secondary)
                        Button("Set up workload tracking") { edit(record) }
                    }
                }
                Section("Linked records") {
                    let linked = store.records.filter { $0.project == id && $0.id != id }.sorted { $0.title < $1.title }
                    if linked.isEmpty { Text("No linked records").foregroundStyle(.secondary) }
                    ForEach(linked) { item in Button(item.title) { edit(item) } }
                }
            } else { ContentUnavailableView("Project unavailable", systemImage: "folder") }
        }
        .navigationTitle(store.records.first(where: { $0.id == id })?.title ?? "Project")
        .onAppear { workspace = store.workspaceVersion; reference = Date() }
        .sheet(isPresented: $showMilestoneEditor) {
            NavigationStack {
                Form {
                    TextField("Milestone name", text: $milestoneTitle)
                    TextField("Notes", text: $milestoneNotes, axis: .vertical).lineLimit(2...5)
                    Toggle("Target date", isOn: $milestoneHasDate)
                    if milestoneHasDate { DatePicker("Target", selection: $milestoneDate, displayedComponents: .date) }
                    Text("Milestones are saved as project-linked tasks. They do not add lessons or workload minutes.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .navigationTitle(milestoneOriginal == nil ? "New milestone" : "Edit milestone")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { showMilestoneEditor = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveMilestone() }
                            .disabled(milestoneTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || milestoneTitle.utf8.count > 1000 || milestoneNotes.utf8.count > 200000)
                    }
                }
            }
        }
        .confirmationDialog(pendingBatch.count == 1 ? "Book this study block?" : "Book all shown study blocks?", isPresented: Binding(get: { !pendingBatch.isEmpty }, set: { if !$0 { pendingBatch = [] } }), titleVisibility: .visible) {
            Button(pendingBatch.count == 1 ? "Book study task" : "Book \(pendingBatch.count) study tasks") { bookBatch(pendingBatch) }
        } message: { Text("Queues the reviewed blocks as DayOS tasks. Conflicting bookings will be preserved for review, not silently overwritten.") }
    }
    private func canChange(_ record: Record) -> Bool {
        guard workspace == store.workspaceVersion, store.state.recoveryRequired != true, store.records.contains(record), !store.unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }) else {
            store.notice = "Project changed or requires sync review. Reopen it before editing."; return false
        }; return true
    }
    private func newMilestone() {
        milestoneOriginal = nil
        milestoneTitle = ""
        milestoneNotes = ""
        milestoneHasDate = false
        milestoneDate = Date()
        showMilestoneEditor = true
    }
    private func editMilestone(_ record: Record) {
        guard record.source == Self.milestoneSource, canChange(record) else { return }
        milestoneOriginal = record
        milestoneTitle = record.title
        milestoneNotes = record.body
        milestoneHasDate = !record.due.isEmpty
        milestoneDate = PlannerDates.calendarInstant(record.due) ?? Date()
        showMilestoneEditor = true
    }
    private func saveMilestone() {
        guard workspace == store.workspaceVersion, store.state.recoveryRequired != true,
              let project = store.records.first(where: { $0.id == id && $0.kind == "project" }),
              !store.unresolved.contains(where: { $0.local.id == id || $0.server.id == id }) else {
            store.notice = "Project changed or requires sync review. Reopen it before adding a milestone."
            return
        }
        let title = milestoneTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.utf8.count <= 1000, milestoneNotes.utf8.count <= 200000 else { return }
        var milestone: Record
        if let original = milestoneOriginal {
            guard canChange(original) else { return }
            milestone = original
        } else {
            milestone = Record(kind: "task", title: title, project: project.id, due: "", source: Self.milestoneSource)
            milestone.profile = project.profile
            milestone.start = ""
            milestone.end = ""
            milestone.estimatedMinutes = nil
        }
        milestone.title = title
        milestone.body = milestoneNotes
        milestone.due = milestoneHasDate ? PlannerDates.dayKey(milestoneDate) : ""
        guard store.edit(milestone) else { return }
        showMilestoneEditor = false
    }
    private func completeMilestone(_ record: Record) {
        guard record.source == Self.milestoneSource, canChange(record) else { return }
        var milestone = record
        milestone.done.toggle()
        _ = store.edit(milestone)
    }
    private func addWorkloadItem(_ record: Record) {
        guard canChange(record), var plan = record.projectPlan, plan.enabled else { return }
        let title = workloadTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let section = workloadSection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let minutes = Int(workloadMinutes), (0...525600).contains(minutes) else {
            store.notice = "Enter a workload name and estimated minutes from 0 to 525,600."; return
        }
        plan.items.append(.init(section: section, title: title, count: 1, completed: 0, minutes: minutes))
        guard plan.valid else { store.notice = "The workload plan limit was reached or this row is invalid."; return }
        var changed = record; changed.projectPlan = plan
        guard store.edit(changed) else { return }
        workloadTitle = ""; workloadSection = ""; workloadMinutes = "60"
        store.notice = "Workload item added. Existing progress and study history were kept."
    }
    private func workloadMinuteKey(_ index: Int, _ item: ProjectWorkItem) -> String {
        "\(index)|\(item.section)|\(item.title)"
    }
    private func updateWorkloadMinutes(_ record: Record, index: Int, item: ProjectWorkItem, draftKey: String) {
        guard canChange(record), var plan = record.projectPlan, plan.enabled, plan.items.indices.contains(index),
              plan.items[index] == item, let minutes = Int(workloadMinuteDrafts[draftKey] ?? ""), (0...525600).contains(minutes) else {
            store.notice = "Enter valid minutes and review the current project before saving."; return
        }
        plan.items[index].minutes = minutes
        guard plan.valid else {
            store.notice = "This duration conflicts with saved credited minutes. Preserve the existing completion record and adjust it in the workload editor first."; return
        }
        var changed = record; changed.projectPlan = plan
        if store.edit(changed) {
            workloadMinuteDrafts.removeValue(forKey: draftKey)
            store.notice = "Estimated duration saved. Completion and study history were kept."
        }
    }
    private func log(_ record: Record) {
        guard canChange(record), var plan = record.projectPlan else { return }
        let key = PlannerDates.dayKey(studyDate)
        var entries = plan.history ?? []
        if let i = entries.firstIndex(where: { $0.date == key }) { entries[i].actual += actual; entries[i].earned += earned }
        else { entries.append(.init(date: key, actual: actual, earned: earned)) }
        guard ProjectPlan.validHistory(entries) else { store.notice = "Study log exceeds daily or history limits."; return }
        plan.history = entries.sorted { $0.date < $1.date }; var changed = record; changed.projectPlan = plan
        if store.edit(changed) { store.notice = "Study time saved." }
    }
    private func bookBatch(_ slots: [ProjectStudySlot]) {
        defer { reference = Date(); pendingBatch = [] }
        guard !slots.isEmpty, let record = store.records.first(where: { $0.id == id }), canChange(record), store.unresolved.isEmpty else { return }
        let fresh = ProjectStudyScheduler.slots(project: record, records: store.records, startHour: startHour, endHour: endHour)
        guard slots.allSatisfy({ slot in fresh.contains(where: { $0.start <= slot.start && $0.end >= slot.end }) }) else { store.notice = "Availability changed. Refresh and review the schedule."; return }
        do { try store.persistEdits(slots.map { ProjectStudyScheduler.task(project: record, slot: $0) }); store.notice = "Study tasks saved locally." }
        catch { store.notice = "Could not save: \(error.localizedDescription)" }
    }
    private func change(_ record: Record, index: Int, delta: Int) {
        guard canChange(record), var plan = record.projectPlan, plan.items.indices.contains(index) else { store.notice = "Project changed. Review the current version."; return }
        plan.items[index].setCompleted(plan.items[index].completed + delta)
        var changed = record; changed.projectPlan = plan
        _ = store.edit(changed)
    }
}
