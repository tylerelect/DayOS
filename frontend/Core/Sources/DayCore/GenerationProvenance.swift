import Foundation

/// Metadata for one overview, carried in a companion setting record for wire compatibility.
public struct GenerationProvenance: Codable, Equatable, Sendable {
    public struct Source: Codable, Equatable, Identifiable, Sendable {
        public let id: String
        public let revision: Int64
        public let fingerprint: String
        public let focused: Bool

        public init(id: String, revision: Int64, fingerprint: String, focused: Bool) {
            self.id = id
            self.revision = revision
            self.fingerprint = fingerprint
            self.focused = focused
        }
    }

    public let capturedAt: String
    public let device: String
    public let promptFingerprint: String
    public let sources: [Source]
    public let macRequestID: String?

    public init(capturedAt: String, device: String, promptFingerprint: String,
                sources: [Source], macRequestID: String?) {
        self.capturedAt = capturedAt
        self.device = device
        self.promptFingerprint = promptFingerprint
        self.sources = sources
        self.macRequestID = macRequestID
    }

    public static func recordID(for overviewID: String) -> String { "provenance-" + overviewID }
}

public enum MacAnalysisRequest {
    private static let prefix = "mlx-request-"
    public enum Status: String, Codable, Sendable { case queued, processing, completed, failed, timedOut, cancelled
        public var active: Bool { self == .queued || self == .processing }
        public var label: String { switch self {
        case .queued: "Queued"
        case .processing: "Processing"
        case .completed: "Completed"
        case .failed: "Failed"
        case .timedOut: "Timed out"
        case .cancelled: "Cancelled"
        } }
    }
    public struct State: Codable, Sendable {
        public let status: Status
        public let updated: String
        public var worker: String? = nil
        public var attempt: String? = nil
        public var deadline: String? = nil
        public var result: String? = nil
        public var error: String? = nil
        public var retryOf: String? = nil
    }
    public static func state(_ record: Record) -> State {
        if let value = try? JSONDecoder().decode(State.self, from: Data(record.body.utf8)) { return value }
        return State(status: record.done ? (record.body.isEmpty ? .cancelled : .completed) : .queued,
                     updated: record.created, result: record.done && !record.body.isEmpty ? record.body : nil)
    }

    public static func make(regenerating overviewID: String?) -> Record {
        Record(id: prefix + UUID().uuidString.lowercased(), kind: "setting",
               title: "Mac analysis request", source: overviewID ?? "", model: "MLX")
    }

    public static func contains(_ record: Record) -> Bool {
        record.kind == "setting" && record.id.hasPrefix(prefix) && record.model == "MLX" && !record.deleted
    }
}
