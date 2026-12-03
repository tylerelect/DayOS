import SwiftUI
import DayCore

struct TodayView: View {
    let store: AppStore
    let edit: (Record) -> Void
    @State private var details: Record?
    @State private var now = Date()
    @State private var recurrenceCandidates: [RecurrenceAnalysis.Candidate] = []
    @State private var reviewingRecurrence: RecurrenceAnalysis.Candidate?
    @State private var showDismissedRecurrences = false
    private var tasks: [Record] { store.records.filter { $0.kind == "task" && !$0.done }.sorted { ($0.due.isEmpty ? "9999" : $0.due) < ($1.due.isEmpty ? "9999" : $1.due) } }
    private var events: [Record] {
        store.records.filter { r in
            return r.kind == "event" && PlannerDates.onDay(r, day: now)
        }.sorted { $0.start < $1.start }
    }
    @ViewBuilder private func planGroup(_ title: String, records: [Record]) -> some View {
        DisclosureGroup("\(title) · \(records.count)") {
            if records.isEmpty { Text("None").foregroundStyle(.secondary) }
            ForEach(records) { record in
                Button { edit(record) } label: {
                    VStack(alignment: .leading) {
                        Text(record.title)
                        if PlannerDates.isAllDay(record) { Text("All day").font(.caption).foregroundStyle(.secondary) }
                        else if let date = PlannerDates.instant(record.start) { Text(date.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary) }
                        else if !record.due.isEmpty { Text("Due \(record.due)").font(.caption).foregroundStyle(.secondary) }
                    }
                }.buttonStyle(.plain)
            }
        }
    }
    var body: some View {
        List {
            let plan = DailyPlan(records: store.records, now: now)
            Section("Your plan today") {
                planGroup("Overdue", records: plan.overdue)
                planGroup("Due today", records: plan.dueToday)
                planGroup("Scheduled work", records: plan.scheduled)
                planGroup("Remaining calendar", records: plan.remainingEvents)
            }
            Section("Progress") { ProgressDashboard(store: store) }
            Section("Completion checks") {
                ForEach(store.reminderRecords.filter { (PlannerDates.followUp($0) ?? .distantFuture) <= now }) { r in
                    VStack(alignment: .leading) {
                        Text("Did you finish \(r.title)?")
                        AdaptiveActions {
                            Button("Yes") { var t = r; t.done = true; _ = store.edit(t) }.buttonStyle(.borderless)
                            Button("Postpone") { store.postponeID = r.id }.buttonStyle(.borderless)
                            Button("Delete", role: .destructive) { var t = r; t.deleted = true; _ = store.edit(t) }.buttonStyle(.borderless)
                        }
                    }
                }
            }
            let visibleCandidates = recurrenceCandidates.filter { RecurrenceAnalysis.decision(for: $0, records: store.records) != "dismissed" }
            let dismissedCandidates = recurrenceCandidates.filter { RecurrenceAnalysis.decision(for: $0, records: store.records) == "dismissed" }
            Section("Recurring activities") {
                if visibleCandidates.isEmpty { Text("No repeating tasks detected.").foregroundStyle(.secondary) }
                ForEach(visibleCandidates) { candidate in
                    Button { reviewingRecurrence = candidate } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Label("Repeating task detected", systemImage: "repeat")
                                .font(.caption).foregroundStyle(.secondary)
                            Text(candidate.title).font(.headline)
                            Text("\(candidate.occurrences.count) occurrences · \(candidate.pattern)" + (RecurrenceAnalysis.decision(for: candidate, records: store.records) == "reviewed" ? " · Reviewed" : "")).font(.caption).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }.buttonStyle(.plain)
                }
                if !dismissedCandidates.isEmpty {
                    DisclosureGroup("Dismissed repeating tasks (\(dismissedCandidates.count))", isExpanded: $showDismissedRecurrences) {
                        ForEach(dismissedCandidates) { candidate in
                            Button(candidate.title) { reviewingRecurrence = candidate }
                        }
                    }
                }
            }
            let groupedIDs = Set(recurrenceCandidates.flatMap { $0.occurrences.map(\.id) })
            let detected = CalendarTaskDetection.candidates(store.records, knownIDs: Set(store.state.allRecords.map(\.id))).filter { !groupedIDs.contains($0.id) }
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
                #else
                Button("Request analysis on Mac", systemImage: "laptopcomputer") {
                    store.requestMacAnalysis(regenerating: store.activeOverview)
                }
                #endif
                if store.generating { ProgressView("Generating locally…") }
            } header: { Text("Saved AI analysis") }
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
                let isCurrent = store.activeOverview.flatMap { PlannerDates.instant($0.created) }.map { Calendar.current.isDate($0, inSameDayAs: now) } ?? false
                let suggestions = store.records.filter { isCurrent && $0.kind == "suggestion" && !$0.done && $0.source == store.activeOverview?.id }
                if suggestions.isEmpty { Text("No current suggestions. Older suggestions are available inside saved overviews.").foregroundStyle(.secondary) }
                ForEach(suggestions) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(r.title).font(.headline); Text(r.body).font(.subheadline)
                        if !r.due.isEmpty { Text("Suggested due: \(r.due)").font(.caption) }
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
                        Button("Complete", systemImage: "circle") { var v = r; v.done = true; _ = store.edit(v) }.labelStyle(.iconOnly).buttonStyle(.plain)
                        Button { edit(r) } label: { VStack(alignment: .leading) { Text(r.title); if !r.due.isEmpty { Text(r.due).font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain)
                    }
                }
                Button("New task", systemImage: "plus") { edit(Record(kind: "task", title: "")) }
            }
            Section("Calendar today") {
                if events.isEmpty { Text("No calendar items today.").foregroundStyle(.secondary) }
                ForEach(events) { r in Button { edit(r) } label: { VStack(alignment: .leading) { Text(r.title); if PlannerDates.isAllDay(r) { Text("All day").font(.caption) } else if let d = PlannerDates.instant(r.start) { Text(d.formatted(date: .omitted, time: .shortened)).font(.caption).foregroundStyle(.secondary) } } }.buttonStyle(.plain) }
            }
        }
        .task {
            while !Task.isCancelled {
                now = Date()
                do { try await Task.sleep(for: .seconds(15)) } catch { break }
            }
        }
        .task(id: store.records.filter { ["task", "event", "subject", "project"].contains($0.kind) }) {
            let snapshot = store.records, zone = TimeZone.current, date = Date()
            let result = await Task.detached(priority: .userInitiated) { RecurrenceAnalysis.analyze(snapshot, now: date, timeZone: zone) }.value
            guard !Task.isCancelled else { return }
            recurrenceCandidates = result
        }
        .sheet(item: $reviewingRecurrence) { candidate in
            RecurrenceReview(store: store, candidate: candidate, edit: edit)
        }
        .sheet(item: $details) { GenerationDetailsView(store: store, overview: $0) }
    }
}
