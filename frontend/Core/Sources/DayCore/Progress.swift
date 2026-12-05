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
        guard !record.deleted, record.purged != true else { return false }
        if record.kind == "task" && record.due == dayKey(day, calendar: calendar) { return true }
        guard let scheduled = scheduledInterval(record, calendar: calendar), let interval = calendar.dateInterval(of: .day, for: day) else { return false }
        return scheduled.start < interval.end && scheduled.end > interval.start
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
    /// Editor rule when the user picks a new task start: keep the current positive duration
    /// (for example 1.5 h), otherwise 30 minutes. Elapsed time, so midnight and DST carry correctly.
    public static func endAfterMovingStart(oldStart: Date, oldEnd: Date, newStart: Date) -> Date {
        newStart.addingTimeInterval(oldEnd > oldStart ? oldEnd.timeIntervalSince(oldStart) : 30 * 60)
    }
    /// A real scheduled interval, including civil all-day ranges. A missing task end
    /// inherits a positive estimate (or 60 minutes); an invalid explicit end does not.
    public static func scheduledInterval(_ r: Record, calendar: Calendar = .current) -> DateInterval? {
        guard !r.deleted, r.purged != true, ["task", "event"].contains(r.kind) else { return nil }
        let allDay = isAllDay(r, calendar: calendar)
        guard let a = allDay ? calendarInstant(r.start, calendar: calendar) : instant(r.start) else { return nil }
        let b: Date?
        if r.end.isEmpty && r.kind == "task" {
            let estimate = r.estimatedMinutes ?? 60
            b = a.addingTimeInterval(Double((1...525600).contains(estimate) ? estimate : 60) * 60)
        } else { b = allDay ? calendarInstant(r.end, calendar: calendar) : instant(r.end) }
        guard let b, b > a else { return nil }
        return DateInterval(start: a, end: b)
    }
    public static func overlaps(_ records: [Record], excluding id: String, start: Date, end: Date, calendar: Calendar = .current) -> [Record] {
        guard end > start else { return [] }
        return records.compactMap { r -> (Record, Date)? in
            guard r.id != id, !(r.kind == "task" && r.done), let interval = scheduledInterval(r, calendar: calendar), interval.start < end, interval.end > start else { return nil }
            return (r, max(interval.start, start))
        }.sorted { ($0.1, $0.0.id) < ($1.1, $1.0.id) }.map { $0.0 }
    }
    /// One overlapping record with its exact intersection, for review before save.
    public struct OverlapDetail: Sendable, Equatable, Identifiable {
        public let record: Record
        public let start: Date, end: Date
        public var id: String { record.id }
        public var shortID: String { String(record.id.prefix(8)) }
        public var allDay: Bool { PlannerDates.isAllDay(record) }
    }
    /// Same candidate and filtering as `overlaps`, plus each sorted intersection.
    public static func overlapDetails(_ records: [Record], excluding id: String, start: Date, end: Date, calendar: Calendar = .current) -> [OverlapDetail] {
        guard end > start else { return [] }
        return records.compactMap { r -> OverlapDetail? in
            guard r.id != id, !(r.kind == "task" && r.done), let interval = scheduledInterval(r, calendar: calendar), interval.start < end, interval.end > start else { return nil }
            return OverlapDetail(record: r, start: max(interval.start, start), end: min(interval.end, end))
        }.sorted { ($0.start, $0.record.id) < ($1.start, $1.record.id) }
    }
    /// Minutes and hours are elapsed; days use local calendar arithmetic across DST.
    public static func postponedDate(anchor: Date, amount: Int, unit: String, calendar: Calendar = .current) -> Date? {
        switch unit {
        case "Minutes" where (1...525600).contains(amount): return anchor.addingTimeInterval(Double(amount) * 60)
        case "Hours" where (1...8760).contains(amount): return anchor.addingTimeInterval(Double(amount) * 3600)
        case "Days" where (1...365).contains(amount): return calendar.date(byAdding: .day, value: amount, to: anchor)
        default: return nil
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
