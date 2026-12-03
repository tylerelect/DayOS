import SwiftUI
import DayCore

/// A real List navigation link gives the whole row a native disclosure chevron.
struct RecurrenceRow: View {
    let candidate: RecurrenceAnalysis.Candidate
    let decision: String?
    var body: some View {
        NavigationLink(value: NativeNavigation.Route.recurrence(candidate)) {
            VStack(alignment: .leading, spacing: 4) {
                Text(candidate.title).font(.headline)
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
    private var decision: RecurrenceReviewDraft.Decision { navigation.review?.decision ?? .unreviewed }
    var body: some View {
        List {
            Section("Repeating activity") {
                Text(candidate.title).font(.title2.bold())
                LabeledContent("Pattern", value: candidate.pattern)
                LabeledContent("Occurrences", value: String(candidate.occurrences.count))
                LabeledContent("Confidence", value: candidate.confidence)
                if let time = candidate.approximateTime { LabeledContent("Approx. local time", value: time) }
                if let rule = candidate.rule, let date = candidate.nextDate {
                    LabeledContent("Next expected date", value: date)
                    Text(rule).font(.caption.monospaced()).textSelection(.enabled)
                } else {
                    Text("More historical evidence is needed for a confident schedule.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Review decision") {
                Picker("Decision", selection: Binding(get: { decision }, set: { navigation.choose($0) })) {
                    Text("Not reviewed").tag(RecurrenceReviewDraft.Decision.unreviewed)
                    if candidate.rule != nil || decision == .reviewed {
                        Text("Confirm suggestion for review only").tag(RecurrenceReviewDraft.Decision.reviewed)
                    }
                    Text("Not a repeating task").tag(RecurrenceReviewDraft.Decision.dismissed)
                }.pickerStyle(.inline)
                Text("Save changes only the review decision. No tasks, calendar events or schedules are created or changed.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Evidence") {
                NavigationLink("Evidence and dates", value: NativeNavigation.Route.evidence)
                NavigationLink("Individual occurrences (\(candidate.occurrences.count))", value: NativeNavigation.Route.occurrences)
            }
        }
        .navigationTitle("Repeating activity")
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
                    navigation.saveReview(workspaceVersion: store.workspaceVersion, recoveryRequired: store.state.recoveryRequired == true) { try store.persistEdit($0) }
                } label: {
                    Text(navigation.saving ? "Saving…" : "Save").frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(ThemePrimaryButtonStyle())
                .disabled(navigation.review?.isDirty != true || navigation.saving)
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
