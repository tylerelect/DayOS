import Foundation

/// Chooses how to reconcile one identified Apple item against the last shared content.
public enum AppleReconciliation: Equatable, Sendable {
    case importApple, writeApple, removeApple, conflict, wait

    public static func decide(
        _ record: Record, current: String, observed: String, canWrite: Bool
    ) -> Self {
        if record.deleted && (record.appleDeleteRequested != true || record.appleOriginalRemoved == true) { return .wait }
        let choice = record.appleObserved == observed ? record.appleResolution : nil
        if choice == "apple" || (!record.deleted && current == observed) ||
            (!record.deleted && record.appleBaseline == current && choice == nil) {
            return .importApple
        }
        if record.deleted && record.appleRecurringReminder == true && record.appleDeleteSeries != true {
            return .conflict
        }
        if record.appleBaseline == observed || choice == "dayos" {
            guard canWrite else { return .wait }
            return record.deleted ? .removeApple : .writeApple
        }
        return .conflict
    }


    /// A later open occurrence can replace the same EventKit identity. Retain the acknowledged completion.
    public static func shouldArchiveCompletion(_ previous: Record, next: Record, current: String) -> Bool {
        previous.appleRecurringReminder == true && previous.done && !previous.deleted &&
            previous.appleBaseline == current && !next.done && !previous.due.isEmpty && next.due > previous.due
    }
}

/// Calendar copies use their own baseline and a choice pinned to both versions.
/// This policy is independent of EventKit and cannot authorize an unsafe import.
public enum AppleCopyReconciliation: Equatable, Sendable {
    case acknowledge, importApple, writeApple, review

    /// Encode the complete reviewed pair and its identity without delimiter ambiguity.
    /// The EventKit adapter hashes this payload; a changed identity or baseline must
    /// invalidate an old choice even if the visible title and dates are identical.
    public static func reviewPayload(recordID: String, desired: String, observed: String,
                                     baseline: String?, calendarID: String, itemID: String,
                                     eventID: String, occurrence: String?, timeZone: String?) -> String {
        [recordID, desired, observed, baseline ?? "", calendarID, itemID, eventID,
         occurrence ?? "", timeZone ?? ""].map { "\($0.utf8.count):" + $0 }.joined()
    }

    public static func decide(
        desired: String, observed: String, appleUnchanged: Bool,
        dayOSUnchanged: Bool, reviewing: Bool, pinnedChoice: String?,
        representable: Bool, safeToWrite: Bool
    ) -> Self {
        if desired == observed { return .acknowledge }
        if reviewing {
            if pinnedChoice == "apple", representable { return .importApple }
            if pinnedChoice == "dayos", representable, safeToWrite { return .writeApple }
            return .review
        }
        if appleUnchanged, safeToWrite { return .writeApple }
        if dayOSUnchanged, representable { return .importApple }
        return .review
    }
}

/// An original reminder's saved alarm is separate from its due date and work interval.
public enum OriginalReminderAlarm {
    public static let none = "v1:none"
    public static let unsupported = "v1:unsupported"
    public static let inactive = "v1:inactive"
    public static func value(_ date: Date?) -> String {
        guard let date else { return none }
        return "v1:" + Date(timeIntervalSince1970: floor(date.timeIntervalSince1970 / 60) * 60).ISO8601Format()
    }
    public static func date(_ value: String) -> Date? {
        guard value.hasPrefix("v1:") else { return nil }
        return PlannerDates.instant(String(value.dropFirst(3)))
    }
    public static func localValue(_ record: Record) -> String {
        value(record.reminderSnoozedUntil.flatMap(PlannerDates.instant))
    }
    /// A choice is pinned to the record's current baseline, local time, observed
    /// native time and stable list identity. It cannot authorize a changed pair.
    public struct Review: Equatable, Sendable {
        public let baseline: String
        public let local: String
        public let observed: String
        public let container: String
        public var choice: String
        public init(baseline: String?, local: String, observed: String, container: String, choice: String = "") {
            self.baseline = baseline ?? ""; self.local = local; self.observed = observed
            self.container = container; self.choice = choice
        }
        public init?(_ raw: String?) {
            guard let raw else { return nil }
            let parts = raw.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 6, parts[0] == "v1", !parts[4].isEmpty,
                  ["", "apple", "dayos"].contains(parts[5]),
                  parts[2] == OriginalReminderAlarm.none || OriginalReminderAlarm.date(parts[2]) != nil,
                  parts[3] == OriginalReminderAlarm.none || OriginalReminderAlarm.date(parts[3]) != nil else { return nil }
            self.init(baseline: parts[1], local: parts[2], observed: parts[3], container: parts[4], choice: parts[5])
        }
        public var encoded: String { ["v1", baseline, local, observed, container, choice].joined(separator: "|") }
        public func matches(_ other: Self) -> Bool {
            baseline == other.baseline && local == other.local && observed == other.observed && container == other.container
        }
        public func matches(_ record: Record) -> Bool {
            baseline == (record.appleAlarmBaseline ?? "") && local == OriginalReminderAlarm.localValue(record) && container == record.appleContainer
        }
        public static func label(_ value: String) -> String {
            OriginalReminderAlarm.date(value)?.formatted(date: .abbreviated, time: .shortened) ?? "No saved alarm"
        }
    }
    public enum Decision { case adopt, write, review, unsupported }
    public static func decide(baseline: String?, local: String, observed: String) -> Decision {
        guard observed != unsupported else { return .unsupported }
        guard let baseline, baseline == none || date(baseline) != nil else {
            // First observation never authorizes rewriting an existing native alarm.
            return local == none || local == observed ? .adopt : .review
        }
        if local == observed || local == baseline { return .adopt }
        if observed == baseline { return .write }
        return .review
    }
}
