import Foundation

/// Human-facing recurrence choices. The wire value remains compatible with EventKit.
public enum RecurrenceSchedule {
    public struct Option: Hashable, Sendable {
        public let rule: String
        public let label: String
    }
    private static let codes = ["MO", "TU", "WE", "TH", "FR", "SA", "SU"]
    private static let names = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    public static func label(for rule: String) -> String {
        guard !rule.isEmpty else { return "No repeat schedule" }
        var fields: [String: String] = [:]
        for item in rule.split(separator: ";") {
            let pair = item.split(separator: "=", maxSplits: 1).map(String.init)
            guard pair.count == 2, fields[pair[0]] == nil else { return "Custom saved schedule" }
            fields[pair[0]] = pair[1]
        }
        guard Set(fields.keys).isSubset(of: ["FREQ", "INTERVAL", "BYDAY", "BYMONTHDAY"]),
              let interval = Int(fields["INTERVAL"] ?? "1"), (1...99).contains(interval) else { return "Custom saved schedule" }
        let days = fields["BYDAY"]?.split(separator: ",").map(String.init) ?? []
        guard days.allSatisfy({ codes.contains($0) }) else { return "Custom saved schedule" }
        switch fields["FREQ"] {
        case "DAILY" where days.isEmpty && fields["BYMONTHDAY"] == nil:
            return interval == 1 ? "Every day" : "Every \(interval) days"
        case "WEEKLY" where fields["BYMONTHDAY"] == nil:
            if interval == 1 && Set(days) == Set(codes.prefix(5)) { return "Weekdays (Mon–Fri)" }
            if interval == 1 && Set(days) == Set(codes.suffix(2)) { return "Weekends (Sat–Sun)" }
            let frequency = interval == 1 ? "Weekly" : "Every \(interval) weeks"
            let selected = codes.indices.filter { days.contains(codes[$0]) }.map { names[$0] }
            return selected.isEmpty ? frequency : frequency + " · " + selected.joined(separator: ", ")
        case "MONTHLY" where days.isEmpty:
            let frequency = interval == 1 ? "Monthly" : "Every \(interval) months"
            if let value = fields["BYMONTHDAY"] {
                guard let day = Int(value), (1...31).contains(day) else { return "Custom saved schedule" }
                return frequency + " · day \(day)"
            }
            return frequency
        default: return "Custom saved schedule"
        }
    }

    public static func options(for candidate: RecurrenceAnalysis.Candidate, current: String, calendar: Calendar = .current) -> [Option] {
        var rules = ["", "FREQ=DAILY", "FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR", "FREQ=WEEKLY;BYDAY=SA,SU"]
        // Observed weekdays are an available choice, never an automatic low-confidence schedule.
        let observed = Set(candidate.occurrences.compactMap { item -> String? in
            guard !item.future, let date = PlannerDates.calendarInstant(item.date, calendar: calendar) else { return nil }
            return codes[(calendar.component(.weekday, from: date) + 5) % 7]
        })
        let ordered = codes.filter { observed.contains($0) }
        if !ordered.isEmpty && ordered.count < 7 { rules.append("FREQ=WEEKLY;BYDAY=" + ordered.joined(separator: ",")) }
        rules += ["FREQ=WEEKLY", "FREQ=WEEKLY;INTERVAL=2"]
        rules += codes.map { "FREQ=WEEKLY;BYDAY=" + $0 }
        rules += codes.map { "FREQ=WEEKLY;INTERVAL=2;BYDAY=" + $0 }
        rules += ["FREQ=MONTHLY"]
        if let date = candidate.occurrences.last.flatMap({ PlannerDates.calendarInstant($0.date, calendar: calendar) }) {
            rules.append("FREQ=MONTHLY;BYMONTHDAY=\(calendar.component(.day, from: date))")
        }
        if let rule = candidate.rule { rules.append(rule) }
        rules.append(current)
        var seen: Set<String> = []
        return rules.filter { seen.insert($0).inserted }.map { Option(rule: $0, label: label(for: $0)) }
    }
}

/// An immutable evidence snapshot plus a staged review preference. Its original
/// revision is retained so a concurrent remote decision becomes a normal conflict.
public struct RecurrenceReviewDraft: Sendable {
    public enum Decision: String, CaseIterable, Hashable, Sendable {
        case unreviewed, reviewed, dismissed, deleted
    }
    public enum Category: String, CaseIterable, Hashable, Sendable {
        case habit, task, event
    }
    public enum AppleTarget: String, CaseIterable, Hashable, Sendable { case calendar, reminders }
    public enum Profile: String, CaseIterable, Hashable, Sendable { case school = "School", work = "Work", personal = "Personal" }

