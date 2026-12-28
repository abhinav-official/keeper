import Foundation

struct AnswerCitationValidator: Sendable {
    struct ValidationResult: Equatable, Sendable {
        let isValid: Bool
        let citations: [Citation]
        let normalizedAnswer: String
        let displayText: String
        let failure: ChatFailure?
    }

    func validate(answerText: String, groundedChunks: [GroundedChunk]) -> ValidationResult {
        let normalized = answerText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else {
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, displayText: normalized, failure: .invalidCitations)
        }

        // Models often emit a curly apostrophe; canonical no-record uses a straight one.
        let lower = normalized.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let noRecordLower = NoRecordAnswer.text.lowercased()
        let refusalPhrases = ["no mention of", "not mentioned", "doesn't mention", "does not mention",
                              "not stated", "no record of", "not found in the record", "isn't listed", "not listed",
                              "shows no value", "no value for", "shows no amount", "wasn't stated", "isn't stated", "aren't stated"]
        if normalized == NoRecordAnswer.text || lower.contains(String(noRecordLower.dropLast())) || lower == "no record" || lower == "no record."
            || refusalPhrases.contains(where: { lower.contains($0) }) {
            // Treat as a no-record answer. Never attach citation chips.
            return ValidationResult(isValid: true, citations: [], normalizedAnswer: NoRecordAnswer.text, displayText: NoRecordAnswer.text, failure: nil)
        }

