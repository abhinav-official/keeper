import AppKit
import Foundation

protocol CitationOpening {
    @MainActor func openCitation(_ citation: Citation) -> Bool
}

struct WorkspaceCitationOpener: CitationOpening {
    @MainActor
    func openCitation(_ citation: Citation) -> Bool {
        let rawPath: String
        switch citation.kind {
        case .file:
            rawPath = citation.path
        case .gitCommit:
            rawPath = citation.repoPath ?? citation.path
        case .systemSnapshot:
            return false
        }
        let trimmed = rawPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let url = URL(fileURLWithPath: trimmed)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return false }
        return NSWorkspace.shared.open(url)
    }
}

enum CitationOpenMessages {
    static let missingFile = "Keeper couldn't open that file. It may have moved."
    static let missingRepoFolder = "Keeper couldn't open that folder. It may have moved."

    static func missing(for kind: CitationKind) -> String {
        switch kind {
        case .file: return missingFile
        case .gitCommit: return missingRepoFolder
        case .systemSnapshot: return ""
        }
    }
}