    public let candidate: RecurrenceAnalysis.Candidate
    public let workspaceVersion: UUID
    private var base: Record
    private let records: [Record]
    public private(set) var saved: Decision
    public var decision: Decision
    public private(set) var savedCategory: Category?
    public var category: Category?
    public var title: String
    public var schedule: String
    public var profile: Profile
    public struct Dates: Equatable, Sendable {
        public var start: String
        public var end: String
        public var due: String
        public var allDay: Bool
        public init(start: String = "", end: String = "", due: String = "", allDay: Bool = false) {
            self.start = start; self.end = end; self.due = due; self.allDay = allDay
        }
        public init(record: Record) {
            self.init(start: record.start, end: record.end, due: record.due, allDay: PlannerDates.isAllDay(record))
        }
        public var hasRange: Bool { !start.isEmpty || !end.isEmpty }
    }
    public var dates: Dates
    private var savedDates: Dates
    public var appleApproved: Bool
    public var appleTarget: AppleTarget?
    public var resolvedAppleTarget: AppleTarget? { appleTarget ?? category.map { $0 == .event ? .calendar : .reminders } }
    private let seriesID: String
    private var savedTitle: String
    private var savedSchedule: String
    private var savedProfile: Profile
    private var savedAppleApproved: Bool
    private var savedAppleTarget: AppleTarget?
    public var isDirty: Bool { decision != saved || category != savedCategory || title != savedTitle || schedule != savedSchedule || dates != savedDates || profile != savedProfile || appleApproved != savedAppleApproved || resolvedAppleTarget != savedAppleTarget }
    public var requiresReviewConfirmation: Bool {
        decision == .unreviewed && (title != savedTitle || schedule != savedSchedule || dates != savedDates || profile != savedProfile || category != savedCategory || appleApproved != savedAppleApproved || resolvedAppleTarget != savedAppleTarget)
    }
    public var needsCategory: Bool { category == nil && decision == .reviewed }
    public var validationError: String? {
        if decision == .dismissed || decision == .deleted { return nil }
        if let linked = records.first(where: { $0.id == seriesID && $0.appleLink != nil }), resolvedAppleTarget?.rawValue != (linked.appleTarget ?? (linked.kind == "event" ? "calendar" : "reminders")) { return "An existing Apple copy is linked. Keep its destination to avoid duplicate copies." }
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.utf8.count > 1000 { return "Enter a title under 1,000 bytes." }
        if schedule.utf8.count > 256 { return "Schedule must be 256 bytes or fewer." }
        if decision == .reviewed && (dates != savedDates || (category == .event && dates.allDay)) {
            if dates.hasRange {
                guard let start = PlannerDates.calendarInstant(dates.start), let end = PlannerDates.calendarInstant(dates.end), end > start else { return "End must be after start." }
                if dates.allDay && category == .event && Calendar.current.startOfDay(for: end) <= Calendar.current.startOfDay(for: start) { return "Choose an end date after the start date." }
            }
        }
        return nil
    }

    public init(candidate: RecurrenceAnalysis.Candidate, records: [Record], workspaceVersion: UUID) {
        self.candidate = candidate
        self.workspaceVersion = workspaceVersion
        self.records = records
        seriesID = candidate.id + "-series"
        let series = records.first(where: { $0.id == candidate.id + "-series" })
        title = series?.title ?? candidate.title
        schedule = series.map { $0.recurrence ?? "" } ?? candidate.rule ?? ""
        let anchor = series ?? candidate.occurrences.compactMap { item in records.first(where: { $0.id == item.id && !$0.deleted }) }.first
        let initialDates = anchor.map(Dates.init(record:)) ?? Dates()
        dates = initialDates; savedDates = initialDates
        profile = Profile(rawValue: series?.profile ?? "Personal") ?? .personal
        appleApproved = series?.appleApproved ?? false
        savedTitle = title; savedSchedule = schedule; savedProfile = profile; savedAppleApproved = appleApproved
        let value = RecurrenceAnalysis.decision(for: candidate, records: records)
            .flatMap(Decision.init(rawValue:)) ?? .unreviewed
        saved = value
        decision = value
        let record = RecurrenceAnalysis.reviewRecord(for: candidate, decision: value.rawValue, records: records)
        base = record
        let category = Category(rawValue: record.model) ?? Category(rawValue: series?.model ?? "")
            ?? (candidate.occurrences.contains { $0.kind == "task" } ? .task : .event)
        self.savedCategory = category
        self.category = category
        let storedTarget = series?.appleTarget.flatMap(AppleTarget.init(rawValue:)) ?? (series?.appleLink != nil ? (series?.kind == "event" ? .calendar : .reminders) : nil)
        self.appleTarget = storedTarget
        self.savedAppleTarget = storedTarget ?? (category == .event ? .calendar : .reminders)
    }

