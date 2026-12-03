import Foundation

public struct Record: Codable, Identifiable, Equatable, Sendable {
    public var id: String
    public var kind: String
    public var title: String
    public var body: String
    public var project: String
    public var due: String
    public var start: String
    public var end: String
    public var done: Bool
    public var completedAt: String? = nil
    public var parent: String? = nil
    public var estimatedMinutes: Int? = nil
    public var allDay: Bool? = nil
    public var calendarOverride: Bool? = nil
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

    public func differences(from other: Self) -> [String] {
        var result: [String] = []
        if title != other.title { result.append("Title: \(other.title) → \(title)") }
        if due != other.due { result.append("Due: \(other.due.isEmpty ? "None" : other.due) → \(due.isEmpty ? "None" : due)") }
        if body != other.body { result.append("Details differ") }
        if project != other.project { result.append("Project differs") }
        if parent != other.parent || estimatedMinutes != other.estimatedMinutes { result.append("Study plan differs") }
        if start != other.start || end != other.end || allDay != other.allDay {
            result.append("Schedule: \(other.scheduleDescription) → \(scheduleDescription)")
        }
        if calendarOverride != other.calendarOverride { result.append("Calendar override: \(other.calendarOverride == true ? "On" : "Off") → \(calendarOverride == true ? "On" : "Off")") }
        if done != other.done { result.append(done ? "Marked complete" : "Reopened") }
        if deleted != other.deleted { result.append(deleted ? "Deleted" : "Restored") }
        if source != other.source || model != other.model { result.append("Source or model differs") }
        if result.isEmpty { result.append("No visible content differences") }
        return result
    }

    private var scheduleDescription: String {
        guard !start.isEmpty || !end.isEmpty else { return "Unscheduled" }
        let dateOnly = PlannerDates.isAllDay(self)
        func display(_ value: String) -> String {
            guard let date = PlannerDates.calendarInstant(value) else { return value }
            return date.formatted(date: .abbreviated, time: dateOnly ? .omitted : .shortened)
        }
        let range = [start.isEmpty ? nil : display(start), end.isEmpty ? nil : display(end)].compactMap { $0 }.joined(separator: " – ")
        return (dateOnly ? "All day · " : "") + range
    }
}
