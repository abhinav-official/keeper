import Foundation

struct AnswerCitationValidator: Sendable {
    struct ValidationResult: Equatable, Sendable {
        let isValid: Bool
        let citations: [Citation]
        let normalizedAnswer: String
        let failure: ChatFailure?
    }

    func validate(answerText: String, groundedChunks: [GroundedChunk]) -> ValidationResult {
        let normalized = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, failure: .invalidCitations)
        }

        if normalized == NoRecordAnswer.text {
            return ValidationResult(isValid: true, citations: [], normalizedAnswer: normalized, failure: nil)
        }

        let markers = Self.extractCitationMarkers(from: normalized)
        guard !markers.isEmpty else {
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, failure: .invalidCitations)
        }

        var citations: [Citation] = []
        for marker in markers {
            guard let match = Self.match(marker: marker, groundedChunks: groundedChunks) else {
                return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, failure: .invalidCitations)
            }
            if !citations.contains(match) {
                citations.append(match)
            }
        }

        // Require at least one citation for a non-no-record answer.
        guard !citations.isEmpty else {
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, failure: .invalidCitations)
        }

        return ValidationResult(isValid: true, citations: citations, normalizedAnswer: normalized, failure: nil)
    }

    struct CitationMarker: Equatable, Sendable {
        let path: String
        let dateText: String
    }

    static func extractCitationMarkers(from text: String) -> [CitationMarker] {
        // Format: [cite: <path> | <date>]
        let pattern = #"\[cite:\s*(.+?)\s*\|\s*(.+?)\s*\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard m.numberOfRanges == 3 else { return nil }
            let path = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let date = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !path.isEmpty, !date.isEmpty else { return nil }
            return CitationMarker(path: path, dateText: date)
        }
    }

    static func match(marker: CitationMarker, groundedChunks: [GroundedChunk]) -> Citation? {
        let normalizedPath = PermissionPreferences.normalize(path: marker.path)
        // Exact path+date match first.
        if let exact = groundedChunks.first(where: {
            PermissionPreferences.normalize(path: $0.citation.path) == normalizedPath && $0.citation.eventDateText == marker.dateText
        }) {
            return exact.citation
        }
        // Allow path match when date text matches after trimming (small model formatting drift).
        if let pathMatch = groundedChunks.first(where: {
            PermissionPreferences.normalize(path: $0.citation.path) == normalizedPath
        }) {
            // Accept if date is same or marker used the known date text.
            if pathMatch.citation.eventDateText == marker.dateText { return pathMatch.citation }
            // If model shortened date (date only) but chunk has date+time, accept if chunk date starts with marker date.
            if pathMatch.citation.eventDateText.hasPrefix(marker.dateText) { return pathMatch.citation }
            if marker.dateText.hasPrefix(pathMatch.citation.eventDateText) { return pathMatch.citation }
            // Unknown date text for a known path is suspicious; reject.
            return nil
        }
        return nil
    }
}
