import Foundation

public enum PlannerDates {
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public static func instant(_ value: String) -> Date? {
        (try? Date(value, strategy: .iso8601)) ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
    public static func onDay(_ record: Record, day: Date, calendar: Calendar = .current) -> Bool {
        guard !record.deleted else { return false }
        if record.kind == "task" && record.due == dayKey(day, calendar: calendar) { return true }
        guard ["event", "task"].contains(record.kind), let start = instant(record.start), let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        let end = instant(record.end) ?? start
        return end > start ? start < interval.end && end > interval.start : interval.contains(start)
    }
    public static func followUp(_ record: Record, calendar: Calendar = .current) -> Date? {
        guard record.kind == "task", !record.done, !record.deleted else { return nil }
        if let end = instant(record.end) { return end }
        if let start = instant(record.start) { return start.addingTimeInterval(Double(max(1, record.estimatedMinutes ?? 60)) * 60) }
        if !record.due.isEmpty, let day = try? Date(record.due, strategy: Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day().dateSeparator(.dash)) {
            return calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day)
        }
        return instant(record.created)?.addingTimeInterval(86400)
    }
    public static func overlaps(_ records: [Record], excluding id: String, start: Date, end: Date) -> [Record] {
        records.filter { r in
            guard r.id != id, !r.deleted, !r.done, ["task", "event"].contains(r.kind), let a = instant(r.start), let b = instant(r.end) else { return false }
            return a < end && b > start
        }
    }
    /// 84 consecutive local calendar dates ending today, including across DST.
    public static func activityDays(ending date: Date, calendar: Calendar = .current) -> [Date] {
        let end = calendar.startOfDay(for: date)
        return (0..<84).compactMap { calendar.date(byAdding: .day, value: $0 - 83, to: end) }
    }
    public static func completions(_ records: [Record], calendar: Calendar = .current) -> [String: Int] {
        var result: [String: Int] = [:]
        for r in records where r.kind == "task" && r.done && !r.deleted {
            if let stamp = r.completedAt, let date = instant(stamp) { result[dayKey(date, calendar: calendar), default: 0] += 1 }
        }
        return result
    }
}
