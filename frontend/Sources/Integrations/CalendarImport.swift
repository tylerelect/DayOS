import Foundation
import EventKit
import Observation
import DayCore

@MainActor @Observable
final class CalendarImport {
    private let store = EKEventStore()
    private var busy = false
    private(set) var missing: [Record] = []

    private func window(now: Date = Date()) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        return (calendar.date(byAdding: .day, value: -21, to: now) ?? now,
                calendar.date(byAdding: .year, value: 2, to: now) ?? now)
    }

    func refresh(_ app: AppStore) async throws {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let workspace = app.workspaceVersion
        missing = []
        guard try await store.requestFullAccessToEvents() else { throw AppError(message: "Calendar access was not granted.") }
        guard !Task.isCancelled, workspace == app.workspaceVersion, app.state.recoveryRequired != true else { return }
        let (items, absent) = scan(app)
        missing = absent

        var firstError: Error?
        var updatedSeries = false
        for matches in Dictionary(grouping: items, by: { $0.1.id }).values {
            try Task.checkCancellation()
            guard matches.count == 1, let (event, remote) = matches.first else {
                firstError = AppError(message: "Ambiguous Calendar identifiers. Matching events were skipped.")
                continue
            }
            // Do not use a truncated provider value as a reconciliation baseline.
            guard (event.title ?? "").utf8.count <= 1000, (event.notes ?? "").utf8.count <= 200000 else {
                firstError = firstError ?? AppError(message: "An Apple event exceeds DayOS text limits; it was left unchanged.")
                continue
            }
            do {
                try app.reconcileApple(remote, writer: app.originalCalendarWrites) { local in
                    guard event.calendar.allowsContentModifications else { throw AppError(message: "Read-only calendar: " + event.calendar.title) }
                    let span: EKSpan
                    if local.appleFutureEvents == true {
                        guard event.hasRecurrenceRules, !event.isDetached,
                              remote.appleRecurringEvent == true else {
                            throw AppError(message: "This-and-future edits require a recurring calendar event, not a detached occurrence.")
                        }
                        try ensureFutureOccurrencesAreUnchanged(event, except: remote.id, app: app)
                        span = .futureEvents
                    } else {
                        span = .thisEvent
                    }
                    if local.title != remote.title { event.title = local.title }
                    if local.body != remote.body { event.notes = local.body }
                    if local.start != remote.start || local.end != remote.end || local.allDay != remote.allDay {
                        var calendar = Calendar.current
                        if let zone = event.timeZone { calendar.timeZone = zone }
                        guard let start = PlannerDates.calendarInstant(local.start, calendar: calendar),
                              let end = PlannerDates.calendarInstant(local.end, calendar: calendar), end > start else {
                            throw AppError(message: "Review event dates for " + local.title)
                        }
                        event.isAllDay = local.allDay == true
                        event.startDate = start; event.endDate = end
                    }
                    try store.save(event, span: span)
                    // EventKit identifier lookup can return a different occurrence of a recurring series.
                    updatedSeries = span == .futureEvents
                    var projection = project(event)
                    projection.id = remote.id
                    return projection
                } remove: { _ in
                    guard event.calendar.allowsContentModifications else { throw AppError(message: "Read-only calendar: " + event.calendar.title) }
                    try store.remove(event, span: .thisEvent)
                }
            } catch { firstError = firstError ?? error }
            if updatedSeries { break }
        }
        if let firstError { throw firstError }
        missing = scan(app).1
    }

    private func scan(_ app: AppStore) -> ([(EKEvent, Record)], [Record]) {
        let calendars = store.calendars(for: .event)
        let (start, end) = window()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let originals = store.events(matching: predicate).filter { $0.url?.scheme != "dayos" }.map { ($0, project($0)) }
        let records = app.state.allRecords.filter { $0.kind == "event" }
        let byIdentity = Dictionary(grouping: records.filter { $0.appleIdentity != nil }, by: { $0.appleIdentity })
        let available = Set(calendars.map { Capture.stableID("container", $0.calendarIdentifier) })
        let present = Set(originals.map { $0.1.id })
        let observed = Dictionary(grouping: originals, by: { $0.1.appleIdentity })
        let items = originals.compactMap { event, source -> (EKEvent, Record)? in
            var source = source
            let siblings = observed[source.appleIdentity] ?? []
            let sameCalendar = siblings.filter { $0.1.appleContainer == source.appleContainer }
            guard sameCalendar.count == 1 else { return nil }
            let previous = byIdentity[source.appleIdentity] ?? []
            if previous.contains(where: { $0.id == source.id }) { return (event, source) }
            let matches = previous.filter { $0.appleContainer == source.appleContainer }
            // The same provider ID can appear in multiple calendars. Reuse a record only within its existing calendar.
            if let existing = matches.first, matches.count == 1 { source.id = existing.id }
            else if !matches.isEmpty { return nil }
            return (event, source)
        }
        let absent = records.filter { record in
            !record.deleted && record.appleBaseline != nil && record.appleIdentity != nil &&
            available.contains(record.appleContainer ?? "") && !present.contains(record.id) &&
            observed[record.appleIdentity] == nil &&
            (PlannerDates.calendarInstant(record.start) ?? .distantPast) > start &&
            (PlannerDates.calendarInstant(record.end) ?? .distantFuture) < end
        }.sorted { $0.title < $1.title }
        return (items, absent)
    }

    private func project(_ event: EKEvent) -> Record {
        let source = "Calendar: \(event.calendar.source.title)/\(event.calendar.title)"
        let identifier = event.calendarItemExternalIdentifier.isEmpty ? event.calendarItemIdentifier : event.calendarItemExternalIdentifier
        // Keep the original optional representation so existing import IDs stay stable.
        let stableIdentifier = String(describing: identifier)
        let recurrence = event.occurrenceDate.map { "|" + $0.ISO8601Format() } ?? (event.hasRecurrenceRules ? "|" + event.startDate.ISO8601Format() : "")
        var record = Record(id: Capture.stableID("event", "\(source)|\(stableIdentifier)\(recurrence)"), kind: "event", title: event.title ?? "Untitled event", body: event.notes ?? "", start: event.startDate.ISO8601Format(), end: event.endDate.ISO8601Format(), source: String(source.prefix(240)))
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
        record.appleContainer = Capture.stableID("container", event.calendar.calendarIdentifier)
        record.appleIdentity = Capture.stableID("original-event", stableIdentifier + recurrence)
        record.appleRecurringEvent = event.hasRecurrenceRules && !event.isDetached
        record.fitImportedTextToWireLimits()
        return record
    }

    private func ensureFutureOccurrencesAreUnchanged(_ event: EKEvent, except anchorID: String, app: AppStore) throws {
        guard let seriesID = event.calendarItemExternalIdentifier, !seriesID.isEmpty else {
            throw AppError(message: "Apple did not provide a stable identifier for this series.")
        }
        let end = window().end
        guard event.startDate < end else { return }
        let predicate = store.predicateForEvents(withStart: event.startDate, end: end, calendars: [event.calendar])
        let occurrences = store.events(matching: predicate).filter {
            $0.calendarItemExternalIdentifier == seriesID
        }
        let open = Set(app.unresolved.flatMap { [$0.local.id, $0.server.id] })
        let records = app.state.allRecords.filter { $0.kind == "event" }
        let indexed = Dictionary(grouping: records, by: { $0.appleIdentity })
        for occurrence in occurrences {
            guard (occurrence.title ?? "").utf8.count <= 1000, (occurrence.notes ?? "").utf8.count <= 200000 else {
                throw AppError(message: "A future occurrence exceeds DayOS text limits. It was left unchanged.")
            }
            let observed = project(occurrence)
            let matches = (indexed[observed.appleIdentity] ?? []).filter { $0.appleContainer == observed.appleContainer }
            guard matches.count == 1 else {
                throw AppError(message: "A future occurrence could not be matched. Refresh before editing the series.")
            }
            for record in matches where record.id != anchorID {
                guard !record.deleted, record.appleIssue == nil, !open.contains(record.id),
                      record.originalAppleValues == observed.originalAppleValues else {
                    throw AppError(message: "A future occurrence changed or has a conflict. Resolve it before editing the series.")
                }
            }
        }
    }

    func confirmMissing(_ record: Record, app: AppStore) throws {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, !app.syncing,
              app.state.recoveryRequired != true, app.records.contains(record),
              app.endpoint.isEmpty || (app.connected && !app.state.pending.contains { $0.record.id == record.id }),
              !app.unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }),
              scan(app).1.contains(record) else { throw AppError(message: "The event or workspace changed. Refresh before trying again.") }
        var removed = record
        removed.deleted = true
        removed.appleOriginalRemoved = true
        // A separately linked copy still needs its own removal confirmation.
        removed.appleDeleteRequested = removed.appleLink == nil ? nil : true
        removed.appleIssue = nil
        removed.appleObserved = nil
        removed.appleResolution = nil
        try app.persistEdit(removed)
        missing.removeAll { $0.id == record.id }
    }
}
