import Foundation

/// Shared snapshot stored on the managed reminder. Minute precision matches Reminders UI.
public struct ReminderProjection: Codable, Equatable, Sendable {
    public var done: Bool
    public var minute: Int64?
    /// Snooze is separate from the task's scheduled follow-up time.
    public var snoozeMinute: Int64? = nil
    public init(done: Bool, date: Date?) {
        self.done = done
        minute = date.map { Int64(floor($0.timeIntervalSince1970 / 60)) }
    }
    public init(done: Bool, date: Date?, snoozedUntil: Date?) {
        self.init(done: done, date: date)
        snoozeMinute = snoozedUntil.map { Int64(floor($0.timeIntervalSince1970 / 60)) }
    }
    public var date: Date? { minute.map { Date(timeIntervalSince1970: Double($0) * 60) } }
    public init(_ record: Record) {
        var task = record; task.done = false; task.reminderSnoozedUntil = nil
        let snooze = Self.snoozeDate(record.reminderSnoozedUntil)
        self.init(done: record.done, date: record.kind == "event" ? PlannerDates.calendarInstant(record.start) : PlannerDates.followUp(task), snoozedUntil: snooze)
    }
    private static func snoozeDate(_ value: String?) -> Date? {
        guard let value, !value.isEmpty else { return nil }
        return PlannerDates.instant(value)
    }
}

public struct ReminderLink: Equatable, Sendable {
    public var id: String
    public var baseline: ReminderProjection
    public var hasSnoozeBaseline: Bool
    public init(id: String, baseline: ReminderProjection) { self.id = id; self.baseline = baseline; hasSnoozeBaseline = true }
    public var url: URL? {
        if let snooze = baseline.snoozeMinute, !(-100_000_000...100_000_000).contains(snooze) { return nil }
        var c = URLComponents(); c.scheme = "dayos-reminder"; c.host = "task"
        c.queryItems = [.init(name: "id", value: id), .init(name: "done", value: baseline.done ? "1" : "0"), .init(name: "minute", value: baseline.minute.map(String.init) ?? "none")]
        c.path = "/v2/snooze/" + (baseline.snoozeMinute.map(String.init) ?? "none")
        return c.url
    }
    public init?(url: URL?) {
        guard let url, let c = URLComponents(url: url, resolvingAgainstBaseURL: false), c.scheme == "dayos-reminder", c.host == "task",
              let items = c.queryItems, items.count == 3,
              Set(items.map(\.name)) == ["id", "done", "minute"],
              let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty,
              let done = items.first(where: { $0.name == "done" })?.value, ["0", "1"].contains(done),
              let minute = items.first(where: { $0.name == "minute" })?.value else { return nil }
        if minute != "none" {
            guard let n = Int64(minute), (-100_000_000...100_000_000).contains(n) else { return nil }
            baseline = ReminderProjection(done: done == "1", date: Date(timeIntervalSince1970: Double(n) * 60))
        } else { baseline = ReminderProjection(done: done == "1", date: nil) }
        if !c.path.isEmpty {
            let parts = c.path.split(separator: "/")
            guard parts.count == 3, parts[0] == "v2", parts[1] == "snooze" else { return nil }
            hasSnoozeBaseline = true
            let snooze = String(parts[2])
            if snooze != "none" {
                guard let n = Int64(snooze), (-100_000_000...100_000_000).contains(n) else { return nil }
                baseline.snoozeMinute = n
            }
        } else {
            hasSnoozeBaseline = false
        }
        self.id = id
    }
    public enum Merge: Equatable, Sendable { case merged(ReminderProjection), conflict }
    public enum AlarmSnooze: Equatable, Sendable { case snooze(Int64?), unsupported }
    /// Legacy links may identify a canonical scheduled alarm, but cannot prove that a divergent alarm is a snooze.
    public func snoozeFromAlarm(alarmMinute: Int64?, scheduleMinute: Int64?) -> AlarmSnooze {
        guard let alarmMinute else {
            return scheduleMinute == nil ? .snooze(nil) : .unsupported
        }
        if hasSnoozeBaseline, alarmMinute == (baseline.snoozeMinute ?? baseline.minute) { return .snooze(baseline.snoozeMinute) }
        if alarmMinute == scheduleMinute { return .snooze(nil) }
        guard hasSnoozeBaseline else { return .unsupported }
        return .snooze(alarmMinute)
    }
    /// Merge independent changes; never silently resolve simultaneous incompatible date changes.
    public func merge(dayOS: ReminderProjection, apple: ReminderProjection) -> Merge {
        func field<T: Equatable>(_ old: T, _ local: T, _ remote: T) -> T? {
            if local == remote || remote == old { return local }
            if local == old { return remote }
            return nil
        }
        guard let done = field(baseline.done, dayOS.done, apple.done),
              let minute = field(baseline.minute, dayOS.minute, apple.minute),
              let snoozeMinute = field(baseline.snoozeMinute, dayOS.snoozeMinute, apple.snoozeMinute) else { return .conflict }
        // Removing a reminder date is ambiguous: do not erase a deadline or schedule.
        if minute == nil && dayOS.minute != nil { return .conflict }
        var result = dayOS; result.done = done; result.minute = minute; result.snoozeMinute = snoozeMinute
        return .merged(result)
    }
    /// Postponing a Reminders due date moves the work session, preserving duration and academic deadline.
    public static func apply(_ projection: ReminderProjection, to record: Record) -> Record {
        var r = record; r.done = projection.done
        r.reminderSnoozedUntil = projection.snoozeMinute.map { Date(timeIntervalSince1970: Double($0) * 60).ISO8601Format() } ?? ""
        if projection.minute != ReminderProjection(record).minute, let end = projection.date {
            var original = record; original.done = false; original.reminderSnoozedUntil = nil
            let oldEnd = PlannerDates.instant(record.end) ?? PlannerDates.followUp(original)
            let duration: TimeInterval
            if let start = PlannerDates.instant(record.start), let oldEnd, oldEnd > start { duration = oldEnd.timeIntervalSince(start) }
            else { duration = Double(max(1, record.estimatedMinutes ?? 60)) * 60 }
            if record.kind == "event" {
                if PlannerDates.isAllDay(record), let oldStart = PlannerDates.calendarInstant(record.start), let oldEnd = PlannerDates.calendarInstant(record.end) {
                    let calendar = Calendar.current
                    let days = max(1, calendar.dateComponents([.day], from: oldStart, to: oldEnd).day ?? 1)
                    r.start = PlannerDates.dayKey(end)
                    r.end = PlannerDates.dayKey(calendar.date(byAdding: .day, value: days, to: end) ?? end.addingTimeInterval(86400))
                    r.allDay = true
                } else { r.start = end.ISO8601Format(); r.end = end.addingTimeInterval(duration).ISO8601Format() }
            } else {
                r.start = end.addingTimeInterval(-duration).ISO8601Format(); r.end = end.ISO8601Format()
            }
        }
        return r
    }
}
