import Foundation
import Vision
import ImageIO
import CryptoKit
import DayCore

enum Capture {
    static func stableID(_ namespace: String, _ value: String) -> String {
        namespace + "-" + SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
    @concurrent static func recognize(_ data: Data) async throws -> String {
        try Task.checkCancellation()
        guard data.count <= 25_000_000 else { throw AppError(message: "Choose an image smaller than 25 MB.") }
        // Bound decoded image size as well as compressed input size.
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 16000, height <= 16000,
              width <= 32_000_000 / height else {
            throw AppError(message: "Choose a single image under 32 megapixels.")
        }
        let request = VNRecognizeTextRequest(); request.recognitionLevel = .accurate; request.usesLanguageCorrection = true
        try VNImageRequestHandler(data: data).perform([request])
        let text = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        guard !text.isEmpty else { throw AppError(message: "No readable text found in this image.") }
        return text
    }
    // The export is an untrusted file. Follow only the current conversation branch where possible.
    @concurrent static func chatGPT(_ data: Data) async throws -> [Record] {
        guard data.count <= 100_000_000 else { throw AppError(message: "Export exceeds 100 MB. Import smaller batches of conversations.json.") }
        guard let conversations = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw AppError(message: "Choose conversations.json from your ChatGPT data export.") }
        var result: [Record] = []
        for c in conversations {
            try Task.checkCancellation()
            guard let id = (c["id"] ?? c["conversation_id"]) as? String, let mapping = c["mapping"] as? [String: Any], let current = c["current_node"] as? String else { continue }
            var nodes: [[String: Any]] = []; var visited = Set<String>(); var node: String? = current
            while let key = node, visited.insert(key).inserted, let value = mapping[key] as? [String: Any] {
                nodes.append(value); node = value["parent"] as? String
            }
            var lines: [String] = []
            for n in nodes.reversed() {
                guard let m = n["message"] as? [String: Any], let a = m["author"] as? [String: Any], let role = a["role"] as? String, ["user", "assistant"].contains(role), let content = m["content"] as? [String: Any], let parts = content["parts"] as? [Any] else { continue }
                let text = parts.compactMap { $0 as? String }.joined(separator: "\n")
                if !text.isEmpty { lines.append("\(role): \(text)") }
            }
            if lines.isEmpty { continue }
            let title = String((c["title"] as? String ?? "ChatGPT conversation").prefix(240))
            let text = lines.joined(separator: "\n\n")
            let characters = Array(text.unicodeScalars)
            let created = (c["update_time"] as? Double).map { Date(timeIntervalSince1970: $0).ISO8601Format() } ?? Date().ISO8601Format()
            for offset in stride(from: 0, to: characters.count, by: 40000) {
                let part = offset / 40000
                let body = String(String.UnicodeScalarView(characters[offset..<min(offset + 40000, characters.count)]))
                let key = part == 0 ? id : id + ":" + String(part)
                result.append(Record(id: stableID("chat", key), kind: "source", title: title + (part == 0 ? "" : " · Part \(part + 1)"), body: body, source: "ChatGPT export", created: created))
            }
        }
        return result
    }
}
