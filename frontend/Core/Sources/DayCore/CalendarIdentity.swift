import Foundation

/// Portable keys for reconciling EventKit items across devices. Local EventKit IDs are intentionally excluded.
public enum CalendarIdentity {
    public static func source(_ identifier: String, title: String, type: String) -> String {
        identifier.isEmpty ? type + "|" + title : identifier
    }

    /// EventKit source identifiers are local database identifiers, not account IDs.
    /// Local-only calendars must stay isolated; cloud calendars use the provider's visible scope.
    public static func portableSource(localIdentifier: String, title: String, type: String, localOnly: Bool) -> String {
        let scope = localOnly ? ["local", type, localIdentifier] : ["provider", type, title]
        return scope.map { "\($0.utf8.count):\($0)" }.joined()
    }

    /// External item IDs already identify the series. Recurrence rule edits must not change its key.
    public static func occurrenceKey(externalID: String, occurrence: String) -> String {
        [externalID, occurrence].map { "\($0.utf8.count):\($0)" }.joined()
    }

    /// A v2 external anchor is stable across calendar renames; its scope is separate.
    public static func externalAnchor(_ identity: String?) -> String? {
        guard let identity, identity.hasPrefix("ev2-") else { return nil }
        let parts = identity.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[1].count == 40, parts[2].count == 40 else { return nil }
        return String(parts[1])
    }

    /// Content-only legacy migration is never allowed to carry deletion or an old review decision.
    public static func canRelinkUnchanged(_ old: Record, to remote: Record, observedBaseline: String?) -> Bool {
        old.kind == "event" && !old.deleted && old.purged != true && old.appleIssue == nil &&
        old.appleResolution == nil && old.appleDeleteRequested != true && old.appleFutureEvents != true &&
        observedBaseline != nil && old.appleBaseline == observedBaseline &&
        old.originalAppleValues == remote.originalAppleValues && old.appleRecurringEvent == remote.appleRecurringEvent
    }

    public static func container(source: String, title: String, type: String) -> String {
        [source, title, type].map { "\($0.utf8.count):\($0)" }.joined()
    }

    public static func event(source: String, calendar: String, externalID: String,
                             fallback: String, recurrence: String, occurrence: String) -> String {
        let item = externalID.isEmpty ? "content|" + fallback : "external|" + externalID
        return [source, calendar, item, recurrence, occurrence].map { "\($0.utf8.count):\($0)" }.joined()
    }
}
