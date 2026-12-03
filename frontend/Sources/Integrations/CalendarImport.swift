import Foundation
import EventKit
import DayCore

@MainActor
final class CalendarImport {
    private let store = EKEventStore()
    func read() async throws -> [Record] {
        guard try await store.requestFullAccessToEvents() else { throw AppError(message: "Calendar access was not granted.") }
        let calendars = store.calendars(for: .event)
        let start = Calendar.current.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        let end = Calendar.current.date(byAdding: .day, value: 90, to: Date()) ?? Date()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        return store.events(matching: predicate).filter { $0.url?.scheme != "dayos" }.map { event in
            let source = "Calendar: \(event.calendar.source.title)/\(event.calendar.title)"
            let identifier = event.calendarItemExternalIdentifier.isEmpty ? event.calendarItemIdentifier : event.calendarItemExternalIdentifier
            // Keep the original optional representation so existing import IDs stay stable.
            let stableIdentifier = String(describing: identifier)
            let recurrence = event.occurrenceDate.map { "|" + $0.ISO8601Format() } ?? (event.hasRecurrenceRules ? "|" + event.startDate.ISO8601Format() : "")
            var record = Record(id: Capture.stableID("event", "\(source)|\(stableIdentifier)\(recurrence)"), kind: "event", title: String((event.title ?? "Untitled event").prefix(240)), body: String((event.notes ?? "").prefix(8000)), start: event.startDate.ISO8601Format(), end: event.endDate.ISO8601Format(), source: String(source.prefix(240)))
            record.allDay = event.isAllDay
            if event.isAllDay {
                var calendar = Calendar.current
                if let zone = event.timeZone { calendar.timeZone = zone }
                record.start = PlannerDates.dayKey(event.startDate, calendar: calendar)
                record.end = PlannerDates.dayKey(event.endDate, calendar: calendar)
                if record.end <= record.start, let next = calendar.date(byAdding: .day, value: 1, to: event.startDate) {
                    record.end = PlannerDates.dayKey(next, calendar: calendar)
                }
            }
            return record
        }
    }
}
