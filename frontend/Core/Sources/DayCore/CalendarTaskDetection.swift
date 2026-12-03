import Foundation

public enum CalendarTaskDetection {
    public static func candidates(_ records: [Record], knownIDs: Set<String>, now: Date = Date()) -> [Record] {
        let actionWords: Set<String> = ["workout", "exercise", "gym", "homework", "study", "studying", "assignment", "revision", "practice"]
        let passiveWords: Set<String> = ["meeting", "appointment", "mass", "church", "lecture", "service", "class"]
        let tasks = records.filter { $0.kind == "task" && !$0.deleted }
        return records.filter { event in
            guard event.kind == "event", !event.deleted, event.id.count <= 119,
                  let start = PlannerDates.calendarInstant(event.start), let end = PlannerDates.calendarInstant(event.end), end > start,
                  end > now.addingTimeInterval(-7 * 86400), !knownIDs.contains("work-" + event.id) else { return false }
            let words = Set(event.title.lowercased().split { !$0.isLetter }.map(String.init))
            return !actionWords.isDisjoint(with: words) && passiveWords.isDisjoint(with: words) && !tasks.contains { $0.title.caseInsensitiveCompare(event.title) == .orderedSame && $0.start == event.start }
        }.sorted { $0.start < $1.start }
    }
    public static func task(from event: Record) -> Record {
        var r = Record(id: "work-" + event.id, kind: "task", title: event.title, body: event.body, start: event.start, end: event.end, source: "Calendar task · " + event.id)
        if PlannerDates.isAllDay(event), let day = PlannerDates.calendarInstant(event.start) {
            r.start = ""; r.end = ""; r.due = PlannerDates.dayKey(day)
            return r
        }
        if let a = PlannerDates.instant(event.start), let b = PlannerDates.instant(event.end) { r.estimatedMinutes = max(5, min(10080, Int(b.timeIntervalSince(a) / 60))) }
        return r
    }
}
