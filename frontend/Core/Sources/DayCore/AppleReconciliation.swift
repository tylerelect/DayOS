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
