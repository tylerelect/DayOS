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
