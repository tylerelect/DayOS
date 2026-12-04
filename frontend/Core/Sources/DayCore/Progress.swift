import Foundation

public enum PlannerDates {
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    public static func instant(_ value: String) -> Date? {
        (try? Date(value, strategy: .iso8601)) ?? (try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
    }
    public static func calendarInstant(_ value: String, calendar: Calendar = .current) -> Date? {
        if value.count == 10, let date = try? Date(value, strategy: Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day().dateSeparator(.dash)), dayKey(date, calendar: calendar) == value { return date }
        return instant(value)
    }
    public static func display(_ value: String, dateOnly: Bool = false) -> String {
        guard !value.isEmpty else { return "Not set" }
        guard let date = calendarInstant(value) else { return "Invalid date" }
        return date.formatted(date: .abbreviated, time: dateOnly || value.count == 10 ? .omitted : .shortened)
    }
    public static func isAllDay(_ r: Record, calendar: Calendar = .current) -> Bool {
        guard r.kind == "event" else { return false }
        if let flag = r.allDay { return flag }
        guard let a = calendarInstant(r.start, calendar: calendar), let b = calendarInstant(r.end, calendar: calendar) else { return false }
        return b > a && a == calendar.startOfDay(for: a) && b == calendar.startOfDay(for: b)
    }
    public static func onDay(_ record: Record, day: Date, calendar: Calendar = .current) -> Bool {
        guard !record.deleted else { return false }
        if record.kind == "task" && record.due == dayKey(day, calendar: calendar) { return true }
        guard ["event", "task"].contains(record.kind), let start = calendarInstant(record.start, calendar: calendar), let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        let end = calendarInstant(record.end, calendar: calendar) ?? start
        return end > start ? start < interval.end && end > interval.start : interval.contains(start)
    }
    public static func followUp(_ record: Record, calendar: Calendar = .current) -> Date? {
        guard record.kind == "task", !record.done, !record.deleted else { return nil }
        let followUp: Date?
        if let end = instant(record.end) { followUp = end }
        else if let start = instant(record.start) { followUp = start.addingTimeInterval(Double(max(1, record.estimatedMinutes ?? 60)) * 60) }
        else if !record.due.isEmpty, let day = try? Date(record.due, strategy: Date.ISO8601FormatStyle(timeZone: calendar.timeZone).year().month().day().dateSeparator(.dash)) {
            followUp = calendar.date(bySettingHour: 18, minute: 0, second: 0, of: day)
        } else { followUp = instant(record.created)?.addingTimeInterval(86400) }
        return record.reminderSnoozedUntil.flatMap(instant) ?? followUp
    }
    public static func overlaps(_ records: [Record], excluding id: String, start: Date, end: Date) -> [Record] {
        records.filter { r in
            guard r.id != id, !r.deleted, !r.done, ["task", "event"].contains(r.kind), !isAllDay(r), let a = instant(r.start), let b = instant(r.end) else { return false }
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