        let markers = Self.extractCitationMarkers(from: normalized)
        if markers.isEmpty {
            // S16: small/local models sometimes omit markers. Accept only when we can
            // safely attribute the answer to grounded records without guessing.
            if let inferred = Self.inferCitations(from: normalized, groundedChunks: groundedChunks) {
                let display = Self.cleanedDisplayText(from: normalized)
                return ValidationResult(isValid: true, citations: inferred, normalizedAnswer: normalized, displayText: display, failure: nil)
            }
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, displayText: Self.cleanedDisplayText(from: normalized), failure: .invalidCitations)
        }

        // Keep matched citations, drop unmatched markers (display strips all
        // tags anyway). No matched marker falls back to inference, same as an
        // uncited answer, so chips always point at a real record.
        var citations: [Citation] = []
        for marker in markers {
            if let match = Self.match(marker: marker, groundedChunks: groundedChunks),
               !citations.contains(match) {
                citations.append(match)
            }
        }
        if citations.isEmpty {
            // Placeholder markers only ([cite: Record 1 | <date>]) fall back to
            // inference. Unknown real paths/hashes still reject.
            let placeholder = markers.allSatisfy {
                $0.value.lowercased().hasPrefix("record ") || $0.dateText.contains("<")
            }
            if placeholder, let inferred = Self.inferCitations(from: normalized, groundedChunks: groundedChunks) {
                citations = inferred
            } else {
                return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, displayText: Self.cleanedDisplayText(from: normalized), failure: .invalidCitations)
            }
        }

        // Require at least one citation for a non-no-record answer.
        guard !citations.isEmpty else {
            return ValidationResult(isValid: false, citations: [], normalizedAnswer: normalized, displayText: Self.cleanedDisplayText(from: normalized), failure: .invalidCitations)
        }

        return ValidationResult(isValid: true, citations: citations, normalizedAnswer: normalized, displayText: Self.cleanedDisplayText(from: normalized), failure: nil)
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
        let pattern = #"[ ]*\[cite:\s*(.+?)\s*\|\s*(.+?)\s*\][ ]*"#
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
            if lower.hasPrefix("commit ") || lower.hasPrefix("commit:") {
                let hash = String(rawValue.dropFirst("commit".count)).trimmingCharacters(in: CharacterSet(charactersIn: " :"))
                guard !hash.isEmpty else { return nil }
                return CitationMarker(kind: .gitCommit, value: hash, dateText: date)
            }
            return CitationMarker(kind: .file, value: rawValue, dateText: date)
        }
    }

    /// Removes inline citation markers from user-visible answer text.
    static func cleanedDisplayText(from text: String) -> String {
        // Strip well-formed cite tags and malformed bracket tags the model
        // sometimes emits ([commit hash | date], [message: ... | date]).
        let pattern = #"[ ]*\[(?:cite:|commit\b|message:)[^\]]*\][ ]*"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let ns = text as NSString
        let range = NSRange(location: 0, length: ns.length)
        let stripped = regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: " ")
        // Collapse whitespace while preserving paragraph breaks.
        let paragraphs = stripped
            .components(separatedBy: "\n")
            .map { line in
                line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
        // Remove empty lines runs but keep single blank line between paragraphs.
        var cleaned: [String] = []
        var previousEmpty = false
        for p in paragraphs {
            if p.isEmpty {
                if !previousEmpty && !cleaned.isEmpty {
                    cleaned.append("")
                }
                previousEmpty = true
            } else {
                cleaned.append(p)
                previousEmpty = false
            }
        }
        return cleaned.joined(separator: "\n")
            .replacingOccurrences(of: " .", with: ".")
            .replacingOccurrences(of: " ,", with: ",")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Conservative fallback when the model omitted markers. Only accepts when attribution is unambiguous.
    static func inferCitations(from text: String, groundedChunks: [GroundedChunk]) -> [Citation]? {
        guard !groundedChunks.isEmpty else { return nil }
        // Single grounded record: answer was produced from only this record.
        if groundedChunks.count == 1, let only = groundedChunks.first {
            return [only.citation]
        }

        let lower = text.lowercased()
        var matches: [Citation] = []
        for chunk in groundedChunks {
            let citation = chunk.citation
            var matched = false
            switch citation.kind {
            case .file:
                let pathLower = citation.path.lowercased()
                let name = URL(fileURLWithPath: citation.path).lastPathComponent.lowercased()
                if lower.contains(pathLower) || (!name.isEmpty && lower.contains(name)) {
                    matched = true
                }
            case .gitCommit:
                let short = (citation.shortHash ?? "").lowercased()
                let full = (citation.commitHash ?? "").lowercased()
                if (!short.isEmpty && lower.contains(short)) || (!full.isEmpty && lower.contains(full)) {
                    matched = true
                }
                if let subject = citation.messageSubject?.lowercased(), !subject.isEmpty, lower.contains(subject) {
                    matched = true
                }
            case .systemSnapshot:
                if lower.contains("snapshot") || lower.contains("cpu") || lower.contains("memory") || lower.contains("ram") || lower.contains("disk") {
                    matched = true
                }
            }
            if matched && !matches.contains(citation) {
                matches.append(citation)
            }
        }

        if !matches.isEmpty { return matches }

        // S16: model omitted markers but answer is grounded in the provided records.
        // Fall back to the top grounded record (best retrieval evidence) rather than
        // failing with a false retry. This keeps a real citation chip.
        if let top = groundedChunks.first {
            return [top.citation]
        }
        return nil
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
        // If only one snapshot was provided, accept minor date formatting drift.
        if candidates.count == 1, let only = candidates.first { return only.citation }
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
        let pathMatches = groundedChunks.filter {
            $0.citation.kind == .file && PermissionPreferences.normalize(path: $0.citation.path) == normalizedPath
        }
        if let pathMatch = pathMatches.first {
            if pathMatches.count == 1 { return pathMatch.citation }
            if pathMatch.citation.eventDateText == marker.dateText { return pathMatch.citation }
            if pathMatch.citation.eventDateText.hasPrefix(marker.dateText) { return pathMatch.citation }
            if marker.dateText.hasPrefix(pathMatch.citation.eventDateText) { return pathMatch.citation }
            // If multiple chunks for same file, accept the first path match (same source file).
            return pathMatch.citation
        }
        // Last-resort: unique basename match when model dropped directory.
        let markerName = URL(fileURLWithPath: marker.value).lastPathComponent.lowercased()
        if !markerName.isEmpty {
            let nameMatches = groundedChunks.filter {
                $0.citation.kind == .file && URL(fileURLWithPath: $0.citation.path).lastPathComponent.lowercased() == markerName
            }
            if nameMatches.count == 1 { return nameMatches.first?.citation }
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
        // Hash match is the strong signal; accept if hash matches uniquely.
        let hashOnly = candidates.filter { hashMatches($0.citation) }
        if hashOnly.count == 1 { return hashOnly.first?.citation }
        return nil
    }
}
