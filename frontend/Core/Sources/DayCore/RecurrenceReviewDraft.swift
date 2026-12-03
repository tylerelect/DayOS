import Foundation

/// An immutable evidence snapshot plus a staged review preference. Its original
/// revision is retained so a concurrent remote decision becomes a normal conflict.
public struct RecurrenceReviewDraft: Sendable {
    public enum Decision: String, CaseIterable, Hashable, Sendable {
        case unreviewed, reviewed, dismissed
    }

    public let candidate: RecurrenceAnalysis.Candidate
    public let workspaceVersion: UUID
    private var base: Record
    public private(set) var saved: Decision
    public var decision: Decision
    public var isDirty: Bool { decision != saved }

    public init(candidate: RecurrenceAnalysis.Candidate, records: [Record], workspaceVersion: UUID) {
        self.candidate = candidate
        self.workspaceVersion = workspaceVersion
        let value = RecurrenceAnalysis.decision(for: candidate, records: records)
            .flatMap(Decision.init(rawValue:)) ?? .unreviewed
        saved = value
        decision = value
        base = RecurrenceAnalysis.reviewRecord(for: candidate, decision: value.rawValue, records: records)
    }

    /// Failure never changes the draft or its baseline. The caller supplies the
    /// durable local transaction; no task or calendar mutation is constructed.
    public mutating func save(workspaceVersion: UUID, persist: (Record) throws -> Void) throws {
        guard isDirty else { return }
        guard self.workspaceVersion == workspaceVersion else { throw SaveError.workspaceChanged }
        var record = base
        record.body = decision.rawValue
        try persist(record)
        base = record
        saved = decision
    }

    public enum SaveError: LocalizedError {
        case workspaceChanged
        public var errorDescription: String? {
            "The workspace changed during recovery. Discard this draft and reopen the activity before saving."
        }
    }
}
