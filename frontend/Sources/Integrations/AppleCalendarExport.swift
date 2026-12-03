import Foundation
import EventKit
import Observation
import DayCore

@MainActor @Observable
final class AppleCalendarExport {
    private let eventStore = EKEventStore()
    private(set) var status = "Apple Calendar writing is off"

    func refresh(store: AppStore) async {
        let hasPendingRemoval = store.state.allRecords.contains { $0.deleted && $0.appleLink != nil && ["event", "task"].contains($0.kind) }
        guard store.calendarWritesEnabled || hasPendingRemoval else { status = "Apple Calendar writing is off"; return }
        guard store.state.recoveryRequired != true else { status = "Paused for workspace recovery"; return }
        do {
            guard try await eventStore.requestFullAccessToEvents() else { status = "Calendar access denied"; return }
            let calendars = eventStore.calendars(for: .event).filter { $0.title == "DayOS" && $0.allowsContentModifications }
            guard calendars.count == 1, let calendar = calendars.first else { status = "Create exactly one writable DayOS calendar"; return }
            let blocked = Set(store.unresolved.flatMap { [$0.local.id, $0.server.id] })
            var count = 0
            for var record in store.state.allRecords where store.calendarWritesEnabled && (record.kind == "event" ? (record.appleTarget ?? "calendar") == "calendar" : record.kind == "task" && record.appleTarget == "calendar") && record.appleApproved == true && !record.deleted && !blocked.contains(record.id) {
                if !store.endpoint.isEmpty && (!store.connected || store.state.pending.contains(where: { $0.record.id == record.id })) { continue }
                let start = date(record.start) ?? (record.kind == "task" ? date(record.due).map { Calendar.current.startOfDay(for: $0) } : nil)
                let end = date(record.end) ?? (record.kind == "task" && record.start.isEmpty && !record.due.isEmpty ? start.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } : nil)
                guard let start, let end, end > start else { continue }
                let rules = Self.recurrenceRules(record.recurrence)
                guard record.recurrence?.isEmpty != false || rules != nil else { status = "Unsupported recurrence rule for \(record.title)"; continue }
                let url = URL(string: "dayos://event/\(record.id)")!
                let rangeStart = Calendar.current.date(byAdding: .year, value: -1, to: start) ?? start
                let rangeEnd = Calendar.current.date(byAdding: .year, value: 5, to: start) ?? end
                let linkedByID = record.appleLink.flatMap { eventStore.calendarItem(withIdentifier: $0) as? EKEvent }
                    .flatMap { $0.calendar.calendarIdentifier == calendar.calendarIdentifier ? $0 : nil }
                let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: [calendar])
                let linkedByURL = eventStore.events(matching: predicate).filter { $0.url == url }
                let identities = Set(linkedByURL.map(\.calendarItemIdentifier))
                guard identities.count <= 1 else { status = "Duplicate DayOS links; resolve in Calendar before syncing"; return }
                let event = linkedByID ?? linkedByURL.first ?? EKEvent(eventStore: eventStore)
                event.calendar = calendar
                event.title = record.title
                event.notes = record.body
                event.url = url
                event.isAllDay = record.allDay == true || (record.kind == "task" && record.start.isEmpty && !record.due.isEmpty)
                event.startDate = start
                event.endDate = end
                event.recurrenceRules = rules
                try eventStore.save(event, span: record.recurrence?.isEmpty == false ? .futureEvents : .thisEvent, commit: true)
                if record.appleLink != event.eventIdentifier {
                    record.appleLink = event.eventIdentifier
                    try store.persistEdit(record)
                }
                count += 1
            }
            for record in store.state.allRecords where record.deleted && ["event", "task"].contains(record.kind) && !blocked.contains(record.id) {
                if !store.endpoint.isEmpty && (!store.connected || store.state.pending.contains(where: { $0.record.id == record.id })) { continue }
                guard record.appleApproved == true, let event = record.appleLink.flatMap({ eventStore.calendarItem(withIdentifier: $0) as? EKEvent }),
                      event.calendar.calendarIdentifier == calendar.calendarIdentifier,
                      event.url == URL(string: "dayos://event/\(record.id)") else { continue }
                try eventStore.remove(event, span: record.recurrence?.isEmpty == false ? .futureEvents : .thisEvent, commit: true)
            }
            status = "Synced \(count) approved event(s) to the DayOS calendar"
        } catch { status = "Calendar sync unavailable: \(error.localizedDescription)" }
    }

    private func date(_ value: String) -> Date? {
        PlannerDates.calendarInstant(value)
    }

    static func recurrenceRules(_ value: String?) -> [EKRecurrenceRule]? {
        guard let value, !value.isEmpty else { return nil }
        var fields: [String: String] = [:]
        for item in value.split(separator: ";") {
            let parts = item.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, fields[parts[0]] == nil else { return nil }
            fields[parts[0]] = parts[1]
        }
        guard Set(fields.keys).isSubset(of: ["FREQ", "INTERVAL", "BYDAY", "BYMONTHDAY"]) else { return nil }
        let frequency: EKRecurrenceFrequency
        switch fields["FREQ"] {
        case "DAILY": frequency = .daily
        case "WEEKLY": frequency = .weekly
        case "MONTHLY": frequency = .monthly
        default: return nil
        }
        let weekdays = ["MO": EKWeekday.monday, "TU": .tuesday, "WE": .wednesday, "TH": .thursday, "FR": .friday, "SA": .saturday, "SU": .sunday]
        let byDay = fields["BYDAY"]?.split(separator: ",").compactMap { token -> EKRecurrenceDayOfWeek? in
            guard let day = weekdays[String(token)] else { return nil }
            return EKRecurrenceDayOfWeek(day)
        }
        if let value = fields["BYDAY"], byDay?.count != value.split(separator: ",").count { return nil }
        let interval = Int(fields["INTERVAL"] ?? "1") ?? 0
        guard (1...99).contains(interval) else { return nil }
        let monthDay = fields["BYMONTHDAY"].flatMap(Int.init)
        if fields["BYMONTHDAY"] != nil && (monthDay == nil || !(1...31).contains(monthDay!)) { return nil }
        let byMonthDay = monthDay.map { [NSNumber(value: $0)] }
        return [EKRecurrenceRule(recurrenceWith: frequency, interval: interval, daysOfTheWeek: byDay, daysOfTheMonth: byMonthDay, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)]
    }
}
