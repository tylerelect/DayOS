import SwiftUI
import DayCore

struct CalendarTimeline: View {
    let dates: [Date]
    let records: [Record]
    let edit: (Record) -> Void
    let availableWidth: CGFloat
    private let hourHeight: CGFloat = 56
    private let gutter: CGFloat = 52
    private var columnWidth: CGFloat { max(dates.count == 1 ? 200 : 128, (availableWidth - gutter - 10) / CGFloat(max(1, dates.count))) }
    private func allDay(_ day: Date) -> [Record] { records.filter { PlannerDates.isAllDay($0) && PlannerDates.onDay($0, day: day) } }
    private var allDayHeight: CGFloat { CGFloat(max(1, dates.map { allDay($0).count }.max() ?? 1)) * 30 + 8 }
    var body: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .trailing, spacing: 0) {
                    Color.clear.frame(height: 44)
                    Text("All day").font(.caption2).foregroundStyle(.secondary).frame(height: allDayHeight)
                    ForEach(0..<24, id: \.self) { h in
                        Text(String(format: "%02d:00", h)).font(.caption2).foregroundStyle(.secondary).frame(height: hourHeight, alignment: .top)
                    }
                }.frame(width: gutter)
                ForEach(dates, id: \.self) { day in
                    VStack(spacing: 0) {
                        Text(day.formatted(.dateTime.weekday(.abbreviated).day())).font(.subheadline.weight(.semibold)).frame(height: 44)
                        VStack(spacing: 3) {
                            ForEach(allDay(day)) { record in
                                Button { edit(record) } label: {
                                    Text(record.title).font(.caption).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(4)
                                        .background(Color.secondary.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                                }.buttonStyle(.plain).frame(height: 27)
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
                                        Text(block.record.title).font(.caption.weight(.medium)).lineLimit(2).strikethrough(block.record.done)
                                        if h >= 38, let a = PlannerDates.instant(block.record.start) { Text(a.formatted(date: .omitted, time: .shortened)).font(.caption2).lineLimit(1) }
                                    }.padding(3).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                        .background((block.record.kind == "task" ? Color.accentColor : Color.secondary).opacity(0.23), in: RoundedRectangle(cornerRadius: 5))
                                        .clipped()
                                }.buttonStyle(.plain)
                                .frame(width: max(1, width - 2), height: h)
                                .offset(x: 2 + CGFloat(block.lane) * width, y: CGFloat(block.startMinute) / 60 * hourHeight)
                                .accessibilityLabel(block.record.title + ", " + block.record.kind)
                            }
                        }.frame(width: columnWidth, height: 24 * hourHeight).border(Color.secondary.opacity(0.12), width: 1)
                    }.frame(width: columnWidth)
                }
            }
        }
        .accessibilityLabel("Hourly calendar. Scroll horizontally for more days.")
    }
}
