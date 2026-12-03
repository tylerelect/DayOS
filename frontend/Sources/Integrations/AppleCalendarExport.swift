import Foundation
import EventKit
import Observation
import DayCore

@MainActor @Observable
final class AppleCalendarExport {
    private let eventStore = EKEventStore()
    private var busy = false
    private(set) var status = "Apple Calendar writing is off"

    func refresh(store: AppStore) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        guard store.calendarWritesEnabled else { status = "Apple Calendar writing is off"; return }
        guard store.state.recoveryRequired != true else { status = "Paused for workspace recovery"; return }
        let workspace = store.workspaceVersion
        do {
            guard try await eventStore.requestFullAccessToEvents() else { status = "Calendar access denied"; return }
            guard !Task.isCancelled, workspace == store.workspaceVersion, store.calendarWritesEnabled,
                  store.state.recoveryRequired != true, !store.syncing else { return }
            let calendars = eventStore.calendars(for: .event).filter { $0.title == "DayOS" && $0.allowsContentModifications }
            guard calendars.count == 1, let calendar = calendars.first else { status = "Create exactly one writable DayOS calendar"; return }
            let blocked = Set(store.unresolved.flatMap { [$0.local.id, $0.server.id] })
            var count = 0
            var issue: String?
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
                let linkedByID = record.appleLink.flatMap { eventStore.event(withIdentifier: $0) }
                    .flatMap { $0.calendar.calendarIdentifier == calendar.calendarIdentifier && $0.url == url ? $0 : nil }
                let predicate = eventStore.predicateForEvents(withStart: rangeStart, end: rangeEnd, calendars: [calendar])
                let linkedByURL = eventStore.events(matching: predicate).filter { $0.url == url }
                let identities = Set(linkedByURL.map(\.calendarItemIdentifier))
                guard identities.count <= 1 else { status = "Duplicate DayOS links; resolve in Calendar before syncing"; return }
                if record.appleLink != nil && linkedByID == nil && linkedByURL.isEmpty { status = "Linked calendar copy unavailable"; return }
                let existing = linkedByID ?? linkedByURL.first
                let allDay = record.allDay == true || (record.kind == "task" && record.start.isEmpty && !record.due.isEmpty)
                let desired = fingerprint(title: record.title, notes: record.body, start: start, end: end, allDay: allDay, rules: rules)
                let event = existing ?? EKEvent(eventStore: eventStore)
                let observed = existing.map(fingerprint)
                if let observed, observed != desired, observed != record.appleCopyBaseline {
                    issue = "Calendar copy changed in Apple: " + record.title
                    continue
                }
                if observed != desired {
                    let recurring = event.hasRecurrenceRules || rules != nil
                    event.calendar = calendar
                    event.title = record.title
                    event.notes = record.body
                    event.url = url
                    event.isAllDay = allDay
                    event.startDate = start
                    event.endDate = end
                    event.recurrenceRules = rules
                    try eventStore.save(event, span: recurring ? .futureEvents : .thisEvent, commit: true)
                }
                let updated = fingerprint(event)
                if record.appleLink != event.eventIdentifier || record.appleCopyBaseline != updated {
                    record.appleLink = event.eventIdentifier
                    record.appleCopyBaseline = updated
                    try store.persistEdit(record)
                }
                count += 1
            }
            for var record in store.state.allRecords where record.deleted && ["event", "task"].contains(record.kind) && !blocked.contains(record.id) {
                if !store.endpoint.isEmpty && (!store.connected || store.state.pending.contains(where: { $0.record.id == record.id })) { continue }
                guard record.appleDeleteRequested == true, record.appleIssue == nil,
                      record.appleBaseline == nil || record.appleOriginalRemoved == true,
                      let event = record.appleLink.flatMap({ eventStore.event(withIdentifier: $0) }),
                      event.calendar.calendarIdentifier == calendar.calendarIdentifier,
                      event.url == URL(string: "dayos://event/\(record.id)") else { continue }
                guard record.appleCopyBaseline == fingerprint(event) else {
                    issue = "Review the changed Calendar copy before deleting: " + record.title
                    continue
                }
                try eventStore.remove(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent, commit: true)
                record.appleDeleteRequested = nil
                record.appleDeleteSeries = nil
                record.appleApproved = nil
                record.appleLink = nil
                try store.persistEdit(record)
            }
            status = issue ?? "Synced \(count) approved event(s) to the DayOS calendar"
        } catch { status = "Calendar sync unavailable: \(error.localizedDescription)" }
    }

    private func fingerprint(_ event: EKEvent) -> String {
        fingerprint(title: event.title ?? "", notes: event.notes ?? "", start: event.startDate, end: event.endDate, allDay: event.isAllDay, rules: event.recurrenceRules)
    }

    private func fingerprint(title: String, notes: String, start: Date, end: Date, allDay: Bool, rules: [EKRecurrenceRule]?) -> String {
        let fields = [title, notes, start.ISO8601Format(), end.ISO8601Format(), String(allDay)] + (rules ?? []).map {
            let days = ($0.daysOfTheWeek ?? []).map { "\($0.dayOfTheWeek.rawValue):\($0.weekNumber)" }.sorted().joined(separator: ",")
            let months = ($0.daysOfTheMonth ?? []).map(\.stringValue).sorted().joined(separator: ",")
            return "\($0.frequency.rawValue)|\($0.interval)|\(days)|\(months)"
        }
        let encoded = fields.map { "\($0.utf8.count):" + $0 }.joined()
        return Capture.stableID("copy", encoded)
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
