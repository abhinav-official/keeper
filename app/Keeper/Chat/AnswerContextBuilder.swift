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
            let line: String
            let citation: Citation
            if chunk.kind == .gitCommit {
                let short = chunk.shortHash ?? String((chunk.commitHash ?? "").prefix(7))
                let hash = chunk.commitHash ?? short
                let repo = chunk.repoPath ?? chunk.path
                let message = chunk.messageSubject ?? "(no subject)"
                let files = Self.truncate(chunk.filesSummary ?? "", maxChars: maxChunkChars)
                let branch = Self.branchFromChunkText(chunk.text)
                line = "Commit hash: \(short) (\(hash))\nRepo: \(repo)\nBranch: \(branch)\nDate: \(dateText)\nChange: \(message)\nFiles touched: \(files.isEmpty ? "(none listed)" : files)"
                citation = Citation(
                    kind: .gitCommit,
                    path: repo,
                    eventDate: chunk.eventTime,
                    eventDateText: dateText,
                    chunkIndex: chunk.chunkIndex,
                    snippet: Self.truncate("\(message) \(files)", maxChars: maxChunkChars),
                    commitHash: hash,
                    shortHash: short,
                    repoPath: repo,
                    messageSubject: message
                )
            } else if chunk.kind == .systemSnapshot {
                line = "System snapshot\nDate: \(dateText)\nSnapshot: \(snippet)"
                citation = Citation(
                    kind: .systemSnapshot,
                    path: "System snapshot",
                    eventDate: chunk.eventTime,
                    eventDateText: dateText,
                    chunkIndex: 0,
                    snippet: snippet
                )
            } else {
                line = "File: \(chunk.path)\nDate: \(dateText)\nExcerpt: \(snippet)"
                citation = Citation(
                    kind: .file,
                    path: chunk.path,
                    eventDate: chunk.eventTime,
                    eventDateText: dateText,
                    chunkIndex: chunk.chunkIndex,
                    snippet: snippet
                )
            }
            if total + line.count > maxTotalChars, !out.isEmpty { break }
            // First chunk alone can overflow (huge commit message): cap it too.
            let capped = line.count > maxTotalChars ? String(line.prefix(maxTotalChars)) : line
            out.append(GroundedChunk(citation: citation, contextText: capped))
            total += capped.count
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

    static func branchFromChunkText(_ text: String) -> String {
        for line in text.split(whereSeparator: \.isNewline) {
            let s = String(line).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.lowercased().hasPrefix("branch:") {
                let value = String(s.dropFirst("branch:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !value.isEmpty { return value }
            }
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "unknown" : trimmed
    }
}
