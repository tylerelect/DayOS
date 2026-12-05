import SwiftUI
import DayCore

struct CalendarTimeline: View {
    let dates: [Date]
    let records: [Record]
    let edit: (Record) -> Void
    /// Drag result: (saved original, moved draft). The editor compares against the original, not the moved copy.
    let move: (Record, Record) -> Void
    let delete: (Record) -> Void
    let availableWidth: CGFloat
    private let hourHeight: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var dynamicType
    private var gutter: CGFloat { 52 }
    private var columnWidth: CGFloat {
        let fitted = (availableWidth - gutter) / CGFloat(max(1, dates.count))
        return max(dynamicType.isAccessibilitySize ? 128 : 1, fitted)
    }
    private var compact: Bool { columnWidth < 128 || (availableWidth < 480 && dates.count > 1 && !dynamicType.isAccessibilitySize) }
    private func allDay(_ day: Date) -> [Record] { records.filter { PlannerDates.isAllDay($0) && PlannerDates.onDay($0, day: day) } }
    private var allDayHeight: CGFloat { CGFloat(max(1, dates.map { allDay($0).count }.max() ?? 1)) * 30 + 8 }
    private func dragged(_ record: Record, by translation: CGSize) {
        guard !record.deleted, record.purged != true, !record.done, record.kind == "event" || record.kind == "task" else { return }
        let dayOffset = Int((translation.width / columnWidth).rounded())
        if PlannerDates.isAllDay(record) {
            guard record.kind == "event", dayOffset != 0,
                  let start = PlannerDates.calendarInstant(record.start), let end = PlannerDates.calendarInstant(record.end),
                  let movedStart = Calendar.current.date(byAdding: .day, value: dayOffset, to: start),
                  let movedEnd = Calendar.current.date(byAdding: .day, value: dayOffset, to: end) else { return }
            var moved = record
            moved.start = PlannerDates.dayKey(movedStart)
            moved.end = PlannerDates.dayKey(movedEnd)
            move(record, moved)
            return
        }
        guard
              let start = PlannerDates.instant(record.start), let end = PlannerDates.instant(record.end), end > start else { return }
        let minuteOffset = Int((translation.height / hourHeight * 60 / 15).rounded()) * 15
        guard dayOffset != 0 || minuteOffset != 0,
              let movedStart = Calendar.current.date(byAdding: .day, value: dayOffset, to: start)?.addingTimeInterval(TimeInterval(minuteOffset * 60)) else { return }
        var moved = record
        moved.start = movedStart.ISO8601Format()
        moved.end = movedStart.addingTimeInterval(end.timeIntervalSince(start)).ISO8601Format()
        move(record, moved)
    }
    private func handleDrag(_ record: Record, _ value: DragGesture.Value, width: CGFloat) {
        let translation = value.translation
        if value.startLocation.x >= width - 34, translation.width < -70,
           abs(translation.width) > abs(translation.height) * 1.5 {
            delete(record)
        } else {
            dragged(record, by: translation)
        }
    }
    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    Color.clear.frame(height: 44)
                    Text("All day").font(.caption2).foregroundStyle(.secondary).frame(height: allDayHeight)
                    ForEach(0..<24, id: \.self) { h in
                        Text("\(h % 12 == 0 ? 12 : h % 12) \(h < 12 ? "AM" : "PM")").font(.caption2).foregroundStyle(.secondary).frame(height: hourHeight, alignment: .top)
                    }
                }.frame(width: gutter)
                ForEach(dates, id: \.self) { day in
                    VStack(spacing: 0) {
                        VStack(spacing: 1) {
                            if columnWidth < 80 {
                                Text(day.formatted(.dateTime.weekday(.abbreviated))).font(.caption2)
                                Text(day.formatted(.dateTime.day())).font(.caption.weight(.semibold))
                            } else {
                                Text(day.formatted(.dateTime.weekday(.abbreviated).day())).font((compact ? Font.caption : .subheadline).weight(.semibold))
                            }
                        }
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                        .frame(width: columnWidth, height: 44)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                        VStack(spacing: 3) {
                            ForEach(allDay(day)) { record in
                                Button { edit(record) } label: {
                                    Text(record.title).font(compact ? .caption2 : .caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(4)
                                        .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                                }.buttonStyle(.plain).frame(height: 27)
                                    .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { handleDrag(record, $0, width: columnWidth - 8) })
                                    .accessibilityHint(record.kind == "event" ? "Drag horizontally to move this event" : "")
                            }
                            Spacer(minLength: 0)
                        }.padding(4).frame(height: allDayHeight, alignment: .top)
                        ZStack(alignment: .topLeading) {
                            VStack(spacing: 0) { ForEach(0..<24, id: \.self) { _ in Rectangle().fill(Color.secondary.opacity(0.15)).frame(height: 1); Color.clear.frame(height: hourHeight - 1) } }
                            ForEach(CalendarLayout.blocks(records, day: day)) { block in
                                let width = max(1, (columnWidth - 4) / CGFloat(max(1, block.laneCount)))
                                let h = max(1, CGFloat(block.endMinute - block.startMinute) / 60 * hourHeight)
                                Button {
                                    edit(block.record)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(block.record.title).font((compact ? Font.caption2 : .caption).weight(.medium)).lineLimit(2).strikethrough(block.record.done)
                                        if block.record.kind == "task", let priority = block.record.priorityLabel, h >= 48 { Text(priority).font(.caption2).lineLimit(1) }
                                        if width >= 72, h >= 38, let a = PlannerDates.instant(block.record.start) { Text(a.formatted(date: .omitted, time: .shortened)).font(.caption2).lineLimit(1) }
                                    }.padding(3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .background((block.record.kind == "task" ? Color.accentColor : Color.secondary).opacity(0.23), in: RoundedRectangle(cornerRadius: 5))
                                        .clipped()
                                }.buttonStyle(.plain)
                                .simultaneousGesture(DragGesture(minimumDistance: 12).onEnded { handleDrag(block.record, $0, width: max(1, width - 2)) })
                                .frame(width: max(1, width - 2), height: h)
                                .offset(x: 2 + CGFloat(block.lane) * width, y: CGFloat(block.startMinute) / 60 * hourHeight)
                                .accessibilityLabel(block.record.title + ", " + block.record.kind)
                                .accessibilityValue(PlannerDates.instant(block.record.start)?.formatted(date: .omitted, time: .shortened) ?? "")
                                .accessibilityHint("Drag to move this item in 15 minute steps")
                            }
                            if Calendar.current.isDate(day, inSameDayAs: context.date) {
                                let components = Calendar.current.dateComponents([.hour, .minute], from: context.date)
                                let minute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
                                Rectangle().fill(Color.red).frame(height: 2)
                                    .offset(y: CGFloat(minute) / 60 * hourHeight)
                                    .allowsHitTesting(false)
                                    .accessibilityLabel("Current time, \(context.date.formatted(date: .omitted, time: .shortened))")
                            }
                        }.frame(width: columnWidth, height: 24 * hourHeight).border(Color.secondary.opacity(0.12), width: 1)
                    }.frame(width: columnWidth)
                }
            }
        }
        .accessibilityLabel("Hourly calendar")
        }
    }
}
