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
        let kind: CitationKind
        let value: String // file path or commit hash
        let dateText: String
    }

    static func extractCitationMarkers(from text: String) -> [CitationMarker] {
        // Formats:
        // [cite: <file path> | <date>]
        // [cite: commit <hash> | <date>]
        // [cite: snapshot | <date>]
        let pattern = #"\[cite:\s*(.+?)\s*\|\s*(.+?)\s*\]"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: ns.length))
        return matches.compactMap { m in
            guard m.numberOfRanges == 3 else { return nil }
            let rawValue = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            let date = ns.substring(with: m.range(at: 2)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawValue.isEmpty, !date.isEmpty else { return nil }
            let lower = rawValue.lowercased()
            if lower == "snapshot" {
                return CitationMarker(kind: .systemSnapshot, value: "snapshot", dateText: date)
            }
            if lower.hasPrefix("commit ") {
                let hash = String(rawValue.dropFirst("commit ".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !hash.isEmpty else { return nil }
                return CitationMarker(kind: .gitCommit, value: hash, dateText: date)
            }
            return CitationMarker(kind: .file, value: rawValue, dateText: date)
        }
    }

    static func match(marker: CitationMarker, groundedChunks: [GroundedChunk]) -> Citation? {
        switch marker.kind {
        case .gitCommit:
            return matchGit(marker: marker, groundedChunks: groundedChunks)
        case .systemSnapshot:
            return matchSnapshot(marker: marker, groundedChunks: groundedChunks)
        case .file:
            return matchFile(marker: marker, groundedChunks: groundedChunks)
        }
    }

    private static func matchSnapshot(marker: CitationMarker, groundedChunks: [GroundedChunk]) -> Citation? {
        let candidates = groundedChunks.filter { $0.citation.kind == .systemSnapshot }
        guard !candidates.isEmpty else { return nil }
        func dateMatches(_ citation: Citation) -> Bool {
            if citation.eventDateText == marker.dateText { return true }
            if citation.eventDateText.hasPrefix(marker.dateText) { return true }
            if marker.dateText.hasPrefix(citation.eventDateText) { return true }
            return false
        }
        if let exact = candidates.first(where: { dateMatches($0.citation) }) {
            return exact.citation
        }
        return nil
    }

    private static func matchFile(marker: CitationMarker, groundedChunks: [GroundedChunk]) -> Citation? {
        let normalizedPath = PermissionPreferences.normalize(path: marker.value)
        // Exact path+date match first.
        if let exact = groundedChunks.first(where: {
            $0.citation.kind == .file &&
            PermissionPreferences.normalize(path: $0.citation.path) == normalizedPath &&
            $0.citation.eventDateText == marker.dateText
        }) {
            return exact.citation
        }
        // Allow path match when date text matches after trimming (small model formatting drift).
        if let pathMatch = groundedChunks.first(where: {
            $0.citation.kind == .file &&
            PermissionPreferences.normalize(path: $0.citation.path) == normalizedPath
        }) {
            if pathMatch.citation.eventDateText == marker.dateText { return pathMatch.citation }
            if pathMatch.citation.eventDateText.hasPrefix(marker.dateText) { return pathMatch.citation }
            if marker.dateText.hasPrefix(pathMatch.citation.eventDateText) { return pathMatch.citation }
            // Unknown date text for a known path is suspicious; reject.
            return nil
        }
        return nil
    }

    private static func matchGit(marker: CitationMarker, groundedChunks: [GroundedChunk]) -> Citation? {
        let needle = marker.value.lowercased()
        let candidates = groundedChunks.filter { $0.citation.kind == .gitCommit }
        guard !candidates.isEmpty else { return nil }

        func hashMatches(_ citation: Citation) -> Bool {
            let full = (citation.commitHash ?? "").lowercased()
            let short = (citation.shortHash ?? "").lowercased()
            if !full.isEmpty && (full == needle || full.hasPrefix(needle) || needle.hasPrefix(full)) { return true }
            if !short.isEmpty && (short == needle || short.hasPrefix(needle) || needle.hasPrefix(short)) { return true }
            return false
        }
        func dateMatches(_ citation: Citation) -> Bool {
            if citation.eventDateText == marker.dateText { return true }
            if citation.eventDateText.hasPrefix(marker.dateText) { return true }
            if marker.dateText.hasPrefix(citation.eventDateText) { return true }
            return false
        }

        if let exact = candidates.first(where: { hashMatches($0.citation) && dateMatches($0.citation) }) {
            return exact.citation
        }
        // Unknown hash or wrong date is suspicious; reject.
        return nil
    }
}
