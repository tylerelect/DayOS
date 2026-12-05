import Foundation
import EventKit
import Observation
import DayCore

@MainActor @Observable
final class CalendarImport {
    private let store = EKEventStore()
    struct CalendarOption: Identifiable, Hashable {
        let id: String
        let title: String
        let source: String
    }

    private static let ignoredKey = "DayOS.ignoredCalendarContainers"
    private var busy = false
    var isBusy: Bool { busy }
    private(set) var missing: [Record] = []
    private(set) var ambiguous: [String] = []
    private(set) var availableCalendars: [CalendarOption] = []
    private(set) var ignoredContainers = Set(UserDefaults.standard.stringArray(forKey: ignoredKey) ?? [])

    private typealias EventSnapshot = CalendarImportPlanner.EventSnapshot
    private typealias ScanResult = CalendarImportPlanner.ScanResult

    private func window(now: Date = Date()) -> (start: Date, end: Date) {
        let calendar = Calendar.current
        return (calendar.date(byAdding: .day, value: -21, to: now) ?? now,
                calendar.date(byAdding: .year, value: 2, to: now) ?? now)
    }

    func loadCalendars() async throws {
        guard try await store.requestFullAccessToEvents() else { throw AppError(message: "Calendar access was not granted.") }
        availableCalendars = store.calendars(for: .event).map { calendar in
            let localOnly = calendar.source.sourceType == .local
            let source = CalendarIdentity.portableSource(localIdentifier: calendar.source.sourceIdentifier,
                title: calendar.source.title, type: String(calendar.source.sourceType.rawValue), localOnly: localOnly)
            let title = localOnly ? calendar.calendarIdentifier : calendar.title
            let id = CalendarImportPlanner.containerID(source: source, title: title,
                type: String(calendar.type.rawValue), hash: Capture.stableID)
            return CalendarOption(id: id, title: calendar.title, source: calendar.source.title)
        }.sorted {
            let titleOrder = $0.title.localizedStandardCompare($1.title)
            return titleOrder == .orderedSame
                ? $0.source.localizedStandardCompare($1.source) == .orderedAscending
                : titleOrder == .orderedAscending
        }
    }

    func setIgnored(_ ignored: Bool, calendar: CalendarOption) {
        if ignored { ignoredContainers.insert(calendar.id) }
        else { ignoredContainers.remove(calendar.id) }
        UserDefaults.standard.set(ignoredContainers.sorted(), forKey: Self.ignoredKey)
    }

