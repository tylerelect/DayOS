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
                Text(candidate.rule == nil ? "Evidence: \(candidate.pattern) · \(candidate.confidence) confidence" : candidate.pattern)
                    .font(.subheadline).foregroundStyle(.secondary)
                Text("\(candidate.occurrences.count) occurrences" + (decision == "reviewed" ? " · Reviewed" : decision == "dismissed" ? " · Dismissed" : ""))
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
    @State private var classificationStatus = ""
    @State private var categoryWasEdited = false
    @State private var confirmDelete = false
    private var decision: RecurrenceReviewDraft.Decision { navigation.review?.decision ?? .unreviewed }
    var body: some View {
        List {
            Section("Repeating activity") {
                TextField("Series title", text: Binding(get: { navigation.review?.title ?? candidate.title }, set: { navigation.editSeries(title: $0) }))
                    .font(.title2.bold())
                TextField("Schedule", text: Binding(get: { navigation.review?.schedule ?? candidate.pattern }, set: { navigation.editSeries(schedule: $0) }))
                    .font(.caption.monospaced())
                if let error = navigation.review?.validationError { Text(error).font(.caption).foregroundStyle(.red) }
                Picker("Profile", selection: Binding(get: { navigation.review?.profile ?? .personal }, set: { navigation.editSeries(profile: $0) })) {
                    ForEach(RecurrenceReviewDraft.Profile.allCases, id: \.self) { Text($0.rawValue) }
                }
                LabeledContent("Detected pattern", value: candidate.pattern)
                LabeledContent("Occurrences", value: String(candidate.occurrences.count))
                if let time = candidate.approximateTime { LabeledContent("Approx. local time", value: time) }
                if let rule = candidate.rule, let date = candidate.nextDate {
                    LabeledContent("Next expected date", value: date)
                    Text(rule).font(.caption.monospaced()).textSelection(.enabled)
                } else {
                    Text("More historical evidence is needed for a confident schedule.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Review decision") {
                Picker("Decision", selection: Binding(get: { decision }, set: { if $0 == .deleted { confirmDelete = true } else { navigation.choose($0) } })) {
                    Text("Not reviewed").tag(RecurrenceReviewDraft.Decision.unreviewed)
                    Text("Reviewed").tag(RecurrenceReviewDraft.Decision.reviewed)
                    Text("Ignore suggestion").tag(RecurrenceReviewDraft.Decision.dismissed)
                    Text("Delete from DayOS and Apple apps…").tag(RecurrenceReviewDraft.Decision.deleted)
                }.pickerStyle(.inline)
                if decision == .unreviewed {
                    Label("Review these \(candidate.occurrences.count) detected occurrences before saving.", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange)
                }
                Text(decision == .dismissed ? "Ignored suggestions stay available in Dismissed repeating tasks." : decision == .deleted ? "Deletes this series and its detected records. Approved DayOS copies are removed from Apple Calendar or Reminders when that integration next syncs." : "Save creates or updates the DayOS series and links its detected occurrences. Apple copies need separate approval.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Category") {
                if !classificationStatus.isEmpty {
                    Text(classificationStatus).font(.caption).foregroundStyle(.secondary)
                }
                Picker("Category", selection: Binding(get: { navigation.review?.category }, set: {
                    categoryWasEdited = true
                    navigation.chooseCategory($0)
                    if $0 != nil { navigation.choose(.reviewed) }
                })) {
                    Text("Not classified").tag(Optional<RecurrenceReviewDraft.Category>.none)
                    ForEach(RecurrenceReviewDraft.Category.allCases, id: \.self) { category in
                        Text(category.rawValue.capitalized).tag(Optional(category))
                    }
                }
                Toggle("Approve Apple copy", isOn: Binding(get: { navigation.review?.appleApproved ?? false }, set: { navigation.editSeries(appleApproved: $0) }))
                if let target = navigation.review?.resolvedAppleTarget {
                    Picker("Apple destination", selection: Binding(get: { navigation.review?.resolvedAppleTarget ?? target }, set: { navigation.editSeries(appleTarget: $0) })) {
                        Text("Apple Calendar").tag(RecurrenceReviewDraft.AppleTarget.calendar)
                        Text("Apple Reminders").tag(RecurrenceReviewDraft.AppleTarget.reminders)
                    }
                    Text(target == .calendar ? "Uses the scheduled start and end dates." : "Uses the task due date or event start date.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Text("Both destinations also require their Settings opt-in.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Evidence") {
                NavigationLink("Evidence and dates", value: NativeNavigation.Route.evidence)
                NavigationLink("Individual occurrences (\(candidate.occurrences.count))", value: NativeNavigation.Route.occurrences)
            }
        }
        .navigationTitle("Repeating activity")
        .confirmationDialog("Delete recurring activity?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete from DayOS and Apple apps", role: .destructive) { navigation.choose(.deleted) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This deletes the DayOS series and detected records. Approved DayOS copies are removed from Apple Calendar or Reminders on their next sync.")
        }
        .task(id: candidate.id) {
            do {
                let result = try await PlanningEngine.classify(candidate)
                guard !Task.isCancelled else { return }
                if !categoryWasEdited, navigation.review?.category == nil { navigation.chooseCategory(result.0) }
            } catch {
                guard !Task.isCancelled else { return }
                    classificationStatus = "Local classification unavailable. Select a category."
            }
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
                .disabled(navigation.review?.isDirty != true || navigation.review?.needsCategory == true || navigation.review?.validationError != nil || navigation.saving)
                .accessibilityIdentifier("recurrence-save")
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
        }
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
                    Text(occurrence.date + (occurrence.time.map { " · " + $0 } ?? ""))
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
                LabeledContent("Date", value: occurrence.date)
                if let time = occurrence.time { LabeledContent("Time", value: time) }
                LabeledContent("Type", value: occurrence.kind)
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
