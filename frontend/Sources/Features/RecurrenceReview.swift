import SwiftUI
import DayCore

struct RecurrenceReview: View {
    let store: AppStore
    let candidate: RecurrenceAnalysis.Candidate
    let edit: (Record) -> Void
    @Environment(\.dismiss) private var dismiss
    private var decision: String? { RecurrenceAnalysis.decision(for: candidate, records: store.records) }
    private var individualTasks: [Record] {
        let ids = Set(candidate.occurrences.map(\.id))
        return CalendarTaskDetection.candidates(store.records, knownIDs: Set(store.state.allRecords.map(\.id))).filter { ids.contains($0.id) }
    }
    private func save(_ value: String) {
        if store.edit(RecurrenceAnalysis.reviewRecord(for: candidate, decision: value, records: store.state.allRecords)) { dismiss() }
    }
    var body: some View {
        NavigationStack {
            List {
                Section("Repeating task detected") {
                    Text(candidate.title).font(.title2.bold())
                    LabeledContent("Pattern", value: candidate.pattern)
                    LabeledContent("Occurrences", value: String(candidate.occurrences.count))
                    LabeledContent("Confidence", value: candidate.confidence)
                    if let time = candidate.approximateTime { LabeledContent("Approx. local time", value: time) }
                    if let rule = candidate.rule, let date = candidate.nextDate {
                        LabeledContent("Next expected date", value: date)
                        Text(rule).font(.caption.monospaced()).textSelection(.enabled)
                        Button(decision == "reviewed" ? "Undo confirmation" : "Confirm suggestion for review only") { save(decision == "reviewed" ? "unreviewed" : "reviewed") }
                    } else { Text("More historical evidence is needed for a confident schedule.").font(.caption).foregroundStyle(.secondary) }
                    Button(decision == "dismissed" ? "Restore repeating task suggestion" : "Not a repeating task", role: decision == "dismissed" ? nil : .destructive) { save(decision == "dismissed" ? "unreviewed" : "dismissed") }
                    Text("Review decisions sync across devices. No task, calendar event or schedule changes automatically.").font(.caption).foregroundStyle(.secondary)
                }
                Section {
                    DisclosureGroup("Evidence and all occurrence dates") {
                        Text(candidate.context).font(.caption)
                        Text("Titles: " + candidate.variations.joined(separator: " • "))
                        LabeledContent("Historical dates", value: String(candidate.historicalDays))
                        ForEach(candidate.occurrences) { o in
                            VStack(alignment: .leading, spacing: 3) {
                                Text(o.date + (o.time.map { " · " + $0 } ?? "") + (o.future ? " · Upcoming" : ""))
                                Text(o.title + " · " + o.kind + (o.gapDays.map { " · \($0) calendar-day gap" } ?? " · First date"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(candidate.irregularities.indices, id: \.self) { i in Text(candidate.irregularities[i]).font(.caption).foregroundStyle(.secondary) }
                        Text("Future entries do not establish confidence. Scheduled dates do not prove completion. Time zone: \(TimeZone.current.identifier).").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !individualTasks.isEmpty {
                    Section("Individual occurrences") {
                        DisclosureGroup("Review \(individualTasks.count) calendar items") {
                            ForEach(individualTasks) { event in
                                VStack(alignment: .leading) {
                                    Text(event.title)
                                    if let start = PlannerDates.instant(event.start) { Text(start.formatted()).font(.caption) }
                                    Button("Track as task") { dismiss(); edit(CalendarTaskDetection.task(from: event)) }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Repeating activity")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
