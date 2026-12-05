import Foundation

/// Deterministic value-only Calendar matching. The adapter supplies its SHA-256 stable-ID function.
public enum CalendarImportPlanner {
    public struct EventSnapshot: Sendable {
        public let index: Int
        public let source: String
        public let providerTitle: String
        public let sourceKey: String
        public let legacySourceKey: String
        public let localOnly: Bool
        public let calendarID: String
        public let calendar: String
        public let calendarType: String
        public let externalID: String
        public let localID: String
        public let title: String
        public let body: String
        public let start: String
        public let end: String
        public let allDay: Bool
        public let recurring: Bool
        public let occurrence: String
        public let legacyOccurrence: String
        public let legacyPortableOccurrence: String
        public let rules: String
        public let legacyContainer: String

        public init(index: Int, source: String, providerTitle: String, sourceKey: String, legacySourceKey: String, localOnly: Bool, calendarID: String, calendar: String, calendarType: String, externalID: String, localID: String, title: String, body: String, start: String, end: String, allDay: Bool, recurring: Bool, occurrence: String, legacyOccurrence: String, legacyPortableOccurrence: String, rules: String, legacyContainer: String) {
            self.index = index
            self.source = source
            self.providerTitle = providerTitle
            self.sourceKey = sourceKey
            self.legacySourceKey = legacySourceKey
            self.localOnly = localOnly
            self.calendarID = calendarID
            self.calendar = calendar
            self.calendarType = calendarType
            self.externalID = externalID
            self.localID = localID
            self.title = title
            self.body = body
            self.start = start
            self.end = end
            self.allDay = allDay
            self.recurring = recurring
            self.occurrence = occurrence
            self.legacyOccurrence = legacyOccurrence
            self.legacyPortableOccurrence = legacyPortableOccurrence
            self.rules = rules
            self.legacyContainer = legacyContainer
        }
    }
    public struct MatchedEvent: Sendable { public let index: Int; public let record: Record }
    public struct ScanResult: Sendable { public let items: [MatchedEvent]; public let missing: [Record]; public let ambiguous: [String] }
    public typealias Scope = (source: String, sourceTitle: String, title: String, type: String, legacyContainer: String, scopeTitle: String, localOnly: Bool)
    public typealias Hash = @Sendable (String, String) -> String

    public static func containerID(source: String, title: String, type: String, hash: Hash) -> String {
        hash("container", CalendarIdentity.container(source: source, title: title, type: type))
    }

    public static func makeRecord(_ event: EventSnapshot, hash: Hash) -> Record {
        let fallback = [event.title, event.body, event.start, event.end, String(event.allDay), event.rules]
            .map { "\($0.utf8.count):\($0)" }.joined()
        let scope = CalendarIdentity.container(source: event.sourceKey, title: event.localOnly ? event.calendarID : event.calendar, type: event.calendarType)
        let key: String
        if !event.externalID.isEmpty {
            // A stable series/occurrence anchor plus a calendar scope. Keep scopes separate even when providers reuse IDs.
            let anchor = hash("anchor", CalendarIdentity.occurrenceKey(externalID: event.externalID, occurrence: event.occurrence))
            key = "ev2-" + anchor.suffix(40) + "-" + hash("scope", scope).suffix(40)
        } else {
            // No portable provider identifier: do not infer identity from title alone.
            let item = event.localOnly ? event.localID : fallback
            key = hash("ev2f", CalendarIdentity.event(source: event.sourceKey, calendar: scope,
                externalID: "", fallback: item, recurrence: event.localOnly ? "" : event.rules, occurrence: event.occurrence))
        }
        var record = Record(id: hash("event", key), kind: "event", title: event.title, body: event.body,
                            start: event.start, end: event.end, source: event.source)
        record.allDay = event.allDay
        record.appleContainer = containerID(source: event.sourceKey,
                                            title: event.localOnly ? event.calendarID : event.calendar,
                                            type: event.calendarType, hash: hash)
        record.appleIdentity = key
        record.appleRecurringEvent = event.recurring
        record.fitImportedTextToWireLimits()
        return record
    }

