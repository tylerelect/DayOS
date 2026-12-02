import Foundation

/// Clip timed records to the selected local day and assign non-overlapping lanes.
public struct CalendarBlock: Sendable, Identifiable, Equatable {
    public let record: Record
    public let startMinute: Double
    public let endMinute: Double
    public let lane: Int
    public let laneCount: Int
    public var id: String { record.id }
}
public enum CalendarLayout {
    public static func blocks(_ records: [Record], day: Date, calendar: Calendar = .current) -> [CalendarBlock] {
        guard let interval = calendar.dateInterval(of: .day, for: day) else { return [] }
        let scale = 1440 / interval.duration
        let entries = records.compactMap { r -> (Record, Double, Double)? in
            guard !r.deleted, ["event", "task"].contains(r.kind), let a = PlannerDates.instant(r.start) else { return nil }
            let b = PlannerDates.instant(r.end) ?? a.addingTimeInterval(1800)
            guard b > a, a < interval.end, b > interval.start else { return nil }
            return (r, max(0, a.timeIntervalSince(interval.start) * scale), min(1440, b.timeIntervalSince(interval.start) * scale))
        }.sorted { ($0.1, $0.2, $0.0.id) < ($1.1, $1.2, $1.0.id) }
        var blocks: [CalendarBlock] = [], group: [(Record, Double, Double, Int)] = [], laneEnds: [Double] = []
        var groupEnd = -1.0
        func flush() {
            blocks += group.map { CalendarBlock(record: $0.0, startMinute: $0.1, endMinute: $0.2, lane: $0.3, laneCount: laneEnds.count) }
            group = []; laneEnds = []
        }
        for (r, a, b) in entries {
            if a >= groupEnd { flush() }
            let lane = laneEnds.firstIndex(where: { $0 <= a }) ?? laneEnds.count
            if lane == laneEnds.count { laneEnds.append(b) } else { laneEnds[lane] = b }
            group.append((r, a, b, lane)); groupEnd = max(a >= groupEnd ? b : groupEnd, b)
        }
        flush(); return blocks
    }
}
