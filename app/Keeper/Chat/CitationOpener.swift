import AppKit
import Foundation

protocol CitationOpening {
    @MainActor func openCitation(path: String) -> Bool
}

struct WorkspaceCitationOpener: CitationOpening {
    @MainActor
    func openCitation(path: String) -> Bool {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let url = URL(fileURLWithPath: trimmed)
        return NSWorkspace.shared.open(url)
    }
}

enum CitationOpenMessages {
    static let missingFile = "Keeper couldn't open that file. It may have moved."
}
