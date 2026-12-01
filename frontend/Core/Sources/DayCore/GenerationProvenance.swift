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

    public static func make(regenerating overviewID: String?) -> Record {
        Record(id: prefix + UUID().uuidString.lowercased(), kind: "setting",
               title: "Mac analysis request", source: overviewID ?? "", model: "MLX")
    }

    public static func contains(_ record: Record) -> Bool {
        record.kind == "setting" && record.id.hasPrefix(prefix) && record.model == "MLX" && !record.deleted
    }
}
