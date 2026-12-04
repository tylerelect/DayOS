import Foundation
import EventKit
import Observation
import DayCore

@MainActor @Observable
final class CalendarImport {
    private let store = EKEventStore()
    private var busy = false
    var isBusy: Bool { busy }
    private(set) var missing: [Record] = []

    private struct EventSnapshot: Sendable {
        let index: Int
        let source: String
        let sourceKey: String
        let calendar: String
        let calendarType: String
        let externalID: String
        let localID: String
        let title: String
        let body: String
        let start: String
        let end: String
        let allDay: Bool
        let recurring: Bool
        let occurrence: String
        let legacyOccurrence: String
        let rules: String
        let legacyContainer: String
    }
    private struct MatchedEvent: Sendable { let index: Int; let record: Record }
    private struct ScanResult: Sendable { let items: [MatchedEvent]; let missing: [Record]; let ambiguous: [String] }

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
        let (events, result) = await scan(app)
        let items = result.items.map { (events[$0.index], $0.record) }
        let absent = result.missing
        missing = absent

        var firstError: Error? = result.ambiguous.isEmpty ? nil : AppError(message: "Some Calendar events match multiple DayOS records and were skipped: " + result.ambiguous.prefix(5).joined(separator: ", "))
        var updatedSeries = false
        let batch = app.beginAppleImportBatch()
        for matches in Dictionary(grouping: items, by: { $0.1.id }).values {
            if Task.isCancelled { firstError = firstError ?? CancellationError(); break }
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
                try app.reconcileApple(remote, writer: app.originalCalendarWrites, batch: batch) { local in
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
        try app.finishAppleImportBatch(batch)
        if let firstError { throw firstError }
    }

    private func scan(_ app: AppStore) async -> ([EKEvent], ScanResult) {
        let calendars = store.calendars(for: .event)
        let (start, end) = window()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let originals = store.events(matching: predicate).filter { $0.url?.scheme != "dayos" }
        let snapshots = originals.enumerated().map { snapshot($0.element, index: $0.offset) }
        let records = app.state.allRecords.filter { $0.kind == "event" }
        let calendarKeys = calendars.map {
            (CalendarIdentity.source($0.source.sourceIdentifier, title: $0.source.title, type: String($0.source.sourceType.rawValue)),
             $0.source.title, $0.title, String($0.type.rawValue), Capture.stableID("container", $0.calendarIdentifier))
        }
        let result = await Task.detached(priority: .utility) {
            Self.match(snapshots, records: records, calendars: calendarKeys, start: start, end: end)
        }.value
        return (originals, result)
    }

    private func project(_ event: EKEvent) -> Record {
        Self.makeRecord(snapshot(event, index: 0))
    }

    private func snapshot(_ event: EKEvent, index: Int) -> EventSnapshot {
        let calendar = calendarFor(event)
        let start = event.isAllDay ? PlannerDates.dayKey(event.startDate, calendar: calendar) : event.startDate.ISO8601Format()
        var end = event.isAllDay ? PlannerDates.dayKey(event.endDate, calendar: calendar) : event.endDate.ISO8601Format()
        if event.isAllDay, end <= start, let next = calendar.date(byAdding: .day, value: 1, to: event.startDate) {
            end = PlannerDates.dayKey(next, calendar: calendar)
        }
        let source = "Calendar: \(event.calendar.source.title)/\(event.calendar.title)"
        let sourceKey = CalendarIdentity.source(event.calendar.source.sourceIdentifier, title: event.calendar.source.title,
                                                type: String(event.calendar.source.sourceType.rawValue))
        let externalID = event.calendarItemExternalIdentifier ?? ""
        let legacyOccurrence = event.occurrenceDate.map { "|" + $0.ISO8601Format() } ??
            (event.hasRecurrenceRules ? "|" + event.startDate.ISO8601Format() : "")
        let occurrence = event.occurrenceDate.map { event.isAllDay ? PlannerDates.dayKey($0, calendar: calendar) : $0.ISO8601Format() } ??
            (event.hasRecurrenceRules ? start : "")
        let rules = (event.recurrenceRules ?? []).map { rule in
            let weekdays = (rule.daysOfTheWeek ?? []).map { "\($0.dayOfTheWeek.rawValue):\($0.weekNumber)" }.sorted().joined(separator: ",")
            let values = [rule.daysOfTheMonth, rule.monthsOfTheYear, rule.weeksOfTheYear, rule.daysOfTheYear, rule.setPositions]
                .map { ($0 ?? []).map(\.stringValue).sorted().joined(separator: ",") }.joined(separator: ";")
            return "\(rule.frequency.rawValue):\(rule.interval):\(weekdays):\(values)"
        }.sorted().joined(separator: "|")
        return EventSnapshot(index: index, source: String(source.prefix(240)), sourceKey: sourceKey,
                             calendar: event.calendar.title, calendarType: String(event.calendar.type.rawValue),
                             externalID: externalID, localID: event.calendarItemIdentifier,
                             title: event.title ?? "Untitled event", body: event.notes ?? "", start: start, end: end,
                             allDay: event.isAllDay, recurring: event.hasRecurrenceRules && !event.isDetached,
                             occurrence: occurrence, legacyOccurrence: legacyOccurrence, rules: rules,
                             legacyContainer: Capture.stableID("container", event.calendar.calendarIdentifier))
    }

    private func calendarFor(_ event: EKEvent) -> Calendar {
        var calendar = Calendar.current
        if let zone = event.timeZone { calendar.timeZone = zone }
        return calendar
    }

    private nonisolated static func makeRecord(_ event: EventSnapshot) -> Record {
        let fallback = [event.title, event.body, event.start, event.end, String(event.allDay), event.rules]
            .map { "\($0.utf8.count):\($0)" }.joined()
        let key = CalendarIdentity.event(source: event.sourceKey, calendar: event.calendar,
                                         externalID: event.externalID, fallback: fallback,
                                         recurrence: event.rules,
                                         occurrence: event.occurrence)
        var record = Record(id: Capture.stableID("event", key), kind: "event", title: event.title, body: event.body,
                            start: event.start, end: event.end, source: event.source)
        record.allDay = event.allDay
        record.appleContainer = Capture.stableID("container", CalendarIdentity.container(source: event.sourceKey,
                                                                                          title: event.calendar,
                                                                                          type: event.calendarType))
        record.appleIdentity = Capture.stableID("original-event", key)
        record.appleRecurringEvent = event.recurring
        record.fitImportedTextToWireLimits()
        return record
    }

    private nonisolated static func match(_ snapshots: [EventSnapshot], records: [Record], calendars: [(String, String, String, String, String)], start: Date, end: Date) -> ScanResult {
        let byIdentity = Dictionary(grouping: records.compactMap { record -> (String, Record)? in
            guard let identity = record.appleIdentity else { return nil }
            return (identity, record)
        }, by: \.0).mapValues { $0.map(\.1) }
        let bySourceContent = Dictionary(grouping: records, by: { record in
            [record.source, record.title, record.body, record.start, record.end,
             record.appleRecurringEvent == true ? "1" : "0"].map { "\($0.utf8.count):\($0)" }.joined()
        })
        let grouped = Dictionary(grouping: snapshots, by: { snapshot in
            let remote = makeRecord(snapshot)
            return remote.appleIdentity ?? remote.id
        })
        func append(_ snapshot: EventSnapshot, _ record: Record, remote: Record) {
            if !record.deleted, record.appleIssue == nil, record.appleDeleteRequested != true,
               record.appleBaseline == baseline(remote), record.originalAppleValues == remote.originalAppleValues,
               record.appleIdentity == remote.appleIdentity, record.appleContainer == remote.appleContainer,
               record.appleRecurringEvent == remote.appleRecurringEvent { return }
            items.append(MatchedEvent(index: snapshot.index, record: record))
        }
        var items: [MatchedEvent] = [], ambiguous: [String] = [], ambiguousSources = Set<String>(), observed = Set<String>(), available = Set<String>(), legacyContainers = Set<String>(), availableSources = Set<String>()
        for (source, sourceTitle, title, type, legacyContainer) in calendars {
            available.insert(Capture.stableID("container", CalendarIdentity.container(source: source, title: title, type: type)))
            legacyContainers.insert(legacyContainer); availableSources.insert("Calendar: \(sourceTitle)/\(title)")
        }
        for snapshot in snapshots {
            let candidate = makeRecord(snapshot)
            let identity = candidate.appleIdentity ?? candidate.id
            observed.insert(identity)
            let legacyIdentifier = snapshot.externalID.isEmpty ? snapshot.localID : snapshot.externalID
            observed.insert(Capture.stableID("original-event", legacyIdentifier + snapshot.legacyOccurrence))
        }
        for (_, group) in grouped {
            guard group.count == 1, let snapshot = group.first else {
                ambiguous.append(group.first?.title ?? "Calendar event")
                if let snapshot = group.first { ambiguousSources.insert(snapshot.source) }
                continue
            }
            var record = makeRecord(snapshot)
            let remote = record
            let identity = record.appleIdentity ?? record.id
            let previous = byIdentity[identity] ?? []
            if previous.count == 1, let old = previous.first {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
                append(snapshot, record, remote: remote); continue
            }
            if previous.count > 1 { ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue }

            let legacyIdentifier = snapshot.externalID.isEmpty ? snapshot.localID : snapshot.externalID
            let legacyIdentity = Capture.stableID("original-event", legacyIdentifier + snapshot.legacyOccurrence)
            let legacyMatches = (byIdentity[legacyIdentity] ?? []).filter { $0.source == snapshot.source || $0.appleContainer == snapshot.legacyContainer }
            if legacyMatches.count == 1, let old = legacyMatches.first {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
                append(snapshot, record, remote: remote); continue
            }
            if legacyMatches.count > 1 { ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue }

            let contentKey = [snapshot.source, snapshot.title, snapshot.body, snapshot.start, snapshot.end,
                              snapshot.recurring ? "1" : "0"].map { "\($0.utf8.count):\($0)" }.joined()
            let contentMatches = bySourceContent[contentKey] ?? []
            if contentMatches.count == 1, let old = contentMatches.first {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
            } else if contentMatches.count > 1 {
                ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue
            }
            append(snapshot, record, remote: remote)
        }
        let absent = records.filter { record in
            !record.deleted && record.appleBaseline != nil && record.appleIdentity != nil &&
            (available.contains(record.appleContainer ?? "") || legacyContainers.contains(record.appleContainer ?? "") || availableSources.contains(record.source)) &&
            !observed.contains(record.appleIdentity ?? "") && !ambiguousSources.contains(record.source) &&
            (PlannerDates.calendarInstant(record.start) ?? .distantPast) > start &&
            (PlannerDates.calendarInstant(record.end) ?? .distantFuture) < end
        }.sorted { $0.title < $1.title }
        return ScanResult(items: items, missing: absent, ambiguous: ambiguous)
    }

    private nonisolated static func baseline(_ record: Record) -> String? {
        guard let data = try? JSONEncoder().encode(record.originalAppleValues) else { return nil }
        return Capture.stableID("baseline", String(decoding: data, as: UTF8.self))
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

    func confirmMissing(_ record: Record, app: AppStore) async throws {
        let currentlyMissing = await scan(app).1.missing
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess, !app.syncing,
              app.state.recoveryRequired != true, app.records.contains(record),
              app.endpoint.isEmpty || (app.connected && !app.state.pending.contains { $0.record.id == record.id }),
              !app.unresolved.contains(where: { $0.local.id == record.id || $0.server.id == record.id }),
              currentlyMissing.contains(record) else { throw AppError(message: "The event or workspace changed. Refresh before trying again.") }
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
