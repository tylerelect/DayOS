import Foundation

public enum BriefingText {
    public static func cleanForDisplay(_ text: String) -> String {
        var result = text
        let patterns = [
            #"(?i)\b[a-z]+-[0-9a-f]{64}\b"#,
            #"(?i)\b[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}\b"#,
            #"(?i)\s*\([^)]*(?:\bUTC\b|\bGMT\b|\d{4}-\d{2}-\d{2}[ T]\d{1,2}:\d{2})[^)]*\)"#,
            #"(?i)\b\d{4}-\d{2}-\d{2}[T ]\d{1,2}:\d{2}(?::\d{2}(?:\.\d+)?)?(?:\s*-\s*\d{1,2}:\d{2})?(?:\s*(?:Z|UTC|GMT|[+-]\d{2}:?\d{2}))?\b"#,
            #"(?i)\b(?:[01]?\d|2[0-3]):[0-5]\d(?:\s*(?:-|–|to)\s*(?:[01]?\d|2[0-3]):[0-5]\d)?(?:\s*(?:AM|PM|UTC|GMT|Z|[+-]\d{2}:?\d{2}))?\b"#,
            #"(?i)\b(?:1[0-2]|0?[1-9])\s*(?:AM|PM)\b"#,
            #"(?i)\b(?:UTC|GMT)\b"#
        ]
        for pattern in patterns {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        let lowValue = [
            #"(?i)(?:today's schedule|schedule|evening|night|additional session)\s*:[^.?!]*(?:[.?!]|$)"#,
            #"(?i)\bRecord\s+#?\d+\s+contains no new information\.?"#,
            #"(?i)\bMissing context\s*:[^.?!]*(?:[.?!]|$)"#
        ]
        for pattern in lowValue {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        result = result.replacingOccurrences(of: #"\(\s*\)"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"(?i)\s+at(?=\s*[,.;!?]|$)"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\s+[–-]\s*(?=[,.;!?])"#, with: "", options: .regularExpression)
        result = result.replacingOccurrences(of: #"[ \t]+"#, with: " ", options: .regularExpression)
        result = result.replacingOccurrences(of: #"\s+([,.;!?])"#, with: "$1", options: .regularExpression)
        result = result.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? "No additional priorities or next steps. See Today for your schedule." : result
    }
}
