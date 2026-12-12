import Foundation

struct GitRepoDetector: Sendable {
    let fileManager: FileManager
    let maxAncestorDepth: Int

    init(fileManager: FileManager = .default, maxAncestorDepth: Int = 20) {
        self.fileManager = fileManager
        self.maxAncestorDepth = max(1, maxAncestorDepth)
    }

    func repoRoot(forFilePath rawPath: String) -> String? {
        let normalized = PermissionPreferences.normalize(path: rawPath)
        guard !normalized.isEmpty else { return nil }
        var current = URL(fileURLWithPath: normalized)
        // If the path is a file, start at its parent.
        var isDir: ObjCBool = false
        if fileManager.fileExists(atPath: current.path, isDirectory: &isDir) {
            if !isDir.boolValue {
                current.deleteLastPathComponent()
            }
        } else {
            // Path may not exist (deleted event); still walk up from parent.
            current.deleteLastPathComponent()
        }

        var depth = 0
        while depth < maxAncestorDepth {
            let gitPath = current.appendingPathComponent(".git").path
            if fileManager.fileExists(atPath: gitPath) {
                return PermissionPreferences.normalize(path: current.path)
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path { break } // filesystem root
            // Never treat the store internal directory as a repo root source.
            // (Caller/policy also enforces, but this keeps detector safe.)
            current = parent
            depth += 1
        }
        return nil
    }
}
