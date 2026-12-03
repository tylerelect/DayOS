import Foundation

/// A quote match is a minimum evidence check, not a guarantee of model interpretation.
public enum SuggestionEvidence {
    public static func normalized(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split { !$0.isLetter && !$0.isNumber }.joined(separator: " ").lowercased()
    }
    public static func isSupported(title: String, quote: String, source: Record) -> Bool {
        let q = normalized(quote), t = normalized(title)
        guard source.kind == "source", !source.deleted, !t.isEmpty, q.count >= 10, q.count <= 500,
              !(t == "review project assignments" || t == "check assignments" || t == "review schedule") else { return false }
        return normalized(source.title + " " + source.body).contains(q)
    }
    public static func explicitDue(_ due: String, source: Record) -> String {
        guard due.count == 10, let date = PlannerDates.calendarInstant(due), PlannerDates.dayKey(date) == due,
              (source.title + " " + source.body).contains(due) else { return "" }
        return due
    }
}
