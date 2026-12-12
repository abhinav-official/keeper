import Foundation

struct ConversationSummary: Identifiable, Equatable {
    let id: String
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var lastMessageAt: Date
}

struct ConversationMessageRecord: Identifiable, Equatable {
    let id: String
    let conversationID: String
    let role: ConversationMessage.Role
    let kind: ConversationMessage.Kind
    let text: String
    let createdAt: Date
    let seq: Int
    let citations: [CitationRecord]
}

struct CitationRecord: Identifiable, Equatable {
    let id: String
    let messageID: String
    let kind: CitationKind
    let path: String?
    let displayTitle: String
    let eventDateText: String
    let snippet: String
    let sourceRef: String
    let ordinal: Int

    func toCitation() -> Citation {
        let date = CitationRecord.date(from: eventDateText)
        switch kind {
        case .file:
            return Citation(
                kind: .file,
                path: path ?? displayTitle,
                eventDate: date,
                eventDateText: eventDateText,
                chunkIndex: 0,
                snippet: snippet
            )
        case .gitCommit:
            return Citation(
                kind: .gitCommit,
                path: path ?? "",
                eventDate: date,
                eventDateText: eventDateText,
                chunkIndex: 0,
                snippet: snippet,
                commitHash: sourceRef,
                shortHash: sourceRef.isEmpty ? nil : String(sourceRef.prefix(7)),
                repoPath: path,
                messageSubject: displayTitle
            )
        case .systemSnapshot:
            return Citation(
                kind: .systemSnapshot,
                path: "system:snapshot",
                eventDate: date,
                eventDateText: eventDateText,
                chunkIndex: 0,
                snippet: snippet
            )
        }
    }

    static func from(citation: Citation, messageID: String, ordinal: Int) -> CitationRecord {
        let sourceRef: String
        switch citation.kind {
        case .file:
            sourceRef = PermissionPreferences.normalize(path: citation.path)
        case .gitCommit:
            sourceRef = citation.commitHash ?? ""
        case .systemSnapshot:
            sourceRef = "snapshot:\(citation.eventDateText)"
        }
        let displayTitle: String
        switch citation.kind {
        case .file:
            displayTitle = URL(fileURLWithPath: citation.path).lastPathComponent
        case .gitCommit:
            displayTitle = citation.messageSubject ?? (citation.shortHash ?? citation.commitHash ?? "Commit")
        case .systemSnapshot:
            displayTitle = "System snapshot"
        }
        let path: String?
        switch citation.kind {
        case .file:
            path = citation.path
        case .gitCommit:
            path = citation.repoPath ?? citation.path
        case .systemSnapshot:
            path = nil
        }
        return CitationRecord(
            id: UUID().uuidString,
            messageID: messageID,
            kind: citation.kind,
            path: path,
            displayTitle: displayTitle,
            eventDateText: citation.eventDateText,
            snippet: citation.snippet,
            sourceRef: sourceRef,
            ordinal: ordinal
        )
    }

    private static func date(from text: String) -> Date? {
        if let d = ISO8601DateFormatter.keeperGit.date(from: text) { return d }
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: text)
    }
}

extension ISO8601DateFormatter {
    static let keeperGit: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
}
