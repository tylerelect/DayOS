import Foundation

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
    public var appleApproved: Bool
    public var appleTarget: AppleTarget?
    public var resolvedAppleTarget: AppleTarget? { appleTarget ?? category.map { $0 == .event ? .calendar : .reminders } }
    private let seriesID: String
    private var savedTitle: String
    private var savedSchedule: String
    private var savedProfile: Profile
    private var savedAppleApproved: Bool
    private var savedAppleTarget: AppleTarget?
    public var isDirty: Bool { decision != saved || category != savedCategory || title != savedTitle || schedule != savedSchedule || profile != savedProfile || appleApproved != savedAppleApproved || resolvedAppleTarget != savedAppleTarget }
    public var needsCategory: Bool { category == nil && decision != .dismissed }
    public var validationError: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || title.utf8.count > 1000 { return "Enter a title under 1,000 bytes." }
        if schedule.utf8.count > 256 { return "Schedule must be 256 bytes or fewer." }
        return nil
    }

    public init(candidate: RecurrenceAnalysis.Candidate, records: [Record], workspaceVersion: UUID) {
        self.candidate = candidate
        self.workspaceVersion = workspaceVersion
        self.records = records
        seriesID = candidate.id + "-series"
        let series = records.first(where: { $0.id == candidate.id + "-series" })
        title = series?.title ?? candidate.title
        schedule = series?.recurrence ?? candidate.rule ?? ""
        profile = Profile(rawValue: series?.profile ?? "Personal") ?? .personal
        appleApproved = series?.appleApproved ?? false
        savedTitle = title; savedSchedule = schedule; savedProfile = profile; savedAppleApproved = appleApproved
        let value = RecurrenceAnalysis.decision(for: candidate, records: records)
            .flatMap(Decision.init(rawValue:)) ?? .unreviewed
        saved = value
        decision = value
        let record = RecurrenceAnalysis.reviewRecord(for: candidate, decision: value.rawValue, records: records)
        base = record
        let category = Category(rawValue: record.model)
        self.savedCategory = category
        self.category = category
        let storedTarget = series?.appleTarget.flatMap(AppleTarget.init(rawValue:))
        self.appleTarget = storedTarget
        self.savedAppleTarget = storedTarget ?? category.map { $0 == .event ? .calendar : .reminders }
    }

    /// Failure never changes the draft or its baseline. The caller commits review, series, and occurrence edits atomically.
    public mutating func save(workspaceVersion: UUID, persist: ([Record]) throws -> Void) throws {
        guard isDirty else { return }
        guard self.workspaceVersion == workspaceVersion else { throw SaveError.workspaceChanged }
        guard validationError == nil else { throw SaveError.invalidFields }
        title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var record = base
        record.body = decision.rawValue
        record.model = category?.rawValue ?? ""
        var changes = [record]
        if decision == .deleted {
            var series = records.first(where: { $0.id == seriesID }) ?? Record(id: seriesID, kind: "task", title: title, source: "DayOS recurring series")
            series.deleted = true
            changes.append(series)
            for occurrence in candidate.occurrences {
                guard var item = records.first(where: { $0.id == occurrence.id }) else { continue }
                item.deleted = true
                changes.append(item)
            }
        } else if let category {
            var series = records.first(where: { $0.id == seriesID }) ?? Record(id: seriesID, kind: "task", title: title, source: "DayOS recurring series")
            series.kind = category == .event ? "event" : "task"
            series.model = category.rawValue
            series.title = title
            series.recurrence = schedule
            series.profile = profile.rawValue
            series.appleApproved = appleApproved
            series.appleTarget = resolvedAppleTarget?.rawValue
            if let occurrence = candidate.occurrences.compactMap({ item in records.first(where: { $0.id == item.id }) }).first {
                series.start = occurrence.start; series.end = occurrence.end; series.due = occurrence.due
            }
            series.deleted = false
            changes.append(series)
            for occurrence in candidate.occurrences {
                guard var item = records.first(where: { $0.id == occurrence.id }) else { continue }
                item.parent = seriesID
                item.profile = profile.rawValue
                if item.kind == "event" { item.calendarOverride = true }
                changes.append(item)
            }
        }
        try persist(changes)
        base = record
        saved = decision
        savedCategory = category
        savedTitle = title; savedSchedule = schedule; savedProfile = profile; savedAppleApproved = appleApproved
        savedAppleTarget = resolvedAppleTarget
    }

    public enum SaveError: LocalizedError {
        case workspaceChanged
        case invalidFields
        public var errorDescription: String? {
            switch self {
            case .workspaceChanged: "The workspace changed during recovery. Discard this draft and reopen the activity before saving."
            case .invalidFields: "Enter a valid series title and schedule before saving."
            }
        }
    }
}
