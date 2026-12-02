import SwiftUI
import DayCore

struct ProgressDashboard: View {
    let records: [Record]
    private var tasks: [Record] { records.filter { $0.kind == "task" && !$0.deleted } }
    var body: some View {
        let complete = tasks.filter(\.done).count
        let counts = PlannerDates.completions(tasks)
        let today = Calendar.current.startOfDay(for: Date())
        let days = (0..<84).compactMap { Calendar.current.date(byAdding: .day, value: $0 - 83, to: today) }
        VStack(alignment: .leading, spacing: 10) {
            Text("\(complete) of \(tasks.count) tasks completed").font(.headline)
            ProgressView(value: tasks.isEmpty ? 0 : Double(complete) / Double(tasks.count))
            Text("\(tasks.count - complete) open · \(tasks.filter { !$0.done && !$0.due.isEmpty && $0.due < PlannerDates.dayKey(today) }.count) overdue") .font(.subheadline)
            Text("Completion activity · last 84 days").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 3), count: 14), spacing: 3) {
                ForEach(days, id: \.self) { day in
                    let n = counts[PlannerDates.dayKey(day), default: 0]
                    RoundedRectangle(cornerRadius: 3).fill(n == 0 ? Color.secondary.opacity(0.13) : Color.green.opacity(min(1, 0.25 + Double(n) * 0.18))).aspectRatio(1, contentMode: .fit)
                        .accessibilityLabel("\(day.formatted(date: .abbreviated, time: .omitted)): \(n) completed")
                }
            }
            Text("Lighter = fewer; darker = more. Historical tasks without a completion date are not plotted.").font(.caption2).foregroundStyle(.secondary)
        }.padding(.vertical, 4)
    }
}
