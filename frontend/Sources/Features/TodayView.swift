import SwiftUI
import DayCore

struct TodayView: View {
    enum PlanCategory: String, CaseIterable, Hashable {
        case overdue, dueToday, scheduled, remainingCalendar

        var title: String {
            switch self {
            case .overdue: "Overdue"
            case .dueToday: "Due today"
            case .scheduled: "Scheduled work"
            case .remainingCalendar: "Remaining calendar"
            }
        }

        var symbol: String {
            switch self {
            case .overdue: "exclamationmark.circle.fill"
            case .dueToday: "calendar.badge.clock"
            case .scheduled: "clock"
            case .remainingCalendar: "calendar"
            }
        }

        func records(in plan: DailyPlan) -> [Record] {
            switch self {
            case .overdue: plan.overdue
            case .dueToday: plan.dueToday
            case .scheduled: plan.scheduled
            case .remainingCalendar: plan.remainingEvents
            }
        }
    }

    let store: AppStore
    let edit: (Record) -> Void
    let openPlan: (String) -> Void
    var phoneHome = false
    @State private var details: Record?
    @State private var showMacRequests = false
    @State private var now = Date()
    @State private var recurrenceCandidates: [RecurrenceAnalysis.Candidate] = []
    @State private var deletingCompletionCheck: Record?
    @State private var showDismissedRecurrences = false
    @State private var showRecurringActivities = true
    @State private var dismissedCompletionChecks: Set<String> = []
    private var profileRecords: [Record] { store.records.filter { store.profileIsVisible($0) } }
    private var plan: DailyPlan { DailyPlan(records: profileRecords, now: now) }
    private var tasks: [Record] { profileRecords.filter { $0.kind == "task" && !$0.done }.sorted { ($0.due.isEmpty ? "9999" : $0.due) < ($1.due.isEmpty ? "9999" : $1.due) } }
    private var events: [Record] {
        profileRecords.filter { r in
            return r.kind == "event" && PlannerDates.onDay(r, day: now)
        }.sorted { $0.start < $1.start }
    }
    var body: some View {
        List {
            Section { ProgressDashboard(store: store, records: profileRecords, showsHeatmap: true) }
            let projects = profileRecords.filter { $0.kind == "project" && !$0.done }.sorted { ($0.due.isEmpty ? "9999" : $0.due, $0.title) < ($1.due.isEmpty ? "9999" : $1.due, $1.title) }
            if !projects.isEmpty {
                Section("Active projects") {
                    ForEach(projects) { project in
                        NavigationLink(value: NativeNavigation.Route.project(project.id)) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(project.title).font(.headline)
                                ProjectProgressSummary(record: project, records: store.records)
                            }
                        }
                    }
                }
            }
            let completionChecks = store.reminderRecords.filter { store.profileIsVisible($0) && !dismissedCompletionChecks.contains($0.id) && (PlannerDates.followUp($0) ?? .distantFuture) <= now }
            if !completionChecks.isEmpty {
                Section("Completion checks") {
                    ForEach(completionChecks) { r in
                        VStack(alignment: .leading) {
                            Text("Did you finish \(r.title)?")
                            AdaptiveActions {
                                Button("Yes") { _ = store.applyReminderAction(r, delete: false) }
                                    .buttonStyle(.borderedProminent).tint(.green)
                                    .frame(maxWidth: .infinity)
                                Button("Postpone") { store.reminderSnoozeID = r.id }
                                    .buttonStyle(.bordered)
                                    .frame(maxWidth: .infinity)
                                Button("Delete", role: .destructive) { deletingCompletionCheck = r }
                                    .buttonStyle(.borderless)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .confirmationDialog((deletingCompletionCheck ?? r).appleDeletionTitle, isPresented: Binding(
                            get: { deletingCompletionCheck?.id == r.id },
                            set: { if !$0 && deletingCompletionCheck?.id == r.id { deletingCompletionCheck = nil } }
                        ), titleVisibility: .visible, presenting: deletingCompletionCheck) { selected in
                            Button("Delete", role: .destructive) {
                                guard store.records.contains(selected) else {
                                    store.notice = "The task changed. Review it again before deleting."
                                    return
                                }
                                if store.applyReminderAction(selected, delete: true) { deletingCompletionCheck = nil }
                            }
                        } message: { selected in
                            if selected.hasLinkedAppleItem { Text("The linked item is removed when an authorized Apple device syncs.") }
                        }
                    }
                }
            }
            let visibleCandidates = recurrenceCandidates.filter { !["dismissed", "deleted"].contains(RecurrenceAnalysis.decision(for: $0, records: store.records) ?? "") }
            let dismissedCandidates = recurrenceCandidates.filter { RecurrenceAnalysis.decision(for: $0, records: store.records) == "dismissed" }
            if !visibleCandidates.isEmpty || !dismissedCandidates.isEmpty {
                let groupedCandidates = RecurrenceAnalysis.activityGroups(visibleCandidates)
                Section {
                    if !groupedCandidates.isEmpty {
                        DisclosureGroup("Activities (\(groupedCandidates.count))", isExpanded: $showRecurringActivities) {
                            ForEach(groupedCandidates) { group in
                                DisclosureGroup("\(group.title) · \(group.occurrenceCount) occurrences") {
                                    ForEach(group.candidates) { candidate in
                                        VStack(alignment: .leading, spacing: 2) {
                                            RecurrenceRow(candidate: candidate, decision: RecurrenceAnalysis.decision(for: candidate, records: store.records))
                                            Text(candidate.context).font(.caption).foregroundStyle(.secondary).padding(.leading, 16)
                                        }
                                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                            Button("Ignore", systemImage: "eye.slash") {
                                                do { try store.persistEdit(RecurrenceAnalysis.reviewRecord(for: candidate, decision: "dismissed", records: store.state.allRecords)) }
                                                catch { store.notice = error.localizedDescription }
                                            }.tint(.gray)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    if !dismissedCandidates.isEmpty {
                        DisclosureGroup("Ignored suggestions (\(dismissedCandidates.count))", isExpanded: $showDismissedRecurrences) {
                            ForEach(dismissedCandidates) { candidate in
                                RecurrenceRow(candidate: candidate, decision: "dismissed")
                            }
                        }
                    }
                } header: { Text("Recurring activities") }
            }
            let groupedIDs = Set(recurrenceCandidates.flatMap { $0.occurrences.map(\.id) })
            let detected = CalendarTaskDetection.candidates(profileRecords, knownIDs: Set(store.state.allRecords.map(\.id))).filter { !groupedIDs.contains($0.id) }
            if !detected.isEmpty {
                Section("Detected work on your calendar") {
                    Text("Confirm which calendar items are tasks. The original calendar stays unchanged.").font(.caption).foregroundStyle(.secondary)
                    DisclosureGroup("Review \(detected.count) individual calendar items") {
                    ForEach(detected) { event in
                        VStack(alignment: .leading) {
                            Text(event.title)
                            if let date = PlannerDates.instant(event.start) { Text(date.formatted()).font(.caption) }
                            Button("Track as task") { edit(CalendarTaskDetection.task(from: event)) }.buttonStyle(.borderless)
                        }
                    }
                    }
                }
            }
            Section {
                Text(Date().formatted(date: .complete, time: .omitted)).foregroundStyle(.secondary)
                HStack { Label("\(tasks.count) open", systemImage: "checklist"); Spacer(); Label("\(events.count) events", systemImage: "calendar") }.font(.subheadline)
                if let active = store.activeOverview {
                    Text(active.title).font(.headline)
                    if let generated = PlannerDates.instant(active.created), !Calendar.current.isDate(generated, inSameDayAs: now) {
                        Text("Older snapshot — not today's live plan.").font(.caption).foregroundStyle(.secondary)
                    } else { Text("Saved analysis. It may not include later changes.").font(.caption).foregroundStyle(.secondary) }
                    Button("View overview") { details = active }.buttonStyle(.borderless)
                    Text("\(active.model) · \(PlannerDates.instant(active.created)?.formatted(date: .abbreviated, time: .shortened) ?? active.created)").font(.caption).foregroundStyle(.secondary)
                } else { Text("Generate your first overview from the records on this device.").foregroundStyle(.secondary) }
                Button("Generate with Apple Intelligence", systemImage: "sparkles") { Task { await store.generate(deep: false) } }.disabled(store.generating)
                #if os(macOS)
                Button("Deep analysis with MLX", systemImage: "cpu") { Task { await store.generate(deep: true) } }.disabled(store.generating)
                #endif
                if let request = store.activeMacRequest {
                    Button { showMacRequests = true } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Mac analysis · " + MacRequestStatus.title(request, store: store), systemImage: "laptopcomputer")
                            Text(MacRequestStatus.message(request, store: store)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                } else {
                    #if !os(macOS)
                    Button("Request analysis on Mac", systemImage: "laptopcomputer") {
                        store.requestMacAnalysis(regenerating: store.activeOverview)
                        showMacRequests = true
                    }
                    #endif
                    if let last = store.macAnalysisRequests.first, MacAnalysisRequest.state(last).status != .completed {
                        Button { showMacRequests = true } label: {
                            Label("Last Mac request · " + MacAnalysisRequest.state(last).status.label, systemImage: "laptopcomputer")
                        }
                    }
                }
                if store.generating { ProgressView("Generating locally…") }
                if phoneHome { NavigationLink(value: NativeNavigation.Route.section(.overviews)) { Label("All overviews", image: "layout-dashboard") } }
            } header: { Text("Saved AI analysis") }
            Section("Suggested actions") {
                let isCurrent = store.activeOverview.flatMap { PlannerDates.instant($0.created) }.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false
                let suggestions = store.records.filter { isCurrent && $0.kind == "suggestion" && !$0.done && $0.source == store.activeOverview?.id }
                if suggestions.isEmpty { Text("No current suggestions. Older suggestions are available inside saved overviews.").foregroundStyle(.secondary) }
                ForEach(suggestions) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.title).font(.headline); Text(r.body).font(.subheadline)
                        if !r.due.isEmpty { Text("Suggested due: \(PlannerDates.display(r.due))").font(.caption) }
                        AdaptiveActions {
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
                        Button("Complete", systemImage: "circle") { _ = store.toggleReminderCompletion(r) }.labelStyle(.iconOnly).buttonStyle(.plain)
                        Button { edit(r) } label: { VStack(alignment: .leading) { Text(r.title); if let priority = r.priorityLabel { Text(priority).font(.caption).foregroundStyle(.secondary) }; if !r.due.isEmpty { Text("Due " + PlannerDates.display(r.due)).font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain)
                        Spacer(minLength: 0)
                        Button("Postpone") { store.reminderSnoozeID = r.id }.buttonStyle(.borderless)
                    }
                }
                if phoneHome { NavigationLink(value: NativeNavigation.Route.section(.tasks)) { Label("All tasks", image: "list-todo") } }
            }
            if phoneHome {
                Section("Captured information") {
                    NavigationLink(value: NativeNavigation.Route.section(.inbox)) { Label("Inbox", image: "inbox") }
                }
            }
            Section("Calendar today") {
                if events.isEmpty { Text("No calendar items today.").foregroundStyle(.secondary) }
                ForEach(events) { r in
                    HStack {
                        Button { edit(r) } label: { VStack(alignment: .leading) { Text(r.title); if PlannerDates.isAllDay(r) { Text("All day").font(.caption) } else if let d = PlannerDates.instant(r.start) { Text(d.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain)
                        Spacer(minLength: 0)
                        if r.kind == "event" && store.canEditCurrent(r) { Button("Move") { store.postponeID = r.id }.buttonStyle(.borderless) }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Calendar event", systemImage: "calendar") { edit(Record(kind: "event", title: "")) }
                    Button("Reminder / task", systemImage: "checklist") { edit(Record(kind: "task", title: "")) }
                    Button("Project", systemImage: "folder") { edit(Record(kind: "project", title: "")) }
                } label: { Label("New", systemImage: "plus") }
                    .accessibilityIdentifier("today-new-menu")
            }
            ToolbarItem(placement: .principal) {
                Menu {
                    ForEach(PlanCategory.allCases.filter { $0 != .overdue || !$0.records(in: plan).isEmpty }, id: \.self) { category in
                        Button { openPlan(category.rawValue) } label: {
                            Label("\(category.title) · \(category.records(in: plan).count)", systemImage: category.symbol)
                        }.accessibilityIdentifier("home-plan-\(category.rawValue)")
                    }
                } label: {
                    VStack(spacing: 1) {
                        Text("Your plan today")
                            .font(.caption2)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        HStack(spacing: 5) {
                            if !plan.overdue.isEmpty {
                                HStack(spacing: 3) {
                                    Image(systemName: PlanCategory.overdue.symbol)
                                    Text(plan.overdue.count, format: .number).monospacedDigit()
                                    Text("Overdue").font(.caption2)
                                }
                                .foregroundStyle(.red)
                            }
                            Image(systemName: "chevron.down").font(.caption2)
                        }
                        .lineLimit(1)
                    }
                    .font(.subheadline.weight(.semibold))
                    .contentShape(Rectangle())
                }
                .accessibilityLabel("Your plan today")
                .accessibilityValue(PlanCategory.allCases.filter { $0 != .overdue || !$0.records(in: plan).isEmpty }.map { "\($0.title): \($0.records(in: plan).count)" }.joined(separator: ", "))
                .accessibilityHint("Opens labeled plan shortcuts")
                .accessibilityIdentifier("home-plan-menu")
            }
        }
        .task {
            while !Task.isCancelled {
                now = Date()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
        .task(id: profileRecords.filter { ["task", "event", "subject", "project"].contains($0.kind) }) {
            let snapshot = profileRecords, zone = TimeZone.current, date = Date()
            let result = await Task.detached(priority: .userInitiated) { RecurrenceAnalysis.analyze(snapshot, now: date, timeZone: zone) }.value
            guard !Task.isCancelled else { return }
            recurrenceCandidates = result
        }
        .sheet(item: $details) { GenerationDetailsView(store: store, overview: $0) }
        .sheet(isPresented: $showMacRequests) {
            NavigationStack { MacRequestList(store: store, presented: true) }
                .modifier(ThemeTint())
        }
    }
}

struct DailyPlanDetail: View {
    let store: AppStore
    let category: TodayView.PlanCategory
    let edit: (Record) -> Void
    private var plan: DailyPlan { DailyPlan(records: store.records.filter { store.profileIsVisible($0) }, now: Date()) }
    var body: some View {
        List {
            let records = category.records(in: plan)
            if records.isEmpty { ContentUnavailableView("Nothing here today", systemImage: category.symbol) }
            ForEach(records) { record in
                HStack {
                    Button { edit(record) } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(record.title).foregroundStyle(.primary)
                            if let priority = record.priorityLabel { Text(priority).font(.caption).foregroundStyle(.secondary) }
                            if PlannerDates.isAllDay(record) { Text("All day").font(.caption).foregroundStyle(.secondary) }
                            else if let date = PlannerDates.instant(record.start) { Text(date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary) }
                            else if !record.due.isEmpty { Text("Due \(PlannerDates.display(record.due))").font(.caption).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                    if record.kind == "task", !record.done {
                        Button("Postpone") { store.reminderSnoozeID = record.id }.buttonStyle(.borderless)
                    }
                }
            }
        }.navigationTitle(category.title)
    }
}


// Request state is server-owned; connectivity and local outbox are distinct from the job lifecycle.
@MainActor enum MacRequestStatus {
    static func title(_ request: Record, store: AppStore) -> String {
        if store.state.pending.contains(where: { $0.record.id == request.id }) { return "Waiting to sync" }
        let job = MacAnalysisRequest.state(request)
        if job.status == .queued && store.connected && store.macStatusError == nil && store.macStatusChecked != nil && !store.macWorkerAvailable { return "Waiting for Mac" }
        return job.status.label
    }
    static func message(_ request: Record, store: AppStore) -> String {
        if store.state.pending.contains(where: { $0.record.id == request.id }) { return "Saved on this device. Connect to the DayOS server to send it." }
        let job = MacAnalysisRequest.state(request)
        switch job.status {
        case .queued: return store.macConnectionDescription
        case .processing: return store.connected ? "Mac is generating with local MLX. Results appear after server confirmation." : "Last known state: processing. Reconnect to check the result."
        case .completed: return "The saved overview is ready."
        case .cancelled: return job.error ?? "This request was cancelled."
        case .failed: return job.error ?? "Generation failed. Check MLX on the Mac and retry."
        case .timedOut: return job.error ?? "The request expired. Retry when your Mac is ready."
        }
    }
    static func date(_ value: String) -> String { PlannerDates.instant(value)?.formatted(date: .abbreviated, time: .shortened) ?? "Unknown" }
}

struct MacRequestList: View {
    let store: AppStore
    var presented = false
    @Environment(\.dismiss) private var dismiss
    @State private var result: Record?
    @State private var cancellation: Record?
    @State private var approval: Record?
    var body: some View {
        List {
            Section("Connection") {
                Label(store.macConnectionDescription, systemImage: "laptopcomputer")
                Button("Check connection", systemImage: "arrow.clockwise") { Task { await store.sync(); await store.refreshMacStatus() } }
                #if os(macOS)
                Toggle("Allow remote analysis requests", isOn: Binding(get: { store.macRemoteEnabled }, set: { store.setMacRemoteEnabled($0) }))
                Text("Each request must be approved here. MLX must be running on this Mac at 127.0.0.1:8080.").font(.caption).foregroundStyle(.secondary)
                #endif
                DisclosureGroup("Connection diagnostics") {
                    LabeledContent("Server", value: store.connected ? "Connected" : "Unavailable")
                    LabeledContent("Last check", value: store.macStatusChecked?.formatted(date: .abbreviated, time: .shortened) ?? "Not checked")
                    LabeledContent("Mac workers", value: String(store.macWorkers.count))
                    ForEach(store.macWorkers) { worker in
                        LabeledContent(worker.capability == "ready" ? (worker.busy ? "Busy" : "MLX ready") : worker.capability == "disabled" ? "Disabled" : "MLX unavailable", value: MacRequestStatus.date(worker.seen))
                    }
                }
                if let error = store.macActionError { Text(error).foregroundStyle(.red).font(.caption).textSelection(.enabled) }
            }
            Section("Active requests") {
                let active = store.macAnalysisRequests.filter { MacAnalysisRequest.state($0).status.active }
                if active.isEmpty {
                    Text("No active Mac requests.").foregroundStyle(.secondary)
                    Button("Request analysis on Mac") { store.requestMacAnalysis(regenerating: store.activeOverview) }
                        .disabled(store.endpoint.isEmpty || store.state.recoveryRequired == true)
                }
                ForEach(active) { request in requestRow(request) }
            }
            Section("Request history") {
                let finished = store.macAnalysisRequests.filter { !MacAnalysisRequest.state($0).status.active }
                if finished.isEmpty { Text("No previous requests.").foregroundStyle(.secondary) }
                ForEach(finished) { request in requestRow(request) }
            }
        }
        .navigationTitle("Mac Analysis")
        .toolbar { if presented { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } } }
        .refreshable { await store.sync(); await store.refreshMacStatus() }
        .task { await store.sync(); await store.refreshMacStatus() }
        .sheet(item: $result) { GenerationDetailsView(store: store, overview: $0) }
        .alert("Cancel analysis?", isPresented: Binding(get: { cancellation != nil }, set: { if !$0 { cancellation = nil } })) {
            Button("Cancel request", role: .destructive) { if let request = cancellation { Task { await store.changeMacRequest(request, retry: false) } }; cancellation = nil }
            Button("Keep request", role: .cancel) { cancellation = nil }
        } message: { Text("Late results from this attempt will not be saved.") }
        .alert("Run local MLX analysis?", isPresented: Binding(get: { approval != nil }, set: { if !$0 { approval = nil } })) {
            Button("Run analysis") { if let request = approval { Task { await store.generate(deep: true, request: request) } }; approval = nil }
            Button("Not now", role: .cancel) { approval = nil }
        } message: { Text("Uses the Mac’s current DayOS workspace. No tasks or calendar events are changed automatically.") }
    }
    private func requestRow(_ request: Record) -> some View {
        let job = MacAnalysisRequest.state(request)
        let pending = store.state.pending.contains { $0.record.id == request.id }
        return VStack(alignment: .leading, spacing: 8) {
            Text(MacRequestStatus.title(request, store: store)).font(.headline)
            Text(MacRequestStatus.message(request, store: store)).font(.subheadline).foregroundStyle(.secondary)
            LabeledContent("Requested", value: MacRequestStatus.date(request.created)).font(.caption)
            if let date = PlannerDates.instant(request.created), job.status.active {
                Text(date, style: .relative).font(.caption).foregroundStyle(.secondary)
            }
            LabeledContent("Updated", value: MacRequestStatus.date(job.updated)).font(.caption)
            if job.status == .processing {
                if let deadline = job.deadline { LabeledContent("Deadline", value: MacRequestStatus.date(deadline)).font(.caption) }
                ProgressView()
            }
            if job.status.active {
                #if os(macOS)
                if job.status == .queued {
                    Button("Run with local MLX") { approval = request }
                        .disabled(store.generating || pending || !store.connected || !store.macRemoteEnabled || !store.macWorkerAvailable).buttonStyle(.borderless)
                }
                #endif
                Button("Cancel request", role: .destructive) { cancellation = request }
                    .disabled(pending || !store.connected || store.macActionBusy).buttonStyle(.borderless)
                if pending { Text("Cancellation is available after the request syncs.").font(.caption).foregroundStyle(.secondary) }
            } else if job.status == .completed {
                if let overview = store.records.first(where: { $0.id == job.result && $0.kind == "overview" }) {
                    Button("View result") { result = overview }.buttonStyle(.borderless)
                } else { Text("Result not available on this device. Refresh sync.").font(.caption).foregroundStyle(.secondary) }
            } else {
                Button("Retry request") { Task { await store.changeMacRequest(request, retry: true) } }
                    .disabled(!store.connected || store.macActionBusy).buttonStyle(.borderless)
            }
        }.padding(.vertical, 4)
    }
}