    /// Classification is a silent prefill, not human approval or a saved edit.
    public mutating func suggestCategory(_ value: Category) {
        guard saved == .unreviewed || saved == .dismissed, base.model.isEmpty, category == savedCategory else { return }
        category = value; savedCategory = value
        if appleTarget == nil { savedAppleTarget = value == .event ? .calendar : .reminders }
    }

    /// Failure never changes the draft or its baseline. The caller commits review, series, and occurrence edits atomically.
    public mutating func save(workspaceVersion: UUID, persist: ([Record]) throws -> Void) throws {
        guard isDirty else { return }
        guard self.workspaceVersion == workspaceVersion else { throw SaveError.workspaceChanged }
        guard validationError == nil, !needsCategory, !requiresReviewConfirmation else { throw SaveError.invalidFields }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var record = base
        record.body = decision.rawValue
        record.model = category?.rawValue ?? ""
        var changes = [record]
        if decision == .deleted {
            var series = records.first(where: { $0.id == seriesID }) ?? Record(id: seriesID, kind: "task", title: title, source: "DayOS recurring series")
            series.deleted = true; series.appleDeleteRequested = true; series.appleFutureEvents = nil
            changes.append(series)
            let ids = Set(candidate.occurrences.map(\.id))
            for var item in records where item.id != seriesID && ["task", "event"].contains(item.kind) && (ids.contains(item.id) || item.parent == seriesID) {
                // Historical completions and elapsed events remain part of progress history.
                guard !item.deleted, !item.done else { continue }
                if item.kind == "event", let end = PlannerDates.calendarInstant(item.end), end <= Date() { continue }
                if item.kind == "event", item.end.isEmpty, let start = PlannerDates.calendarInstant(item.start), start < Date() { continue }
                item.deleted = true; item.appleDeleteRequested = true; item.appleFutureEvents = nil
                changes.append(item)
            }
        } else if decision == .reviewed, let category {
            var series = records.first(where: { $0.id == seriesID }) ?? Record(id: seriesID, kind: "task", title: title, source: "DayOS recurring series")
            series.kind = category == .event ? "event" : "task"
            series.model = category.rawValue
            series.title = title
            series.recurrence = schedule
            series.profile = profile.rawValue
            series.appleApproved = appleApproved
            series.appleTarget = resolvedAppleTarget?.rawValue
            series.start = dates.start; series.end = dates.end; series.due = dates.due
            if series.kind == "event" {
                series.allDay = dates.allDay && dates.hasRange
                if series.allDay == true, let start = PlannerDates.calendarInstant(series.start), let end = PlannerDates.calendarInstant(series.end) {
                    series.start = PlannerDates.dayKey(start); series.end = PlannerDates.dayKey(end)
                }
            } else {
                series.allDay = nil; series.calendarOverride = nil
            }
            if series.allDay != true {
                if let start = PlannerDates.calendarInstant(series.start) { series.start = start.ISO8601Format() }
                if let end = PlannerDates.calendarInstant(series.end) { series.end = end.ISO8601Format() }
            }
            series.deleted = false
            changes.append(series)
            for occurrence in candidate.occurrences {
                guard occurrence.id != seriesID, var item = records.first(where: { $0.id == occurrence.id && !$0.deleted }) else { continue }
                item.parent = seriesID
                item.profile = profile.rawValue
                changes.append(item)
            }
        }
        try persist(changes)
        base = record
        saved = decision
        savedCategory = category
        savedTitle = title; savedSchedule = schedule; savedProfile = profile; savedAppleApproved = appleApproved
        savedAppleTarget = resolvedAppleTarget
        savedDates = dates
    }

    public enum SaveError: LocalizedError {
        case workspaceChanged
        case invalidFields
        public var errorDescription: String? {
            switch self {
            case .workspaceChanged: "The workspace changed during recovery. Discard this draft and reopen the activity before saving."
            case .invalidFields: "Confirm Reviewed and correct the highlighted activity fields before saving."
            }
        }
    }
}
