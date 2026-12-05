import SwiftUI
import DayCore

/// A real List navigation link gives the whole row a native disclosure chevron.
struct RecurrenceRow: View {
    let candidate: RecurrenceAnalysis.Candidate
    let decision: String?
    private var needsReview: Bool { decision == nil || decision == "unreviewed" }
    var body: some View {
        NavigationLink(value: NativeNavigation.Route.recurrence(candidate)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.title).font(.headline)
                if needsReview { Label("Needs review", systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange) }
                Text(candidate.pattern)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("\(candidate.occurrences.count) occurrences" + (decision == "reviewed" ? " · Reviewed" : decision == "dismissed" ? " · Ignored" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recurrence-row-\(candidate.id)")
    }
}

struct RecurrenceReview: View {
    let store: AppStore
    let navigation: NativeNavigation
    let candidate: RecurrenceAnalysis.Candidate
    @State private var categoryWasEdited = false
    @State private var confirmDelete = false
    private var decision: RecurrenceReviewDraft.Decision { navigation.review?.decision ?? .unreviewed }
    private var dates: RecurrenceReviewDraft.Dates { navigation.review?.dates ?? .init() }
    private var isEvent: Bool { navigation.review?.category == .event }
    private var schedule: String { navigation.review?.schedule ?? "" }
    private var linked: Bool { store.state.allRecords.contains { $0.id == candidate.id + "-series" && $0.appleLink != nil } }
    private var editingSeries: Bool { decision != .dismissed && decision != .deleted }
    var body: some View {
        List {
            Section("Activity") {
                LabeledContent("Title") {
                    TextField("Activity title", text: Binding(get: { navigation.review?.title ?? candidate.title }, set: { navigation.editSeries(title: $0) }))
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("recurrence-title")
                }
                Picker("Category", selection: Binding(get: { navigation.review?.category }, set: {
                    categoryWasEdited = true
                    navigation.chooseCategory($0)
                })) {
                    Text("Not classified").tag(Optional<RecurrenceReviewDraft.Category>.none)
                    ForEach(RecurrenceReviewDraft.Category.allCases, id: \.self) { category in
                        Text(category == .event ? "Calendar event" : category.rawValue.capitalized).tag(Optional(category))
                    }
                }.accessibilityIdentifier("recurrence-category")
                Picker("Profile", selection: Binding(get: { navigation.review?.profile ?? .personal }, set: { navigation.editSeries(profile: $0) })) {
                    ForEach(RecurrenceReviewDraft.Profile.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
            }.disabled(!editingSeries)
            Section {
                Picker("Repeat", selection: Binding(get: { schedule }, set: { navigation.editSeries(schedule: $0) })) {
                    ForEach(RecurrenceSchedule.options(for: candidate, current: schedule), id: \.rule) { option in
                        Text(option.label).tag(option.rule)
                    }
                }
                .accessibilityIdentifier("recurrence-schedule")
                if schedule.isEmpty {
                    Text("Choose a repeat schedule to make this activity recurring. No schedule is inferred from low-confidence evidence.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else if RecurrenceSchedule.label(for: schedule) == "Custom saved schedule" {
                    Text("The existing custom rule is preserved unless you choose a different schedule.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Toggle(isEvent ? "Set event dates" : "Schedule time", isOn: Binding(get: { dates.hasRange }, set: { enabled in
                    var value = dates
                    if enabled {
                        let start = PlannerDates.calendarInstant(value.due) ?? Date()
                        value.start = start.ISO8601Format()
                        value.end = start.addingTimeInterval(3600).ISO8601Format()
                        value.allDay = false
                    } else { value.start = ""; value.end = ""; value.allDay = false }
                    navigation.editSeries(dates: value)
                }))
                if dates.hasRange {
                    if isEvent {
                        Toggle("All day", isOn: Binding(get: { dates.allDay }, set: { enabled in
                            var value = dates; value.allDay = enabled
                            if enabled, let start = PlannerDates.calendarInstant(value.start) {
                                let end = PlannerDates.calendarInstant(value.end) ?? start
                                if Calendar.current.isDate(start, inSameDayAs: end) {
                                    value.end = (Calendar.current.date(byAdding: .day, value: 1, to: start) ?? end).ISO8601Format()
                                }
                            }
                            navigation.editSeries(dates: value)
                        }))
                    }
                    if PlannerDates.calendarInstant(dates.start) != nil {
                        DatePicker("Start", selection: dateBinding(\.start), displayedComponents: isEvent && dates.allDay ? .date : [.date, .hourAndMinute])
                    } else {
                        Button("Set start date…") { var value = dates; value.start = Date().ISO8601Format(); navigation.editSeries(dates: value) }
                    }
                    if PlannerDates.calendarInstant(dates.end) != nil {
                        DatePicker(isEvent && dates.allDay ? "End (exclusive)" : "End", selection: dateBinding(\.end), displayedComponents: isEvent && dates.allDay ? .date : [.date, .hourAndMinute])
                    } else {
                        Button("Set end date…") {
                            var value = dates
                            let start = PlannerDates.calendarInstant(value.start) ?? Date()
                            value.end = (isEvent && dates.allDay ? Calendar.current.date(byAdding: .day, value: 1, to: start) ?? start : start.addingTimeInterval(3600)).ISO8601Format()
                            navigation.editSeries(dates: value)
                        }
                    }
                }
                if !isEvent {
                    Toggle("Due date", isOn: Binding(get: { !dates.due.isEmpty }, set: { enabled in
                        var value = dates; value.due = enabled ? PlannerDates.dayKey(Date()) : ""; navigation.editSeries(dates: value)
                    }))
                    if !dates.due.isEmpty { DatePicker("Due", selection: dateBinding(\.due, dateOnly: true), displayedComponents: .date) }
                }
            } header: { Text("Schedule") }
            .disabled(!editingSeries)
            Section("Apple integration") {
                if let target = navigation.review?.resolvedAppleTarget {
                    Picker("Destination", selection: Binding(get: { navigation.review?.resolvedAppleTarget ?? target }, set: { navigation.editSeries(appleTarget: $0) })) {
                        Text("Apple Calendar").tag(RecurrenceReviewDraft.AppleTarget.calendar)
                        Text("Apple Reminders").tag(RecurrenceReviewDraft.AppleTarget.reminders)
                    }.disabled(linked)
                    .accessibilityIdentifier("recurrence-apple-destination")
                    Toggle("Approve Apple copy", isOn: Binding(get: { navigation.review?.appleApproved ?? false }, set: { navigation.editSeries(appleApproved: $0) }))
                    if linked { Text("The existing Apple copy is linked to this destination.").font(.footnote).foregroundStyle(.secondary) }
                    Text(target == .calendar ? "Uses start and end, or a task’s due date if unscheduled. Enable Calendar writing in Settings." : "Uses the event start or task follow-up date. Enable Reminders writing in Settings.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }.disabled(!editingSeries)
            Section("Review") {
                Picker("Decision", selection: Binding(get: { decision }, set: { navigation.choose($0) })) {
                    Text("Needs review").tag(RecurrenceReviewDraft.Decision.unreviewed)
                    Text("Reviewed").tag(RecurrenceReviewDraft.Decision.reviewed)
                    Text("Ignored").tag(RecurrenceReviewDraft.Decision.dismissed)
                    if decision == .deleted { Text("Delete on save").tag(RecurrenceReviewDraft.Decision.deleted) }
                }.accessibilityIdentifier("recurrence-decision")
                if decision == .unreviewed {
                    Label("Confirm Reviewed before saving the activity settings.", systemImage: "exclamationmark.triangle.fill")
                        .font(.footnote).foregroundStyle(.orange)
                } else if decision == .dismissed {
                    Text("This suggestion will be hidden. Its original records stay in DayOS and Apple apps.").font(.footnote).foregroundStyle(.secondary)
                } else if decision == .deleted {
                    Text("Saving stops the series and removes unfinished tasks and upcoming events. Completed tasks and past events remain. Linked Apple items are removed on the next integration sync.").font(.footnote).foregroundStyle(.red)
                }
                if let error = navigation.review?.validationError { Text(error).font(.footnote).foregroundStyle(.red) }
            }
            Section("Detected evidence") {
                LabeledContent("Pattern", value: candidate.pattern)
                LabeledContent("Occurrences", value: String(candidate.occurrences.count))
                if let time = candidate.approximateTime { LabeledContent("Approximate time", value: time) }
                if let date = candidate.nextDate { LabeledContent("Next detected date", value: PlannerDates.display(date)) }
                NavigationLink("Evidence and dates", value: NativeNavigation.Route.evidence)
                NavigationLink("Individual occurrences (\(candidate.occurrences.count))", value: NativeNavigation.Route.occurrences)
            }
            Section {
                if decision == .dismissed {
                    Button("Restore suggestion") { navigation.choose(.unreviewed) }
                } else if decision != .deleted {
                    Button("Ignore suggestion") { navigation.choose(.dismissed) }
                }
                Button("Delete activity…", role: .destructive) { confirmDelete = true }
                .confirmationDialog("Are you sure you want to delete \(candidate.title)?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Delete from DayOS and Apple apps", role: .destructive) { navigation.choose(.deleted) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("This stops the series and removes unfinished tasks and upcoming events, preserving historical records. Linked items are removed on the next Apple sync. Original repeating reminders require separate series confirmation.")
                }
            } footer: { Text("Ignoring is reversible. Deleting removes the detected DayOS records and their linked Apple originals and copies.") }
        }
        .navigationTitle("Repeating activity")
        .task(id: candidate.id) {
            do {
                let result = try await PlanningEngine.classify(candidate)
                guard !Task.isCancelled else { return }
                if !categoryWasEdited, navigation.review?.candidate.id == candidate.id { navigation.suggestCategory(result.0) }
            } catch { /* Keep the deterministic category fallback; review remains required. */ }
        }
        // Intercept Back (including accessibility Back via the path binding). Do
        // not let the platform pop a dirty draft before confirmation is resolved.
        .navigationBarBackButtonHidden(navigation.review?.isDirty == true)
        .toolbar {
            if navigation.review?.isDirty == true {
                ToolbarItem(placement: .navigation) {
                    Button { navigation.backFromReview(records: store.state.allRecords, workspaceVersion: store.workspaceVersion) } label: {
                        Label("Back", image: "chevron-left")
                    }.accessibilityIdentifier("recurrence-back")
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                if let error = navigation.saveError {
                    Text(error).font(.footnote).foregroundStyle(.red)
                        .accessibilityIdentifier("recurrence-save-error")
                }
                Button {
                    navigation.saveReview(workspaceVersion: store.workspaceVersion, recoveryRequired: store.state.recoveryRequired == true) { try store.persistEdits($0) }
                } label: {
                    Text(navigation.saving ? "Saving…" : "Save").frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(ThemePrimaryButtonStyle())
                .disabled(navigation.review?.isDirty != true || navigation.review?.needsCategory == true || navigation.review?.validationError != nil || navigation.review?.requiresReviewConfirmation == true || navigation.saving)
                .accessibilityIdentifier("recurrence-save")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
    }
    private func dateBinding(_ key: WritableKeyPath<RecurrenceReviewDraft.Dates, String>, dateOnly: Bool = false) -> Binding<Date> {
        Binding(get: { PlannerDates.calendarInstant(dates[keyPath: key]) ?? PlannerDates.calendarInstant(dates.start) ?? Date() }, set: { date in
            var value = dates
            value[keyPath: key] = dateOnly ? PlannerDates.dayKey(date) : date.ISO8601Format()
            navigation.editSeries(dates: value)
        })
    }
}

struct RecurrenceEvidence: View {
    let candidate: RecurrenceAnalysis.Candidate
    var body: some View {
        List {
            Section("Evidence summary") {
                Text(candidate.context)
                Text("Titles: " + candidate.variations.joined(separator: " • "))
                LabeledContent("Historical dates", value: String(candidate.historicalDays))
                LabeledContent("Confidence", value: candidate.confidence)
                ForEach(candidate.irregularities.indices, id: \.self) { Text(candidate.irregularities[$0]) }
                Text("Future entries do not establish confidence. Scheduled dates do not prove completion. Time zone: \(TimeZone.current.identifier).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("All occurrence dates") { RecurrenceOccurrenceLinks(candidate: candidate) }
        }.navigationTitle("Evidence")
    }
}

struct RecurrenceOccurrenceLinks: View {
    let candidate: RecurrenceAnalysis.Candidate
    var body: some View {
        ForEach(candidate.occurrences) { occurrence in
            NavigationLink(value: NativeNavigation.Route.occurrence(occurrence)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(PlannerDates.display(occurrence.date) + (occurrence.time.map { " · " + $0 } ?? ""))
                    Text(occurrence.title + (occurrence.future ? " · Upcoming" : ""))
                        .font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
        }
    }
}

struct RecurrenceOccurrenceDetail: View {
    let store: AppStore
    let occurrence: RecurrenceAnalysis.Occurrence
    let edit: (Record) -> Void
    var body: some View {
        List {
            Section("Occurrence") {
                Text(occurrence.title).font(.headline)
                LabeledContent("Date", value: PlannerDates.display(occurrence.date))
                if let time = occurrence.time { LabeledContent("Time", value: time) }
                LabeledContent("Type", value: occurrence.kind.capitalized)
                LabeledContent("Gap", value: occurrence.gapDays.map { "\($0) calendar days" } ?? "First date")
                if occurrence.future { Text("Upcoming — not historical evidence") }
            }
            Section("Current record") {
                if let record = store.records.first(where: { $0.id == occurrence.id }) {
                    Text(record.title)
                    if !record.body.isEmpty { Text(record.body).textSelection(.enabled) }
                    if CalendarTaskDetection.candidates([record], knownIDs: Set(store.state.allRecords.map(\.id))).contains(where: { $0.id == record.id }) {
                        Button("Track as task…") { edit(CalendarTaskDetection.task(from: record)) }
                        Text("Opens a separate task editor. Saving the recurrence review does not create this task.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else { Text("Original record is no longer available. The evidence snapshot is preserved.") }
            }
        }.navigationTitle("Occurrence")
    }
}
