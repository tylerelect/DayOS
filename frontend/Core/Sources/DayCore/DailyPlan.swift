import Foundation

/// A factual, live plan. No model output is needed to determine dates or completion.
public struct DailyPlan: Sendable {
    public let overdue: [Record]
    public let dueToday: [Record]
    public let scheduled: [Record]
    public let remainingEvents: [Record]
    public init(records: [Record], now: Date = Date(), calendar: Calendar = .current) {
        let day = PlannerDates.dayKey(now, calendar: calendar)
        let tasks = records.filter { $0.kind == "task" && !$0.deleted && !$0.done }.sorted { ($0.due.isEmpty ? "9999" : $0.due, $0.priorityRank, $0.title, $0.id) < ($1.due.isEmpty ? "9999" : $1.due, $1.priorityRank, $1.title, $1.id) }
        overdue = tasks.filter { !$0.due.isEmpty && $0.due < day }
        dueToday = tasks.filter { $0.due == day }
        scheduled = tasks.filter { PlannerDates.instant($0.start) != nil && PlannerDates.onDay($0, day: now, calendar: calendar) && ($0.due.isEmpty || $0.due > day) }
        remainingEvents = records.filter { r in
            guard r.kind == "event", PlannerDates.onDay(r, day: now, calendar: calendar) else { return false }
            return PlannerDates.isAllDay(r, calendar: calendar) || (PlannerDates.instant(r.end) ?? PlannerDates.instant(r.start) ?? .distantPast) >= now
        }.sorted { ($0.start, $0.title) < ($1.start, $1.title) }
    }
}
