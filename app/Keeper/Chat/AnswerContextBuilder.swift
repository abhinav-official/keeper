import Foundation

struct GroundedChunk: Equatable, Sendable {
    let citation: Citation
    let contextText: String
}

struct AnswerContextBuilder: Sendable {
    let maxChunks: Int
    let maxChunkChars: Int
    let maxTotalChars: Int

    init(maxChunks: Int = ChatLimits.maxRetrievedChunks,
         maxChunkChars: Int = ChatLimits.maxChunkChars,
         maxTotalChars: Int = ChatLimits.maxTotalContextChars) {
        self.maxChunks = max(1, maxChunks)
        self.maxChunkChars = max(1, maxChunkChars)
        self.maxTotalChars = max(1, maxTotalChars)
    }

    func build(from chunks: [RetrievedChunk]) -> [GroundedChunk] {
        var out: [GroundedChunk] = []
        var total = 0
        for chunk in chunks.prefix(maxChunks) {
            let dateText = Self.formatDate(chunk.eventTime)
            let snippet = Self.truncate(chunk.text, maxChars: maxChunkChars)
            let line = "File: \(chunk.path)\nDate: \(dateText)\nExcerpt: \(snippet)"
            if total + line.count > maxTotalChars, !out.isEmpty { break }
            let citation = Citation(
                path: chunk.path,
                eventDate: chunk.eventTime,
                eventDateText: dateText,
                chunkIndex: chunk.chunkIndex,
                snippet: snippet
            )
            out.append(GroundedChunk(citation: citation, contextText: line))
            total += line.count
            if total >= maxTotalChars { break }
        }
        return out
    }

    static func formatDate(_ date: Date?) -> String {
        guard let date else { return "date unknown" }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.string(from: date)
    }

    static func truncate(_ text: String, maxChars: Int) -> String {
        let collapsed = text
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .split(whereSeparator: \.isWhitespace)
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if collapsed.count <= maxChars { return collapsed }
        let idx = collapsed.index(collapsed.startIndex, offsetBy: maxChars)
        return String(collapsed[..<idx]).trimmingCharacters(in: .whitespacesAndNewlines) + "..."
    }
}
