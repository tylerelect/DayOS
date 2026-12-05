import SwiftUI
import DayCore

struct PlannerCalendar: View {
    let store: AppStore
    let edit: (Record) -> Void
    let move: (Record, Record) -> Void
    @State private var date = Date()
    @AppStorage("DayOS.calendarView") private var mode = "Month"
    @State private var width: CGFloat = 320
    @State private var deletion: Record?
    @Environment(\.dynamicTypeSize) private var dynamicType
    private let modes = ["Month", "Day", "2 days", "3 days", "Week", "List"]
    private var dayCount: Int {
        switch mode {
        case "Day": 1
        case "2 days": 2
        case "3 days": 3
        case "Week": 7
        default: 30
        }
    }
    private var calendar: Calendar { .current }
    private var profileRecords: [Record] { store.records.filter { store.profileIsVisible($0) } }
    private var days: [Date] {
        let start = calendar.startOfDay(for: date)
        if mode == "Month" {
            guard let interval = calendar.dateInterval(of: .month, for: date),
                  let week = calendar.dateInterval(of: .weekOfYear, for: interval.start),
                  let last = calendar.date(byAdding: .day, value: -1, to: interval.end),
                  let end = calendar.dateInterval(of: .weekOfYear, for: last)?.end else { return [] }
            let count = calendar.dateComponents([.day], from: week.start, to: end).day ?? 0
            return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: week.start) }
        }
        let first = mode == "Week" ? calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? start : start
        return (0..<dayCount).compactMap { calendar.date(byAdding: .day, value: $0, to: first) }
    }
    private func records(_ day: Date) -> [Record] {
        profileRecords.filter { PlannerDates.onDay($0, day: day) }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }
    private func step(_ direction: Int) {
        date = calendar.date(byAdding: mode == "Month" ? .month : .day, value: mode == "Month" ? direction : direction * dayCount, to: date) ?? date
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if width < 480 || dynamicType.isAccessibilitySize {
                    Picker("Calendar view", selection: $mode) { ForEach(modes, id: \.self) { Text($0) } }.pickerStyle(.menu)
                } else {
                    Picker("Calendar view", selection: $mode) { ForEach(modes, id: \.self) { Text($0) } }.pickerStyle(.segmented)
                }
                HStack {
                    Button("Previous", systemImage: "chevron.left") { step(-1) }.labelStyle(.iconOnly)
                    Spacer()
                    Text(mode == "Month" ? date.formatted(.dateTime.month(.wide).year()) : date.formatted(.dateTime.month(.abbreviated).day().year())).font(.headline)
                    Spacer()
                    Button("Next", systemImage: "chevron.right") { step(1) }.labelStyle(.iconOnly)
                    Button("Today") { date = Date() }
                }
                if mode == "Month" {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 3), count: 7), spacing: 4) {
                        ForEach(0..<7, id: \.self) { i in Text(calendar.veryShortStandaloneWeekdaySymbols[(calendar.firstWeekday - 1 + i) % 7]).font(.caption).foregroundStyle(.secondary) }
                        ForEach(days, id: \.self) { day in
                            let entries = records(day)
                            Button { date = day } label: {
                                VStack(spacing: 3) {
                                    Text(day.formatted(.dateTime.day())).font(.subheadline)
                                    Text(entries.isEmpty ? " " : "\(entries.count)").font(.caption2).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, minHeight: 44)
                                    .background(calendar.isDate(day, inSameDayAs: date) ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                                    .opacity(calendar.isDate(day, equalTo: date, toGranularity: .month) ? 1 : 0.5)
                            }.buttonStyle(.plain).accessibilityLabel("\(day.formatted(date: .complete, time: .omitted)), \(entries.count) items")
                        }
                    }
                    daySection(date)
                } else if mode != "List" {
                    CalendarTimeline(dates: days, records: profileRecords, edit: edit, move: move, delete: { deletion = $0 }, availableWidth: max(1, width - 32))
                    Text("Agenda & deadlines").font(.headline)
                    ForEach(days, id: \.self) { day in daySection(day) }
                } else {
                    // Agenda groups reflow into columns only when the window has room.
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), alignment: .top)], alignment: .leading, spacing: 12) {
                        ForEach(days, id: \.self) { day in
                            if mode != "List" || !records(day).isEmpty || calendar.isDate(day, inSameDayAs: date) { daySection(day) }
                        }
                    }
                }
            }.padding()
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .fullScreenCover(item: $deletion) { record in
            RecordDeleteConfirmation(record: record, cancel: { deletion = nil }) {
                guard store.canEditCurrent(record) else {
                    store.notice = "The record changed. Review it again before deleting."
                    deletion = nil
                    return
                }
                if store.edit(record.confirmedDeletion) { deletion = nil }
            }
        }
    }
    private func daySection(_ day: Date) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(day.formatted(.dateTime.weekday(.wide).month().day())).font(.headline)
            let entries = records(day)
            if entries.isEmpty { Text("No events or due tasks").font(.caption).foregroundStyle(.secondary) }
            ForEach(entries) { record in
                HStack(alignment: .top) {
                    if record.kind == "task" {
                        Button(record.done ? "Reopen" : "Complete", systemImage: record.done ? "checkmark.circle.fill" : "circle") { _ = store.toggleReminderCompletion(record) }.labelStyle(.iconOnly).buttonStyle(.plain)
                    } else { Image(systemName: "calendar").foregroundStyle(.secondary) }
                    VStack(alignment: .leading) {
                        Text(record.title).strikethrough(record.done)
                        if record.kind == "task", let priority = record.priorityLabel { Text(priority).font(.caption).foregroundStyle(.secondary) }
                        if record.kind == "event", let profile = record.profile, !profile.isEmpty {
                            Text(profile).font(.caption).foregroundStyle(.secondary)
                        }
                        if PlannerDates.isAllDay(record) { Text("All day").font(.caption).foregroundStyle(.secondary) }
                        else if let start = PlannerDates.instant(record.start) { Text(start.formatted(date: .omitted, time: .shortened) + (PlannerDates.instant(record.end).map { " – " + $0.formatted(date: .omitted, time: .shortened) } ?? "")).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer(minLength: 0)
                    if record.kind == "event" && store.canEditCurrent(record) { Button("Move", systemImage: "arrow.right.circle") { store.postponeID = record.id }.labelStyle(.iconOnly) }
                    Button("Edit", systemImage: "pencil") { edit(record) }.labelStyle(.iconOnly)
                }
                .contentShape(Rectangle())
                .simultaneousGesture(DragGesture(minimumDistance: 25).onEnded { value in
                    if value.startLocation.x >= width - 34, trailingDeleteSwipe(value.translation) { deletion = record }
                })
            }
            AdaptiveActions {
                Button("Add task", systemImage: "plus") { edit(Record(kind: "task", title: "", due: PlannerDates.dayKey(day))) }.font(.caption)
                Button("Add event", systemImage: "calendar.badge.plus") {
                    let a = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: day) ?? day
                    edit(Record(kind: "event", title: "", start: a.ISO8601Format(), end: a.addingTimeInterval(3600).ISO8601Format()))
                }.font(.caption)
            }
        }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(.quaternary.opacity(0.25), in: RoundedRectangle(cornerRadius: 12))
    }

    private func trailingDeleteSwipe(_ translation: CGSize) -> Bool {
        translation.width < -70 && abs(translation.width) > abs(translation.height) * 1.5
    }
}