    public static func match(_ snapshots: [EventSnapshot], records: [Record], calendars: [Scope], start: Date, end: Date, hash: Hash,
                             ignoredContainers: Set<String> = []) -> ScanResult {
        let snapshots = snapshots.filter { snapshot in
            !ignoredContainers.contains(containerID(source: snapshot.sourceKey,
                title: snapshot.localOnly ? snapshot.calendarID : snapshot.calendar, type: snapshot.calendarType, hash: hash))
        }
        let records = records.filter { !ignoredContainers.contains($0.appleContainer ?? "") }
        let calendars = calendars.filter { scope in
            !ignoredContainers.contains(containerID(source: scope.source, title: scope.scopeTitle, type: scope.type, hash: hash))
        }
        let byIdentity = Dictionary(grouping: records.compactMap { record -> (String, Record)? in
            guard let identity = record.appleIdentity else { return nil }
            return (identity, record)
        }, by: \.0).mapValues { $0.map(\.1) }
        // Only previous linked imports can be migrated by content. Never absorb manual events or a different v2 item.
        let bySourceContent = Dictionary(grouping: records.filter { $0.appleIdentity?.hasPrefix("original-event-") == true && $0.appleBaseline != nil }, by: { record in
            [record.source, record.title, record.body, record.start, record.end,
             record.appleRecurringEvent == true ? "1" : "0"].map { "\($0.utf8.count):\($0)" }.joined()
        })
        // Project and hash each provider item once. Build lookup tables from immutable values.
        let projected = snapshots.map { (snapshot: $0, record: makeRecord($0, hash: hash)) }
        let grouped = Dictionary(grouping: projected, by: { $0.record.appleIdentity ?? $0.record.id })
        func contentKey(_ snapshot: EventSnapshot) -> String {
            [snapshot.source, snapshot.title, snapshot.body, snapshot.start, snapshot.end,
             snapshot.recurring ? "1" : "0"].map { "\($0.utf8.count):\($0)" }.joined()
        }
        let contentCounts = Dictionary(grouping: snapshots, by: contentKey).mapValues(\.count)
        let anchors = Dictionary(grouping: records.filter { CalendarIdentity.externalAnchor($0.appleIdentity) != nil },
                                 by: { CalendarIdentity.externalAnchor($0.appleIdentity) ?? "" })
        let observedAnchors = Dictionary(grouping: projected.filter { CalendarIdentity.externalAnchor($0.record.appleIdentity) != nil },
                                         by: { CalendarIdentity.externalAnchor($0.record.appleIdentity) ?? "" })
        let byLegacySlot = Dictionary(grouping: records.filter { ($0.appleIdentity?.hasPrefix("original-event-") == true || $0.appleIdentity?.hasPrefix("ev2f-") == true) && $0.appleBaseline != nil },
            by: { [ $0.source, $0.start, $0.end ].map { "\($0.utf8.count):\($0)" }.joined() })
        func aliases(_ snapshot: EventSnapshot) -> [String] {
            let identifier = snapshot.externalID.isEmpty ? snapshot.localID : snapshot.externalID
            let fallback = [snapshot.title, snapshot.body, snapshot.start, snapshot.end, String(snapshot.allDay), snapshot.rules]
                .map { "\($0.utf8.count):\($0)" }.joined()
            let priorKey = CalendarIdentity.event(source: snapshot.legacySourceKey, calendar: snapshot.calendar,
                externalID: snapshot.externalID, fallback: fallback, recurrence: snapshot.rules, occurrence: snapshot.legacyPortableOccurrence)
            return [hash("original-event", identifier + snapshot.legacyOccurrence), hash("original-event", priorKey)]
        }
        func append(_ snapshot: EventSnapshot, _ record: Record, previous: Record? = nil) {
            if let previous, !previous.deleted, previous.appleIssue == nil, previous.appleDeleteRequested != true,
               previous.appleFutureEvents != true, previous.appleResolution == nil,
               previous.appleBaseline == baseline(record, hash: hash), previous.originalAppleValues == record.originalAppleValues,
               previous.appleIdentity == record.appleIdentity, previous.appleContainer == record.appleContainer,
               previous.appleRecurringEvent == record.appleRecurringEvent, previous.source == record.source { return }
            items.append(MatchedEvent(index: snapshot.index, record: record))
        }
        var items: [MatchedEvent] = [], ambiguous: [String] = [], ambiguousSources = Set<String>(), observed = Set<String>(), available = Set<String>(), legacyContainers = Set<String>(), availableSources = Set<String>()
        var scopeCounts: [String: Int] = [:]
        var sourcesByScope: [String: Set<String>] = [:]
        for (source, sourceTitle, title, type, legacyContainer, scopeTitle, localOnly) in calendars {
            let container = containerID(source: source, title: scopeTitle, type: type, hash: hash)
            available.insert(container); scopeCounts[container, default: 0] += 1
            sourcesByScope[container, default: []].insert(String("Calendar: \(sourceTitle)/\(title)".prefix(240)))
            legacyContainers.insert(legacyContainer)
            if !localOnly { availableSources.insert(String("Calendar: \(sourceTitle)/\(title)".prefix(240))) }
        }
        for (scope, count) in scopeCounts where count > 1 {
            ambiguousSources.formUnion(sourcesByScope[scope] ?? [])
        }
        for candidate in projected {
            observed.insert(candidate.record.appleIdentity ?? candidate.record.id)
            observed.formUnion(aliases(candidate.snapshot))
        }
        for (_, group) in grouped {
            guard group.count == 1, let candidate = group.first else {
                ambiguous.append(group.first?.snapshot.title ?? "Calendar event")
                for candidate in group { ambiguousSources.insert(candidate.snapshot.source) }
                continue
            }
            let snapshot = candidate.snapshot
            var record = candidate.record
            guard scopeCounts[record.appleContainer ?? "", default: 0] == 1 else {
                ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue
            }
            let identity = record.appleIdentity ?? record.id
            let previous = byIdentity[identity] ?? []
            if previous.count == 1, let old = previous.first {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
                append(snapshot, record, previous: old); continue
            }
            if previous.count > 1 { ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue }

            let legacyMatches = Dictionary(grouping: aliases(snapshot).flatMap { byIdentity[$0] ?? [] }, by: \.id)
                .compactMap { $0.value.first }.filter { old in
                    if snapshot.localOnly {
                        return old.appleContainer == snapshot.legacyContainer || old.appleContainer == hash("container", CalendarIdentity.container(source: snapshot.legacySourceKey, title: snapshot.calendar, type: snapshot.calendarType))
                    }
                    return old.source == snapshot.source || old.appleContainer == snapshot.legacyContainer
                }
            if legacyMatches.count == 1, let old = legacyMatches.first {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
                append(snapshot, record, previous: old); continue
            }
            if legacyMatches.count > 1 { ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue }

            // A unique external anchor can survive a calendar rename. Do not merge across a
            // still-observed scope or a simultaneous provider/content change without review.
            if !snapshot.localOnly, let anchor = CalendarIdentity.externalAnchor(record.appleIdentity) {
                let possible = (anchors[anchor] ?? []).filter {
                    $0.source.hasPrefix("Calendar: \(snapshot.providerTitle)/") && !observed.contains($0.appleIdentity ?? "")
                }
                if !possible.isEmpty {
                    if possible.count == 1, let old = possible.first, observedAnchors[anchor]?.count == 1,
                       !available.contains(old.appleContainer ?? ""), CalendarIdentity.canRelinkUnchanged(old, to: record, observedBaseline: baseline(record, hash: hash)) {
                        if let identity = old.appleIdentity { observed.insert(identity) }
                        record.id = old.id; append(snapshot, record, previous: old); continue
                    }
                    ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source)
                    for old in possible { ambiguousSources.insert(old.source) }
                    continue
                }
            }
            let key = contentKey(snapshot)
            let contentMatches = (bySourceContent[key] ?? []).filter {
                !observed.contains($0.appleIdentity ?? "") && (!snapshot.localOnly || $0.appleContainer == snapshot.legacyContainer)
            }
            if contentCounts[key] == 1, contentMatches.count == 1, let old = contentMatches.first,
               CalendarIdentity.canRelinkUnchanged(old, to: record, observedBaseline: baseline(record, hash: hash)) {
                if let identity = old.appleIdentity { observed.insert(identity) }
                record.id = old.id
                append(snapshot, record, previous: old); continue
            }
            let slot = [snapshot.source, snapshot.start, snapshot.end].map { "\($0.utf8.count):\($0)" }.joined()
            let uncertain = (byLegacySlot[slot] ?? []).contains {
                !observed.contains($0.appleIdentity ?? "") && (!snapshot.localOnly || $0.appleContainer == snapshot.legacyContainer) &&
                ($0.appleIdentity?.hasPrefix("original-event-") == true || snapshot.externalID.isEmpty)
            }
            if !contentMatches.isEmpty || uncertain {
                ambiguous.append(snapshot.title); ambiguousSources.insert(snapshot.source); continue
            }
            append(snapshot, record)
        }
        let absent = records.filter { record in
            !record.deleted && record.appleBaseline != nil && record.appleIdentity != nil &&
            (available.contains(record.appleContainer ?? "") || legacyContainers.contains(record.appleContainer ?? "") || (record.appleIdentity?.hasPrefix("original-event-") == true && availableSources.contains(record.source))) &&
            !observed.contains(record.appleIdentity ?? "") && !ambiguousSources.contains(record.source) &&
            scopeCounts[record.appleContainer ?? "", default: 0] <= 1 &&
            (PlannerDates.calendarInstant(record.start) ?? .distantPast) > start &&
            (PlannerDates.calendarInstant(record.end) ?? .distantFuture) < end
        }.sorted { $0.title < $1.title }
        let targets = Dictionary(grouping: items, by: { $0.record.id })
        let collisions = targets.values.filter { $0.count > 1 }.flatMap { $0 }
        ambiguous.append(contentsOf: collisions.map { $0.record.title })
        let blockedSources = Set(collisions.map { $0.record.source })
        return ScanResult(items: targets.values.compactMap { $0.count == 1 ? $0.first : nil }.sorted { $0.index < $1.index },
                          missing: absent.filter { !blockedSources.contains($0.source) }, ambiguous: ambiguous.sorted())
    }

    /// EventKit may report an all-day end as the next local midnight or as the last instant of the
    /// final day. DayOS stores an exclusive civil end, so both forms map to the same day keys.
    public static func allDayKeys(start: Date, end: Date, calendar: Calendar) -> (start: String, end: String) {
        let first = calendar.startOfDay(for: start), last = calendar.startOfDay(for: end)
        let exclusive = end == last && last > first ? last : (calendar.date(byAdding: .day, value: 1, to: last) ?? last)
        return (PlannerDates.dayKey(first, calendar: calendar), PlannerDates.dayKey(exclusive, calendar: calendar))
    }

    public static func baseline(_ record: Record, hash: Hash) -> String? {
        guard let data = try? JSONEncoder().encode(record.originalAppleValues) else { return nil }
        return hash("baseline", String(decoding: data, as: UTF8.self))
    }

}
