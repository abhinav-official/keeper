import Foundation

struct WatchPolicy: Equatable, Sendable {
    let scopeMode: KeeperScopeMode
    let allowedRoots: [String]
    let pausedFolderPaths: [String]
    let excludedPaths: [String]

    init(
        scopeMode: KeeperScopeMode,
        allowedRoots: [String],
        pausedFolderPaths: [String],
        excludedPaths: [String]
    ) {
        self.scopeMode = scopeMode
        self.allowedRoots = PermissionPreferences.normalize(paths: allowedRoots)
        self.pausedFolderPaths = PermissionPreferences.normalize(paths: pausedFolderPaths)
        self.excludedPaths = PermissionPreferences.normalize(paths: excludedPaths)
    }

    func allows(path: String) -> Bool {
        let normalized = PermissionPreferences.normalize(path: path)
        guard !normalized.isEmpty else { return false }

        if isCovered(normalized, by: excludedPaths) { return false }
        if isCovered(normalized, by: pausedFolderPaths) { return false }

        switch scopeMode {
        case .fullDiskAccess:
            return true
        case .pickedFolders:
            guard !allowedRoots.isEmpty else { return false }
            return isCovered(normalized, by: allowedRoots)
        }
    }

    private func isCovered(_ path: String, by roots: [String]) -> Bool {
        for root in roots {
            if path == root { return true }
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if path.hasPrefix(prefix) { return true }
        }
        return false
    }
}
