import Foundation

/// Portable keys for reconciling EventKit items across devices. Local EventKit IDs are intentionally excluded.
public enum CalendarIdentity {
    public static func source(_ identifier: String, title: String, type: String) -> String {
        identifier.isEmpty ? type + "|" + title : identifier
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
