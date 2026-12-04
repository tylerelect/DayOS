import Foundation

public struct Record: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: String
    /// One-shot explicit conversion request; cleared by the server on acknowledgement.
    public var conversionIntent: String? = nil
    public var title: String
    public var body: String
    public var project: String
    public var due: String
    public var start: String
    public var end: String
    public var done: Bool
    public var completedAt: String? = nil
    public var reminderSnoozedUntil: String? = nil
    public var parent: String? = nil
    public var estimatedMinutes: Int? = nil
    /// Civil day of an approved study booking is interpreted in this IANA zone.
    public var studyTimeZone: String? = nil
    public var projectPlan: ProjectPlan? = nil
    public var priority: String? = nil
    public var purged: Bool? = nil
    public var allDay: Bool? = nil
    public var calendarOverride: Bool? = nil
    public var profile: String? = nil
    public var recurrence: String? = nil
    public var appleCopyBaseline: String?
    public var appleCopyRemoved: Bool?
    public var appleIdentity: String?
    public var appleContainer: String?
    public var appleObserved: String?
    public var appleIssue: String?
    public var appleResolution: String?
    public var appleBaseline: String?
    /// Saved original reminder alarm, independent from the original content fingerprint.
    public var appleAlarmBaseline: String?
    public var appleAlarmIssue: String?
    /// Versioned, pinned original-alarm review; empty explicitly clears it.
    public var appleAlarmReview: String?
    public var appleDeleteRequested: Bool?
    public var appleRecurringReminder: Bool?
    public var appleRecurringEvent: Bool?
    public var appleFutureEvents: Bool?
    public var appleCompletionOf: String?
    public var appleDeleteSeries: Bool?
    public var appleOriginalRemoved: Bool?

    /// The copy and original-item bridges share the existing review fields on the wire.
    public var hasCalendarCopyReview: Bool {
        appleIssue?.hasPrefix("Calendar copy changed in Apple: ") == true ||
        appleIssue?.hasPrefix("Apple Calendar copy change cannot be represented safely: ") == true
    }
    public var calendarCopyNeedsManualReview: Bool {
        hasCalendarCopyReview && (deleted || appleIssue?.hasPrefix("Apple Calendar copy change cannot be represented safely: ") == true)
    }

    public var hasLinkedAppleItem: Bool { appleBaseline != nil || appleLink != nil }
    public var canConvertInPlace: Bool {
        ["task", "event"].contains(kind) && ["Manual", "Web"].contains(source) && model.isEmpty && !done && !deleted && purged != true && completedAt == nil && (parent ?? "").isEmpty && (recurrence ?? "").isEmpty && appleApproved != true && [appleLink, appleIdentity, appleContainer, appleBaseline, appleCopyBaseline, appleObserved, appleIssue, appleResolution, appleCompletionOf].allSatisfy { ($0 ?? "").isEmpty } && appleAlarmBaseline == nil && appleAlarmIssue == nil && appleAlarmReview == nil && appleRecurringEvent == nil && appleRecurringReminder == nil && appleFutureEvents != true && appleDeleteRequested != true && appleDeleteSeries != true && appleOriginalRemoved != true && appleCopyRemoved != true && calendarOverride != true && conversionIntent == nil
    }
    /// A separately created record never inherits recurrence, provider identity, approval,
    /// completion or study provenance. In-place conversion has the same clean field mapping.
    public func convertedDraft(inPlace: Bool, start: String, end: String, allDay: Bool = false, due: String = "", estimate: Int? = nil) -> Record {
        let target = kind == "task" ? "event" : "task"
        var result = Record(id: inPlace ? id : UUID().uuidString.lowercased(), kind: target, title: title, body: body, project: project, due: target == "task" ? due : "", start: start, end: end, source: inPlace ? source : "Manual", model: inPlace ? model : "", created: inPlace ? created : Date().ISO8601Format(), revision: inPlace ? revision : 0)
        result.profile = profile
        if target == "event" { result.allDay = allDay; result.reminderSnoozedUntil = "" }
        else { result.estimatedMinutes = estimate }
        if inPlace { result.conversionIntent = "v1:\(kind):\(revision)" }
        return result
    }
    public var priorityLabel: String? {
        guard let priority, ["low", "medium", "high"].contains(priority) else { return nil }
        return priority.capitalized + " priority"
    }
    public var priorityRank: Int {
        switch priority { case "high": 0; case "medium": 1; case "low": 2; default: 3 }
    }
    public var confirmedDeletion: Record {
        var record = self
        record.deleted = true
        record.appleFutureEvents = nil
        record.appleDeleteRequested = hasLinkedAppleItem ? true : nil
        record.appleDeleteSeries = appleRecurringReminder == true ? true : nil
        return record
    }
    /// Only values that can be represented in the corresponding original Apple item.
    public var originalAppleValues: [String] {
        if kind == "event" { return [title, body, canonicalAppleDate(start), canonicalAppleDate(end), allDay == true ? "1" : "0"] }
        return [title, body, due, done ? "1" : "0"]
    }
    private func canonicalAppleDate(_ value: String) -> String {
        if allDay == true { return value }
        return PlannerDates.instant(value)?.ISO8601Format() ?? value
    }
    public var appleLink: String? = nil
    public var appleApproved: Bool? = nil
    public var appleTarget: String? = nil
    public var deleted: Bool
    public var source: String
    public var model: String
    public var created: String
    public var revision: Int64

    public init(id: String = UUID().uuidString.lowercased(), kind: String, title: String, body: String = "", project: String = "", due: String = "", start: String = "", end: String = "", done: Bool = false, deleted: Bool = false, source: String = "Manual", model: String = "", created: String = Date().ISO8601Format(), revision: Int64 = 0) {
        self.id = id; self.kind = kind; self.title = title; self.body = body; self.project = project; self.due = due; self.start = start; self.end = end; self.done = done; self.deleted = deleted; self.source = source; self.model = model; self.created = created; self.revision = revision
    }
    /// Fit generated or imported text to the server's UTF-8 field limits before queuing it.
    public mutating func fitImportedTextToWireLimits() {
        title = Self.utf8Prefix(title, limit: 1000)
        body = Self.utf8Prefix(body, limit: 200000)
        source = Self.utf8Prefix(source, limit: 1000)
        model = Self.utf8Prefix(model, limit: 256)
    }

    private static func utf8Prefix(_ value: String, limit: Int) -> String {
        let bytes = value.utf8
        guard bytes.count > limit else { return value }
        var end = bytes.index(bytes.startIndex, offsetBy: limit)
        // Back up over continuation bytes so decoding never changes a partial scalar.
        while bytes[end] & 0xC0 == 0x80 {
            bytes.formIndex(before: &end)
        }
        return String(decoding: bytes[..<end], as: UTF8.self)
    }

    public func originalAppleDifferences(from other: Self) -> [String] {
        var result: [String] = []
        if title != other.title { result.append("Title: \(other.title) → \(title)") }
        if body != other.body { result.append("Apple notes differ") }
        if kind == "event" {
            if canonicalAppleDate(start) != other.canonicalAppleDate(other.start) { result.append("Start: \(other.start) → \(start)") }
            if canonicalAppleDate(end) != other.canonicalAppleDate(other.end) { result.append("End: \(other.end) → \(end)") }
            if (allDay == true) != (other.allDay == true) { result.append("All-day setting differs") }
        } else {
            if due != other.due { result.append("Due: \(other.due) → \(due)") }
            if done != other.done { result.append(done ? "Apple marked complete" : "Apple reopened") }
        }
        return result.isEmpty ? ["Apple sync baseline requires review."] : result
    }

    public func differences(from other: Self) -> [String] {
        var result: [String] = []
        if kind != other.kind { result.append("Type: \(other.kind) → \(kind)") }
        if title != other.title { result.append("Title: \(other.title) → \(title)") }
        if due != other.due { result.append("Due: \(other.due.isEmpty ? "None" : other.due) → \(due.isEmpty ? "None" : due)") }
        let thisPriority = priority.flatMap { $0.isEmpty ? nil : $0 } ?? "none"
        let otherPriority = other.priority.flatMap { $0.isEmpty ? nil : $0 } ?? "none"
        if thisPriority != otherPriority { result.append("Priority: \(otherPriority.capitalized) → \(thisPriority.capitalized)") }
        if body != other.body { result.append("Details differ") }
        if project != other.project { result.append("Project: \(other.project.isEmpty ? "None" : other.project) → \(project.isEmpty ? "None" : project)") }
        if parent != other.parent { result.append("Parent: \(other.parent ?? "None") → \(parent ?? "None")") }
        if projectPlan != other.projectPlan { result.append("Project plan: \(other.projectPlan?.reviewDescription ?? "None") → \(projectPlan?.reviewDescription ?? "None")") }
        if estimatedMinutes != other.estimatedMinutes { result.append("Planned minutes: \(other.estimatedMinutes.map { String($0) } ?? "None") → \(estimatedMinutes.map { String($0) } ?? "None")") }
        if !sameScheduleValue(start, other.start) { result.append("Start: \(other.scheduleValue(other.start)) → \(scheduleValue(start))") }
        if !sameScheduleValue(end, other.end) { result.append("End: \(other.scheduleValue(other.end)) → \(scheduleValue(end))") }
        if PlannerDates.isAllDay(self) != PlannerDates.isAllDay(other) {
            result.append("All-day: \(PlannerDates.isAllDay(other) ? "Yes" : "No") → \(PlannerDates.isAllDay(self) ? "Yes" : "No")")
        }
        if (calendarOverride == true) != (other.calendarOverride == true) { result.append("Calendar override: \(other.calendarOverride == true ? "On" : "Off") → \(calendarOverride == true ? "On" : "Off")") }
        if profile != other.profile { result.append("Profile: \(other.profile ?? "None") → \(profile ?? "None")") }
        if recurrence != other.recurrence { result.append("Repeat: \(other.recurrence ?? "None") → \(recurrence ?? "None")") }
        if done != other.done { result.append(done ? "Marked complete" : "Reopened") }
        if deleted != other.deleted { result.append(deleted ? "Deleted" : "Restored") }
        if source != other.source { result.append("Source: \(other.source) → \(source)") }
        if model != other.model { result.append("Model: \(other.model.isEmpty ? "None" : other.model) → \(model.isEmpty ? "None" : model)") }
        func metadata(_ label: String, _ old: String?, _ new: String?) {
            guard old != new else { return }
            result.append("\(label): \(old ?? "None") → \(new ?? "None")")
        }
        func flag(_ label: String, _ old: Bool?, _ new: Bool?) {
            guard old != new else { return }
            result.append("\(label): \(old.map { $0 ? "Yes" : "No" } ?? "Unspecified") → \(new.map { $0 ? "Yes" : "No" } ?? "Unspecified")")
        }
        if kind == "event" || other.kind == "event" { flag("Stored all-day flag", other.allDay, allDay) }
        if start != other.start && sameScheduleValue(start, other.start) && (start.count == 10) != (other.start.count == 10) { metadata("Start date representation", other.start, start) }
        if end != other.end && sameScheduleValue(end, other.end) && (end.count == 10) != (other.end.count == 10) { metadata("End date representation", other.end, end) }
        metadata("Completion history", other.completedAt, completedAt)
        if (other.reminderSnoozedUntil ?? "") != (reminderSnoozedUntil ?? "") {
            let old = other.reminderSnoozedUntil.flatMap { $0.isEmpty ? nil : $0 } ?? "None"
            let new = reminderSnoozedUntil.flatMap { $0.isEmpty ? nil : $0 } ?? "None"
            result.append("Reminder snooze: \(old) → \(new)")
        }
        metadata("Created", other.created, created)
        metadata("Apple copy baseline", other.appleCopyBaseline, appleCopyBaseline)
        flag("Apple copy removed", other.appleCopyRemoved, appleCopyRemoved)
        metadata("Apple item identity", other.appleIdentity, appleIdentity)
        metadata("Apple calendar or list", other.appleContainer, appleContainer)
        metadata("Observed Apple version", other.appleObserved, appleObserved)
        metadata("Apple review issue", other.appleIssue, appleIssue)
        metadata("Apple resolution", other.appleResolution, appleResolution)
        metadata("Apple sync baseline", other.appleBaseline, appleBaseline)
        metadata("Original Apple alarm baseline", other.appleAlarmBaseline, appleAlarmBaseline)
        metadata("Original Apple alarm review", other.appleAlarmIssue, appleAlarmIssue)
        metadata("Original Apple alarm decision", other.appleAlarmReview, appleAlarmReview)
        flag("Apple event repeats", other.appleRecurringEvent, appleRecurringEvent)
        flag("Future occurrences", other.appleFutureEvents, appleFutureEvents)
        metadata("Apple completion source", other.appleCompletionOf, appleCompletionOf)
        flag("Apple reminder repeats", other.appleRecurringReminder, appleRecurringReminder)
        flag("Delete Apple series", other.appleDeleteSeries, appleDeleteSeries)
        flag("Apple original removed", other.appleOriginalRemoved, appleOriginalRemoved)
        metadata("Apple copy link", other.appleLink, appleLink)
        flag("Apple copy approved", other.appleApproved, appleApproved)
        metadata("Apple destination", other.appleTarget, appleTarget)
        flag("Apple deletion requested", other.appleDeleteRequested, appleDeleteRequested)
        flag("Permanently removed", other.purged, purged)
        if result.isEmpty { result.append("No planner-field differences; refresh to reconcile sync metadata.") }
        return result
    }

    private func sameScheduleValue(_ lhs: String, _ rhs: String) -> Bool {
        if let lhsDate = PlannerDates.calendarInstant(lhs), let rhsDate = PlannerDates.calendarInstant(rhs) {
            return lhsDate == rhsDate
        }
        return lhs == rhs
    }

    private func scheduleValue(_ value: String) -> String {
        guard !value.isEmpty else { return "Unscheduled" }
        guard let date = PlannerDates.calendarInstant(value) else { return value }
        return date.formatted(date: .abbreviated, time: value.count == 10 || PlannerDates.isAllDay(self) ? .omitted : .standard)
    }
}
