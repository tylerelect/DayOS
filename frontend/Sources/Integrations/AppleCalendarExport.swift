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
            // Discard cached EventKit objects from previous refreshes. All writes in this bridge
            // are committed immediately, so there are no staged changes to discard here.
            eventStore.reset()
            let calendars = eventStore.calendars(for: .event).filter { $0.title == "DayOS" && $0.allowsContentModifications }
            guard calendars.count == 1, let calendarID = calendars.first?.calendarIdentifier else { status = "Create exactly one writable DayOS calendar"; return }
            let blocked = store.blockedRecordIDs
            var count = 0
            var issues: [String] = []
            for var record in store.allWorkspaceRecords where store.calendarWritesEnabled && (record.kind == "event" ? (record.appleTarget ?? "calendar") == "calendar" : record.kind == "task" && record.appleTarget == "calendar") && record.appleApproved == true && !record.deleted && !blocked.contains(record.id) {
                try Task.checkCancellation()
                if !store.endpoint.isEmpty && (!store.connected || store.pendingRecordIDs.contains(record.id)) { continue }
                // Original-item and copy review use the same wire fields. Do not consume a
                // decision belonging to the original Calendar/Reminders bridge.
                guard record.appleIssue == nil || record.hasCalendarCopyReview else { continue }
                let start = date(record.start) ?? (record.kind == "task" ? date(record.due).map { Calendar.current.startOfDay(for: $0) } : nil)
                let end = date(record.end) ?? (record.kind == "task" && record.start.isEmpty && !record.due.isEmpty ? start.flatMap { Calendar.current.date(byAdding: .day, value: 1, to: $0) } : nil)
                guard let start, let end, end > start else {
                    if record.appleLink != nil || record.appleCopyBaseline != nil || record.hasCalendarCopyReview {
                        try retainManualReview(&record, reason: "DayOS has no valid start/end range. Restore a valid schedule before updating its existing Calendar copy.", store: store, issues: &issues)
                    }
                    continue
                }
                let rules = Self.recurrenceRules(record.recurrence)
                guard record.recurrence?.isEmpty != false || rules != nil else {
                    if record.appleLink != nil || record.appleCopyBaseline != nil || record.hasCalendarCopyReview {
                        try retainManualReview(&record, reason: "DayOS recurrence cannot be exported safely. Correct the rule before updating its existing Calendar copy.", store: store, issues: &issues)
                    } else { issues.append("Unsupported recurrence rule for \(record.title)") }
                    continue
                }
                let url = URL(string: "dayos://event/\(record.id)")!
                guard let calendar = eventStore.calendar(withIdentifier: calendarID), calendar.allowsContentModifications else {
                    status = "The DayOS calendar is no longer writable"; return
                }
                let lookup = locateCopy(record, start: start, calendar: calendar, url: url)
                let existing: EKEvent?
                switch lookup {
                case .ambiguous:
                    try retainManualReview(&record, reason: "Duplicate or ambiguous DayOS links; resolve them in Calendar before syncing.", store: store, issues: &issues)
                    continue
                case .missing:
                    if record.appleLink != nil || record.appleCopyBaseline != nil {
                        try retainManualReview(&record, reason: "Linked Calendar copy unavailable. Restore its link in Calendar; no replacement was created.", store: store, issues: &issues)
                        continue
                    }
                    existing = nil
                case .found(let event): existing = event
                }
                if existing == nil && record.hasCalendarCopyReview {
                    try retainManualReview(&record, reason: "Calendar copy unavailable during review. No replacement was created.", store: store, issues: &issues)
                    continue
                }
                let allDay = PlannerDates.isAllDay(record) || (record.kind == "task" && record.start.isEmpty && !record.due.isEmpty)
                let desired = Self.fingerprint(title: record.title, notes: record.body, start: start, end: end, allDay: allDay, rules: rules)
                let event = existing ?? EKEvent(eventStore: eventStore)
                let observed = existing.map { fingerprint($0) }
                let legacyDesired = Self.fingerprint(title: record.title, notes: record.body, start: start, end: end, allDay: allDay, rules: rules, civilAllDay: false)
                let legacyObserved = existing.map { fingerprint($0, civilAllDay: false) }
                let baseline = record.appleCopyBaseline
                let appleUnchanged = baseline != nil && (observed == baseline || legacyObserved == baseline)
                let dayOSUnchanged = baseline != nil && (desired == baseline || legacyDesired == baseline)
                if let observed {
                    // A detached occurrence or a different series anchor is not the
                    // approved copy, even when its visible projection happens to match.
                    guard !event.isDetached,
                          !event.hasRecurrenceRules || Self.sameAnchor(start, event.startDate, allDay: allDay, calendar: calendarFor(event)) else {
                        try retainManualReview(&record, reason: "The Calendar copy is a detached occurrence or its series anchor changed. Review the original series in Calendar before syncing.", store: store, issues: &issues)
                        continue
                    }
                    let pin = Capture.stableID("copy-review-v2", AppleCopyReconciliation.reviewPayload(
                        recordID: record.id, desired: desired, observed: observed, baseline: baseline,
                        calendarID: event.calendar.calendarIdentifier, itemID: event.calendarItemIdentifier,
                        eventID: event.eventIdentifier ?? "", occurrence: event.occurrenceDate?.ISO8601Format(),
                        timeZone: event.timeZone?.identifier))
                    let imported = importedCopy(event, into: record, desired: desired)
                    let safeToWrite = !event.isDetached && Self.recurrenceValue(event.recurrenceRules).supported &&
                        (!event.hasRecurrenceRules || (record.appleLink == event.eventIdentifier &&
                            Self.sameAnchor(start, event.startDate, allDay: allDay, calendar: calendarFor(event))))
                    let choice = record.appleObserved == pin ? record.appleResolution : nil
                    let decision = AppleCopyReconciliation.decide(
                        desired: desired, observed: observed,
                        appleUnchanged: appleUnchanged, dayOSUnchanged: dayOSUnchanged,
                        reviewing: record.hasCalendarCopyReview, pinnedChoice: choice,
                        representable: imported != nil, safeToWrite: safeToWrite
                    )
                    switch decision {
                    case .acknowledge, .writeApple:
                        break
                    case .importApple:
                        guard var imported else { continue }
                        imported.appleLink = event.eventIdentifier
                        clearCopyReview(&imported)
                        try store.persistEdit(imported)
                        count += 1
                        continue
                    case .review:
                        let before = record
                        let manual = imported == nil || !safeToWrite
                        let message = manual
                            ? "Apple Calendar copy change cannot be represented safely: " + record.title
                            : "Calendar copy changed in Apple: " + record.title
                        let comparison = imported.map { copyComparison(local: record, apple: $0) }
                            ?? copyComparison(local: record, apple: previewCopy(event, into: record)) + "\nReview and correct the schedule or recurrence in Calendar."
                        record.appleIssue = message + "\n" + comparison
                        record.appleObserved = pin
                        record.appleResolution = nil
                        if record != before { try store.persistEdit(record) }
                        issues.append(message)
                        continue
                    }
                }
                let hadReview = record.hasCalendarCopyReview
                var persistedEvent = event
                if observed != desired {
                    let recurring = event.hasRecurrenceRules || rules != nil
                    // Interpret DayOS all-day bounds as civil days in the target event's
                    // timezone rather than moving a midnight instant across timezones.
                    let targetCalendar = calendarFor(event)
                    let writeStart = allDay ? PlannerDates.calendarInstant(PlannerDates.dayKey(start), calendar: targetCalendar) : start
                    let writeEnd = allDay ? PlannerDates.calendarInstant(PlannerDates.dayKey(end), calendar: targetCalendar) : end
                    guard let writeStart, let writeEnd, writeEnd > writeStart else {
                        issues.append("Invalid Calendar copy dates: " + record.title)
                        continue
                    }
                    if existing == nil {
                        event.calendar = calendar
                        event.url = url
                    }
                    if event.title != record.title { event.title = record.title }
                    if (event.notes ?? "") != record.body { event.notes = record.body }
                    let sameBounds: Bool
                    if existing == nil || event.isAllDay != allDay { sameBounds = false }
                    else if allDay {
                        sameBounds = PlannerDates.dayKey(event.startDate, calendar: targetCalendar) == PlannerDates.dayKey(writeStart, calendar: targetCalendar) &&
                            PlannerDates.dayKey(event.endDate, calendar: targetCalendar) == PlannerDates.dayKey(writeEnd, calendar: targetCalendar)
                    } else { sameBounds = event.startDate == writeStart && event.endDate == writeEnd }
                    if !sameBounds {
                        event.isAllDay = allDay
                        event.startDate = writeStart
                        event.endDate = writeEnd
                    }
                    if existing == nil || Self.recurrenceValue(event.recurrenceRules).value != Self.recurrenceValue(rules).value {
                        event.recurrenceRules = rules
                    }
                    try eventStore.save(event, span: recurring ? .futureEvents : .thisEvent, commit: true)
                    // A successful save is not evidence of a round trip. EventKit may
                    // normalize dates/rules or change the identity. Read the committed copy.
                    let savedID: String? = event.eventIdentifier
                    eventStore.reset()
                    guard let savedCalendar = eventStore.calendar(withIdentifier: calendarID),
                          let savedID, !savedID.isEmpty,
                          let saved = eventStore.event(withIdentifier: savedID),
                          saved.calendar.calendarIdentifier == savedCalendar.calendarIdentifier,
                          saved.url == url else {
                        record.appleLink = savedID ?? record.appleLink
                        try retainManualReview(&record, reason: "Calendar accepted the save but its committed copy could not be read back. Restore its link before retrying; no replacement will be created.", store: store, issues: &issues, forcePersist: true)
                        continue
                    }
                    persistedEvent = saved
                }
                let updated = fingerprint(persistedEvent)
                if updated != desired {
                    record.appleLink = persistedEvent.eventIdentifier
                    // Do not acknowledge a projection we did not intend to write.
                    try retainManualReview(&record, reason: "Calendar normalized the saved copy differently from DayOS. Review the saved dates or recurrence before another write.", store: store, issues: &issues, forcePersist: true)
                    continue
                }
                if hadReview || record.appleLink != persistedEvent.eventIdentifier || record.appleCopyBaseline != updated {
                    if hadReview { clearCopyReview(&record) }
                    record.appleLink = persistedEvent.eventIdentifier
                    record.appleCopyBaseline = updated
                    try store.persistEdit(record)
                }
                count += 1
            }
            for var record in store.allWorkspaceRecords where record.deleted && ["event", "task"].contains(record.kind) && !blocked.contains(record.id) {
                try Task.checkCancellation()
                if !store.endpoint.isEmpty && (!store.connected || store.pendingRecordIDs.contains(record.id)) { continue }
                guard record.appleDeleteRequested == true, record.appleIssue == nil,
                      (record.appleTarget ?? (record.kind == "event" ? "calendar" : "reminders")) == "calendar",
                      record.appleBaseline == nil || record.appleOriginalRemoved == true,
                      record.appleLink != nil || record.appleCopyBaseline != nil else { continue }
                guard let start = date(record.start) ?? date(record.due),
                      let calendar = eventStore.calendar(withIdentifier: calendarID),
                      calendar.allowsContentModifications else {
                    try retainManualReview(&record, reason: "Cannot locate the Calendar copy for deletion with its current schedule or calendar. Restore the DayOS item and review its link before requesting removal again.", store: store, issues: &issues)
                    continue
                }
                let url = URL(string: "dayos://event/\(record.id)")!
                guard case .found(let event) = locateCopy(record, start: start, calendar: calendar, url: url) else {
                    try retainManualReview(&record, reason: "The Calendar copy is missing or ambiguous. Restore the DayOS item and correct the link before requesting removal again.", store: store, issues: &issues)
                    continue
                }
                // A record-level delete must never silently remove a recurring series.
                guard !event.hasRecurrenceRules, !event.isDetached else {
                    try retainManualReview(&record, reason: "A repeating or detached Calendar copy requires manual series review in Calendar. No Apple occurrence was removed.", store: store, issues: &issues)
                    continue
                }
                guard record.appleCopyBaseline == fingerprint(event) || record.appleCopyBaseline == fingerprint(event, civilAllDay: false) else {
                    // Do not leave a changed copy stranded behind a transient status.
                    // Restoration is required before either version can be selected.
                    let message = "Calendar copy changed in Apple: " + record.title
                    record.appleIssue = message + "\nRestore the DayOS item before reviewing the changed Calendar copy. Neither version was removed."
                    record.appleObserved = nil
                    record.appleResolution = nil
                    try store.persistEdit(record)
                    issues.append(message)
                    continue
                }
                try eventStore.remove(event, span: .thisEvent, commit: true)
                record.appleDeleteRequested = nil
                record.appleDeleteSeries = nil
                record.appleApproved = nil
                record.appleLink = nil
                record.appleCopyBaseline = nil
                record.appleCopyRemoved = true
                try store.persistEdit(record)
            }
            status = issues.isEmpty ? "Synced \(count) approved event(s) to the DayOS calendar" : issues.joined(separator: " · ")
        } catch { status = "Calendar sync unavailable: \(error.localizedDescription)" }
    }

    private enum CopyLookup {
        case missing, ambiguous, found(EKEvent)
    }

    /// EventKit caps a single event predicate at four years. Query bounded chunks
    /// so that the entire existing six-year lookup window is actually searched.
    /// A recurring series may return many occurrences with one calendar item ID.
    /// Never choose an arbitrary occurrence when the saved anchor cannot be found.
    private func locateCopy(_ record: Record, start: Date, calendar: EKCalendar, url: URL) -> CopyLookup {
        let linked = record.appleLink.flatMap { eventStore.event(withIdentifier: $0) }
            .flatMap { $0.calendar.calendarIdentifier == calendar.calendarIdentifier && $0.url == url ? $0 : nil }
        let dates = Calendar.current
        let lower = dates.date(byAdding: .year, value: -1, to: start) ?? start
        let upper = dates.date(byAdding: .year, value: 5, to: start) ?? start
        var cursor = lower
        var matches: [EKEvent] = []
        while cursor < upper {
            guard let next = dates.date(byAdding: .year, value: 2, to: cursor), next > cursor else { break }
            let end = min(next, upper)
            let predicate = eventStore.predicateForEvents(withStart: cursor, end: end, calendars: [calendar])
            matches += eventStore.events(matching: predicate).filter { $0.url == url }
            cursor = end
        }
        let candidates = matches + (linked.map { [$0] } ?? [])
        let identities = Set(candidates.map(\.calendarItemIdentifier))
        guard identities.count <= 1 else { return .ambiguous }
        guard let first = linked ?? matches.first else { return .missing }
        if candidates.contains(where: { $0.hasRecurrenceRules || $0.isDetached }) {
            // A detached exception can share a series identity but is not a safe
            // target for series-wide writes or deletion.
            if candidates.contains(where: { $0.isDetached }) { return .ambiguous }
            let anchored = candidates.filter {
                $0.hasRecurrenceRules &&
                Self.sameAnchor(start, $0.startDate, allDay: $0.isAllDay, calendar: calendarFor($0))
            }
            // A direct identifier lookup may return another occurrence of a series.
            // Deduplicate repeated query results by identity AND occurrence date.
            let keys = Set(anchored.map { event in
                [event.eventIdentifier ?? "", event.startDate.ISO8601Format(),
                 event.occurrenceDate?.ISO8601Format() ?? ""].map { "\($0.utf8.count):" + $0 }.joined()
            })
            guard keys.count == 1, let anchor = anchored.first else { return .ambiguous }
            return .found(anchor)
        }
        guard Set(candidates.map(\.eventIdentifier)).count == 1 else { return .ambiguous }
        return .found(first)
    }

    private static func sameAnchor(_ lhs: Date, _ rhs: Date, allDay: Bool, calendar: Calendar) -> Bool {
        allDay ? PlannerDates.dayKey(lhs) == PlannerDates.dayKey(rhs, calendar: calendar) : lhs == rhs
    }

    private func calendarFor(_ event: EKEvent) -> Calendar {
        var calendar = Calendar.current
        if let zone = event.timeZone { calendar.timeZone = zone }
        return calendar
    }

    private func fingerprint(_ event: EKEvent, civilAllDay: Bool = true) -> String {
        Self.fingerprint(title: event.title ?? "", notes: event.notes ?? "", start: event.startDate, end: event.endDate, allDay: event.isAllDay, rules: event.recurrenceRules, calendar: calendarFor(event), civilAllDay: civilAllDay)
    }

    private func retainManualReview(_ record: inout Record, reason: String, store: AppStore, issues: inout [String], forcePersist: Bool = false) throws {
        let before = record
        let message = "Apple Calendar copy change cannot be represented safely: " + record.title
        record.appleIssue = message + "\n" + reason
        record.appleObserved = nil
        record.appleResolution = nil
        if forcePersist || record != before { try store.persistEdit(record) }
        issues.append(message)
    }

    private func clearCopyReview(_ record: inout Record) {
        record.appleIssue = nil
        record.appleObserved = nil
        record.appleResolution = nil
    }

    /// A display-only snapshot. Never use this approximation as an imported record.
    private func previewCopy(_ event: EKEvent, into record: Record) -> Record {
        var preview = record
        preview.title = event.title ?? ""
        preview.body = event.notes ?? ""
        let calendar = calendarFor(event)
        if event.isAllDay, let start = event.startDate, let end = event.endDate {
            let keys = CalendarImportPlanner.allDayKeys(start: start, end: end, calendar: calendar)
            preview.start = keys.start; preview.end = keys.end
        } else {
            if let start = event.startDate { preview.start = start.ISO8601Format() }
            if let end = event.endDate { preview.end = end.ISO8601Format() }
        }
        if record.kind == "event" { preview.allDay = event.isAllDay }
        let recurrence = Self.recurrenceValue(event.recurrenceRules)
        preview.recurrence = recurrence.supported ? recurrence.value : "Unsupported Apple recurrence"
        return preview
    }

    private func copyComparison(local: Record, apple: Record) -> String {
        // The full values remain in their respective stores. Limit the synchronized
        // review preview to well below the server's 8,000-byte appleIssue cap.
        func preview(_ value: String) -> String { String(value.prefix(300)) + (value.count > 300 ? "…" : "") }
        var fields = ["Neither version was overwritten. Compare DayOS and Apple Calendar before choosing."]
        if local.title != apple.title { fields.append("Title — DayOS: \(preview(local.title)) | Apple: \(preview(apple.title))") }
        if local.body != apple.body { fields.append("Notes — DayOS: \(preview(local.body)) | Apple: \(preview(apple.body))") }
        if local.start != apple.start || local.end != apple.end || local.allDay != apple.allDay {
            fields.append("Dates — DayOS: \(local.start) – \(local.end) | Apple: \(apple.start) – \(apple.end)")
        }
        if local.recurrence != apple.recurrence { fields.append("Recurrence differs.") }
        // A Character may contain many Unicode scalars. Bound by bytes, not grapheme count.
        return String(decoding: fields.joined(separator: "\n").utf8.prefix(6000), as: UTF8.self)
    }

    static func fingerprint(title: String, notes: String, start: Date, end: Date, allDay: Bool, rules: [EKRecurrenceRule]?, calendar: Calendar = .current, civilAllDay: Bool = true) -> String {
        func values(_ numbers: [NSNumber]?) -> String { (numbers ?? []).map(\.stringValue).sorted().joined(separator: ",") }
        let recurrence = (rules ?? []).map { rule in
            let days = (rule.daysOfTheWeek ?? []).map { "\($0.dayOfTheWeek.rawValue):\($0.weekNumber)" }.sorted().joined(separator: ",")
            let monthDays = values(rule.daysOfTheMonth)
            let base = "\(rule.frequency.rawValue)|\(rule.interval)|\(days)|\(monthDays)"
            let extended = [values(rule.monthsOfTheYear), values(rule.weeksOfTheYear),
                            values(rule.daysOfTheYear), values(rule.setPositions),
                            rule.recurrenceEnd?.endDate?.ISO8601Format() ?? "",
                            rule.recurrenceEnd.map { String($0.occurrenceCount) } ?? ""]
            // Keep hashes from prior releases stable for the recurrence fields they already covered.
            return extended.allSatisfy(\.isEmpty) ? base : base + "|" + extended.joined(separator: "|")
        }
        // EventKit may report an all-day end as next midnight or 23:59:59 of the last day; both map to one exclusive key.
        let civil = allDay && civilAllDay ? CalendarImportPlanner.allDayKeys(start: start, end: end, calendar: calendar) : nil
        let startKey = civil?.start ?? start.ISO8601Format()
        let endKey = civil?.end ?? end.ISO8601Format()
        let fields = [title, notes, startKey, endKey, String(allDay)] + recurrence
        let encoded = fields.map { "\($0.utf8.count):" + $0 }.joined()
        return Capture.stableID("copy", encoded)
    }

    private func date(_ value: String) -> Date? {
        PlannerDates.calendarInstant(value)
    }

    func importedCopy(_ event: EKEvent, into record: Record, desired: String) -> Record? {
        guard !event.isDetached else { return nil }
        if record.kind == "task" {
            // A task deadline and scheduled session have different meanings; never infer one from the other.
            // EventKit may populate occurrenceDate on a standalone synthetic event; only recurring occurrences are unsafe here.
            guard !event.hasRecurrenceRules || event.occurrenceDate == nil else { return nil }
            guard Self.fingerprint(title: record.title, notes: record.body, start: event.startDate, end: event.endDate, allDay: event.isAllDay, rules: event.recurrenceRules, calendar: calendarFor(event)) == desired,
                  let title = event.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.utf8.count <= 1000,
                  (event.notes ?? "").utf8.count <= 200_000 else { return nil }
            var imported = record
            imported.title = title
            imported.body = event.notes ?? ""
            imported.appleCopyBaseline = fingerprint(event)
            return imported
        }
        // Standalone synthetic events may expose occurrenceDate; recurring occurrences still require review.
        guard record.kind == "event", !event.hasRecurrenceRules || event.occurrenceDate == nil else { return nil }
        // All-day events are civil dates; EventKit may report a provider timezone that must not reject them.
        if !event.isAllDay, let zone = event.timeZone, zone != TimeZone.current { return nil }
        let recurrence = Self.recurrenceValue(event.recurrenceRules)
        guard recurrence.supported else { return nil }
        let start: String
        let end: String
        if event.isAllDay {
            let keys = CalendarImportPlanner.allDayKeys(start: event.startDate, end: event.endDate, calendar: calendarFor(event))
            start = keys.start
            end = keys.end
            guard end > start else { return nil }
        } else {
            start = event.startDate.ISO8601Format()
            end = event.endDate.ISO8601Format()
        }
        guard event.endDate > event.startDate,
              let title = event.title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.utf8.count <= 1000 else { return nil }
        let notes = event.notes ?? ""
        guard notes.utf8.count <= 200_000 else { return nil }
        var imported = record
        imported.title = title
        imported.body = notes
        imported.start = start
        imported.end = end
        imported.allDay = event.isAllDay
        imported.recurrence = recurrence.value
        imported.appleCopyBaseline = fingerprint(event)
        return imported
    }

    private static func recurrenceValue(_ rules: [EKRecurrenceRule]?) -> (supported: Bool, value: String?) {
        guard let rules, !rules.isEmpty else { return (true, nil) }
        guard rules.count == 1, let rule = rules.first, (1...99).contains(rule.interval),
              rule.recurrenceEnd == nil,
              (rule.monthsOfTheYear ?? []).isEmpty, (rule.weeksOfTheYear ?? []).isEmpty,
              (rule.daysOfTheYear ?? []).isEmpty, (rule.setPositions ?? []).isEmpty else { return (false, nil) }
        let frequency: String
        switch rule.frequency {
        case .daily: frequency = "DAILY"
        case .weekly: frequency = "WEEKLY"
        case .monthly: frequency = "MONTHLY"
        default: return (false, nil)
        }
        let weekdays: [EKWeekday: String] = [.monday: "MO", .tuesday: "TU", .wednesday: "WE",
                                             .thursday: "TH", .friday: "FR", .saturday: "SA", .sunday: "SU"]
        let days = (rule.daysOfTheWeek ?? []).map { day -> (String, Int)? in
            guard day.weekNumber == 0, let code = weekdays[day.dayOfTheWeek] else { return nil }
            return (code, day.dayOfTheWeek.rawValue)
        }
        guard days.allSatisfy({ $0 != nil }) else { return (false, nil) }
        let monthDays = (rule.daysOfTheMonth ?? []).map(\.intValue)
        guard monthDays.count <= 1, monthDays.allSatisfy({ (1...31).contains($0) }) else { return (false, nil) }
        var fields = ["FREQ=" + frequency]
        if rule.interval != 1 { fields.append("INTERVAL=\(rule.interval)") }
        if !days.isEmpty {
            fields.append("BYDAY=" + days.compactMap { $0 }.sorted { $0.1 < $1.1 }.map { $0.0 }.joined(separator: ","))
        }
        if let monthDay = monthDays.first { fields.append("BYMONTHDAY=\(monthDay)") }
        return (true, fields.joined(separator: ";"))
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