    func refresh(_ app: AppStore) async throws {
        guard !busy else { return }
        guard !app.syncing else { throw AppError(message: "Sync is in progress. Refresh Calendar again when it finishes.") }
        busy = true
        defer { busy = false; app.requestSync() }
        let workspace = app.workspaceVersion
        // Before matching a newly authorized device, load existing server records rather than
        // treating an empty local replica as an empty shared Calendar workspace.
        if !app.endpoint.isEmpty {
            await app.sync(writeLimit: 0, preparingCalendarImport: true)
            guard app.connected, app.state.history != nil, app.state.recoveryRequired != true else {
                throw AppError(message: "Connect and finish workspace sync before importing Calendar events.")
            }
        }
        missing = []; ambiguous = []
        guard try await store.requestFullAccessToEvents() else { throw AppError(message: "Calendar access was not granted.") }
        guard !Task.isCancelled, workspace == app.workspaceVersion, app.state.recoveryRequired != true, !app.syncing else { return }
        store.reset()
        let stateVersion = app.stateVersion
        let (events, result) = await scan(app)
        // Matching suspends on a worker. A newer local edit, recovery or sync invalidates that plan.
        guard !Task.isCancelled, workspace == app.workspaceVersion, stateVersion == app.stateVersion,
              app.state.recoveryRequired != true, !app.syncing else {
            throw AppError(message: "Workspace changed during Calendar matching. Refresh again; no events were changed.")
        }
        let items = result.items.map { (events[$0.index], $0.record) }
        let absent = result.missing
        missing = absent
        ambiguous = Array(Set(result.ambiguous)).sorted()
        var firstError: Error? = ambiguous.isEmpty ? nil : AppError(message: "Some Calendar identities need review. No ambiguous event was imported or overwritten: " + ambiguous.prefix(5).joined(separator: ", "))
        var updatedSeries = false
        var batch = app.beginAppleImportBatch()
        var inChunk = 0
        for matches in Dictionary(grouping: items, by: { $0.1.id }).values {
            if Task.isCancelled { firstError = firstError ?? CancellationError(); break }
            guard matches.count == 1, let (event, remote) = matches.first else {
                ambiguous.append(contentsOf: matches.map { $0.1.title })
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
            inChunk += 1
            if inChunk >= 128 {
                try app.finishAppleImportBatch(batch)
                let version = app.stateVersion
                await Task.yield()
                guard !Task.isCancelled, version == app.stateVersion, workspace == app.workspaceVersion,
                      !app.syncing, app.state.recoveryRequired != true else {
                    throw AppError(message: "Calendar import paused after saving its completed batch. Refresh to continue.")
                }
                batch = app.beginAppleImportBatch()
                inChunk = 0
            }
        }
        try app.finishAppleImportBatch(batch)
        if let firstError { throw firstError }
    }

    private func scan(_ app: AppStore) async -> ([EKEvent], ScanResult) {
        let calendars = store.calendars(for: .event).filter { calendar in
            let localOnly = calendar.source.sourceType == .local
            let source = CalendarIdentity.portableSource(localIdentifier: calendar.source.sourceIdentifier,
                title: calendar.source.title, type: String(calendar.source.sourceType.rawValue), localOnly: localOnly)
            return !ignoredContainers.contains(CalendarImportPlanner.containerID(source: source,
                title: localOnly ? calendar.calendarIdentifier : calendar.title,
                type: String(calendar.type.rawValue), hash: Capture.stableID))
        }
        let (start, end) = window()
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        let originals = store.events(matching: predicate).filter { $0.url?.scheme != "dayos" }
        var snapshots: [EventSnapshot] = []
        snapshots.reserveCapacity(originals.count)
        for (index, event) in originals.enumerated() {
            snapshots.append(snapshot(event, index: index))
            // Keep the UI responsive while materializing EventKit objects on their owning actor.
            if index % 128 == 127 { await Task.yield() }
        }
        let records = app.allWorkspaceRecords.filter { $0.kind == "event" }
        let calendarKeys: [CalendarImportPlanner.Scope] = calendars.map {
            (CalendarIdentity.portableSource(localIdentifier: $0.source.sourceIdentifier, title: $0.source.title,
                                             type: String($0.source.sourceType.rawValue), localOnly: $0.source.sourceType == .local),
             $0.source.title, $0.title, String($0.type.rawValue), Capture.stableID("container", $0.calendarIdentifier),
             $0.source.sourceType == .local ? $0.calendarIdentifier : $0.title, $0.source.sourceType == .local)
        }
        let immutableSnapshots = snapshots
        let ignored = ignoredContainers
        let result = await Task.detached(priority: .utility) {
            CalendarImportPlanner.match(immutableSnapshots, records: records, calendars: calendarKeys, start: start, end: end,
                                        hash: Capture.stableID, ignoredContainers: ignored)
        }.value
        return (originals, result)
    }

    private func project(_ event: EKEvent) -> Record {
        CalendarImportPlanner.makeRecord(snapshot(event, index: 0), hash: Capture.stableID)
    }

    private func snapshot(_ event: EKEvent, index: Int) -> EventSnapshot {
        let calendar = calendarFor(event)
        let civil = CalendarImportPlanner.allDayKeys(start: event.startDate, end: event.endDate, calendar: calendar)
        let start = event.isAllDay ? civil.start : event.startDate.ISO8601Format()
        let end = event.isAllDay ? civil.end : event.endDate.ISO8601Format()
        let source = "Calendar: \(event.calendar.source.title)/\(event.calendar.title)"
        let localOnly = event.calendar.source.sourceType == .local
        let sourceKey = CalendarIdentity.portableSource(localIdentifier: event.calendar.source.sourceIdentifier,
            title: event.calendar.source.title, type: String(event.calendar.source.sourceType.rawValue), localOnly: localOnly)
        let legacySourceKey = CalendarIdentity.source(event.calendar.source.sourceIdentifier, title: event.calendar.source.title,
            type: String(event.calendar.source.sourceType.rawValue))
        let externalID = event.calendarItemExternalIdentifier ?? ""
        let legacyOccurrence = event.occurrenceDate.map { "|" + $0.ISO8601Format() } ??
            (event.hasRecurrenceRules ? "|" + event.startDate.ISO8601Format() : "")
        let occurrence = (event.hasRecurrenceRules || event.isDetached)
            ? (event.occurrenceDate.map { event.isAllDay ? PlannerDates.dayKey($0, calendar: calendar) : $0.ISO8601Format() } ?? start)
            : ""
        let legacyPortableOccurrence = event.occurrenceDate.map { event.isAllDay ? PlannerDates.dayKey($0, calendar: calendar) : $0.ISO8601Format() } ?? (event.hasRecurrenceRules ? start : "")
        let rules = (event.recurrenceRules ?? []).map { rule in
            let weekdays = (rule.daysOfTheWeek ?? []).map { "\($0.dayOfTheWeek.rawValue):\($0.weekNumber)" }.sorted().joined(separator: ",")
            let values = [rule.daysOfTheMonth, rule.monthsOfTheYear, rule.weeksOfTheYear, rule.daysOfTheYear, rule.setPositions]
                .map { ($0 ?? []).map(\.stringValue).sorted().joined(separator: ",") }.joined(separator: ";")
            return "\(rule.frequency.rawValue):\(rule.interval):\(weekdays):\(values)"
        }.sorted().joined(separator: "|")
        return EventSnapshot(index: index, source: String(source.prefix(240)), providerTitle: event.calendar.source.title, sourceKey: sourceKey,
                             legacySourceKey: legacySourceKey, localOnly: localOnly, calendarID: event.calendar.calendarIdentifier,
                             calendar: event.calendar.title, calendarType: String(event.calendar.type.rawValue),
                             externalID: externalID, localID: event.calendarItemIdentifier,
                             title: event.title ?? "Untitled event", body: event.notes ?? "", start: start, end: end,
                             allDay: event.isAllDay, recurring: event.hasRecurrenceRules && !event.isDetached,
                             occurrence: occurrence, legacyOccurrence: legacyOccurrence, legacyPortableOccurrence: legacyPortableOccurrence, rules: rules,
                             legacyContainer: Capture.stableID("container", event.calendar.calendarIdentifier))
    }

    private func calendarFor(_ event: EKEvent) -> Calendar {
        var calendar = Calendar.current
        if let zone = event.timeZone { calendar.timeZone = zone }
        return calendar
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
        let open = app.blockedRecordIDs
        let records = app.allWorkspaceRecords.filter { $0.kind == "event" }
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
        guard !busy, !app.syncing else { throw AppError(message: "Wait for the current Calendar refresh or sync.") }
        busy = true; defer { busy = false; app.requestSync() }
        let workspace = app.workspaceVersion
        if !app.endpoint.isEmpty { await app.sync(writeLimit: 0, preparingCalendarImport: true) }
        let version = app.stateVersion
        store.reset()
        let currentlyMissing = await scan(app).1.missing
        guard !Task.isCancelled, version == app.stateVersion, workspace == app.workspaceVersion, EKEventStore.authorizationStatus(for: .event) == .fullAccess, !app.syncing,
              app.state.recoveryRequired != true, app.records.contains(record),
              app.endpoint.isEmpty || (app.connected && !app.pendingRecordIDs.contains(record.id)),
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
