import Foundation
import Darwin

struct WatchScope: Equatable, Sendable {
    let roots: [String]

    static func levelB(
        homeDirectory: String = NSHomeDirectory(),
        temporaryDirectory: String = NSTemporaryDirectory(),
        fileManager: FileManager = .default,
        darwinUserTempDirectory: String? = darwinUserTempDirectory()
    ) -> WatchScope {
        var candidates: [String] = []
        candidates.append(homeDirectory)
        candidates.append(temporaryDirectory)

        // NSTemporaryDirectory() is usually /var/folders/.../T/. Include the per-user
        // temp root (/var/folders/.../<id>/) so sibling user temp folders are covered,
        // without widening to all /var (D-002 level B).
        let tempURL = URL(fileURLWithPath: temporaryDirectory)
        let userTempRoot = tempURL.deletingLastPathComponent().path
        if userTempRoot.hasPrefix("/var/folders/") || userTempRoot.hasPrefix("/private/var/folders/") {
            candidates.append(userTempRoot)
        }

        if let darwinUserTemp = darwinUserTempDirectory {
            candidates.append(darwinUserTemp)
        }

        let normalized = candidates
            .map { canonicalPath($0, fileManager: fileManager) }
            .filter { !$0.isEmpty }

        // Deduplicate and drop roots that are already covered by another root.
        var unique: [String] = []
        for path in normalized.sorted(by: { $0.count < $1.count }) {
            if unique.contains(where: { covers(root: $0, path: path) }) {
                continue
            }
            unique.removeAll(where: { covers(root: path, path: $0) })
            unique.append(path)
        }

        return WatchScope(roots: unique.sorted())
    }

    static func pickedFolders(_ paths: [String], fileManager: FileManager = .default) -> WatchScope {
        let normalized = paths
            .map { canonicalPath($0, fileManager: fileManager) }
            .filter { !$0.isEmpty }
            .filter { fileManager.fileExists(atPath: $0) }

        var unique: [String] = []
        for path in normalized.sorted(by: { $0.count < $1.count }) {
            if unique.contains(where: { covers(root: $0, path: path) }) {
                continue
            }
            unique.removeAll(where: { covers(root: path, path: $0) })
            unique.append(path)
        }
        return WatchScope(roots: unique.sorted())
    }

    static func canonicalPath(_ path: String, fileManager: FileManager = .default) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        // Resolve symlinks for stable comparisons (/var -> /private/var).
        let resolved = URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
        return resolved
    }

    static func covers(root: String, path: String) -> Bool {
        if root == path { return true }
        let prefix = root.hasSuffix("/") ? root : root + "/"
        return path.hasPrefix(prefix)
    }

    private static func darwinUserTempDirectory() -> String? {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let result = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard result > 0 else { return nil }
        let path = String(cString: buffer)
        return path.isEmpty ? nil : path
    }
}
