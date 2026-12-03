import SwiftUI
import DayCore

struct ProgressDashboard: View {
    let store: AppStore
    var records: [Record]? = nil
    var showsHeatmap = false
    @State private var showingActivity = false
    private var tasks: [Record] { (records ?? store.records).filter { $0.kind == "task" && !$0.deleted } }
    private var heatmapDays: [Date] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: today)?.start ?? today
        guard let firstWeek = calendar.date(byAdding: .weekOfYear, value: -11, to: weekStart) else { return [] }
        return (0..<84).compactMap { calendar.date(byAdding: .day, value: $0, to: firstWeek) }
    }
    var body: some View {
        let complete = tasks.filter(\.done).count
        let today = PlannerDates.dayKey(Date())
        let completions = PlannerDates.completions(tasks)
        VStack(alignment: .leading, spacing: 10) {
            if showsHeatmap { heatmap(completions: completions) }
            Text("\(complete) of \(tasks.count) tasks completed").font(.headline)
            ProgressView(value: tasks.isEmpty ? 0 : Double(complete) / Double(tasks.count))
                .accessibilityLabel("Task completion progress")
            Text("\(tasks.count - complete) open · \(tasks.filter { !$0.done && !$0.due.isEmpty && $0.due < today }.count) overdue")
                .font(.subheadline).foregroundStyle(.secondary)
            if !showsHeatmap {
                Button { showingActivity = true } label: {
                    Label("View completion heatmap", systemImage: "chart.bar.xaxis")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }.buttonStyle(.borderless)
            }
        }.padding(.vertical, 4)
        .sheet(isPresented: $showingActivity) { CompletionActivityView(store: store, records: records) }
    }

    private func heatmap(completions: [String: Int]) -> some View {
        let days = heatmapDays
        return Button { showingActivity = true } label: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Completion activity · 12 weeks").font(.subheadline.weight(.semibold))
                HStack(alignment: .top, spacing: 3) {
                    ForEach(0..<12, id: \.self) { week in
                        VStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { weekday in
                                let date = days[week * 7 + weekday]
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(shade(completions[PlannerDates.dayKey(date), default: 0]))
                                    .frame(width: 14, height: 14)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
                HStack(spacing: 5) {
                    Text("Fewer").font(.caption2).foregroundStyle(.secondary)
                    ForEach(0..<5) { count in
                        RoundedRectangle(cornerRadius: 2).fill(shade(count)).frame(width: 10, height: 10).accessibilityHidden(true)
                    }
                    Text("More").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("View completion activity heatmap for the last 12 weeks")
        .accessibilityHint("Opens daily completion details")
    }

    private func shade(_ count: Int) -> Color {
        count == 0 ? Color.secondary.opacity(0.12) : Color.green.opacity(min(1, 0.28 + Double(count) * 0.18))
    }
}

struct CompletionActivityView: View {
    let store: AppStore
    var records: [Record]? = nil
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicType
    @State private var selectedDay = Calendar.current.startOfDay(for: Date())
    @State private var referenceDate = Date()
    @State private var availableWidth: CGFloat = 390
    private var calendar: Calendar { .current }
    private var days: [Date] { PlannerDates.activityDays(ending: referenceDate, calendar: calendar) }
    private var tasks: [Record] { (records ?? store.records).filter { $0.kind == "task" && $0.done && !$0.deleted } }
    private var counts: [String: Int] { PlannerDates.completions(tasks, calendar: calendar) }
    private var selectedTasks: [Record] {
        tasks.filter { task in
            guard let timestamp = task.completedAt, let date = PlannerDates.instant(timestamp) else { return false }
            return calendar.isDate(date, inSameDayAs: selectedDay)
        }.sorted { ($0.completedAt ?? "", $0.id) < ($1.completedAt ?? "", $1.id) }
    }
    var body: some View {
        let activityCounts = counts
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Last 84 days").font(.title2.bold())
                    Text("Select a date to see the tasks completed that day. Only recorded completion times count.")
                        .foregroundStyle(.secondary)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), alignment: .topLeading)], alignment: .leading, spacing: 20) {
                        ForEach([2, 1, 0], id: \.self) { block in
                            let slice = Array(days.dropFirst(block * 28).prefix(28))
                            activityBlock(slice, counts: activityCounts)
                        }
                    }
                    HStack(spacing: 6) {
                        Text("Fewer").font(.caption)
                        ForEach(0..<5) { n in RoundedRectangle(cornerRadius: 4).fill(shade(n)).frame(width: 18, height: 18).accessibilityHidden(true) }
                        Text("More").font(.caption)
                    }.accessibilityLabel("Color scale from zero to four or more completed tasks")
                    Divider()
                    Text(selectedDay.formatted(date: .complete, time: .omitted)).font(.headline)
                    if selectedTasks.isEmpty { Text("No recorded completions").foregroundStyle(.secondary) }
                    ForEach(selectedTasks) { task in
                        Label(task.title, systemImage: "checkmark.circle.fill").foregroundStyle(.primary)
                    }
                    if tasks.contains(where: { $0.completedAt.flatMap(PlannerDates.instant) == nil }) {
                        Text("Older completed tasks without a recorded completion time are not included.").font(.caption).foregroundStyle(.secondary)
                    }
                }.frame(maxWidth: 1100, alignment: .leading).padding().frame(maxWidth: .infinity)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { availableWidth = $0 }
            }
            .navigationTitle("Completion activity")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 350, minHeight: 380, idealHeight: 720)
        #endif
    }
    private func shade(_ count: Int) -> Color {
        count == 0 ? Color.secondary.opacity(0.12) : Color.green.opacity(min(1, 0.28 + Double(count) * 0.18))
    }
    private func activityBlock(_ dates: [Date], counts: [String: Int]) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let first = dates.first, let last = dates.last {
                Text(first.formatted(.dateTime.month(.abbreviated).day()) + " – " + last.formatted(.dateTime.month(.abbreviated).day())).font(.subheadline.weight(.semibold))
            }
            // Accessibility text sizes use a list rather than compressing date buttons.
            if dynamicType.isAccessibilitySize || availableWidth < 345 {
                ForEach(dates, id: \.self) { date in
                    let count = counts[PlannerDates.dayKey(date), default: 0]
                    Button { selectedDay = date } label: {
                        HStack {
                            Circle().fill(shade(count)).frame(width: 18, height: 18)
                            Text(date.formatted(.dateTime.month().day()))
                            Spacer(minLength: 0)
                            Text("\(count)").monospacedDigit()
                        }.padding(.vertical, 5)
                    }.buttonStyle(.plain).accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(count) completed")
                }
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 4), count: 7), spacing: 4) {
                    ForEach(Array(dates.prefix(7)), id: \.self) { date in
                        Text(date.formatted(.dateTime.weekday(.narrow))).font(.caption2).foregroundStyle(.secondary)
                    }
                    ForEach(dates, id: \.self) { date in
                        let count = counts[PlannerDates.dayKey(date), default: 0]
                        let selected = calendar.isDate(date, inSameDayAs: selectedDay)
                        Button { selectedDay = date } label: {
                            VStack(spacing: 2) {
                                Text(date.formatted(.dateTime.day())).font(.caption.monospacedDigit())
                                Text(count == 0 ? "–" : "\(count)").font(.caption2.monospacedDigit())
                            }.frame(maxWidth: .infinity, minHeight: 44).padding(.vertical, 2)
                                .background(shade(count), in: RoundedRectangle(cornerRadius: 6))
                                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(selected ? Color.primary : Color.clear, lineWidth: 2) }
                        }.buttonStyle(.plain)
                            .accessibilityLabel("\(date.formatted(date: .complete, time: .omitted)), \(count) completed")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
