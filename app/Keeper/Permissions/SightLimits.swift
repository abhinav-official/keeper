import Foundation

struct SightLimitRow: Identifiable, Equatable, Sendable {
    enum Kind: String, Sendable {
        case sipProtected
        case systemProtected
        case userExcluded
        case userPaused
    }

    let id: String
    let path: String
    let reason: String
    let kind: Kind

    init(path: String, reason: String, kind: Kind) {
        self.id = kind.rawValue + ":" + path
        self.path = path
        self.reason = reason
        self.kind = kind
    }
}

enum SightLimits {
    /// SIP-protected paths (first). Keeper cannot see these regardless of FDA.
    static let sipProtectedPaths: [String] = [
        "/System",
        "/usr",
        "/bin",
        "/sbin"
    ]

    /// System-managed paths that may be restricted or not useful to claim as visible.
    static let systemProtectedPaths: [String] = [
        "/private/var/db"
    ]

    static func systemClosedRows() -> [SightLimitRow] {
        let sip = sipProtectedPaths.map { path in
            SightLimitRow(
                path: path,
                reason: "Closed by macOS (System Integrity Protection). Keeper cannot see this path.",
                kind: .sipProtected
            )
        }
        let system = systemProtectedPaths.map { path in
            SightLimitRow(
                path: path,
                reason: "Protected by macOS. Keeper may not be able to see this path.",
                kind: .systemProtected
            )
        }
        return sip + system
    }

    static func userRows(excludedPaths: [String], pausedFolderPaths: [String]) -> [SightLimitRow] {
        let excluded = PermissionPreferences.normalize(paths: excludedPaths).map {
            SightLimitRow(path: $0, reason: "Excluded by you. Keeper does not record this path.", kind: .userExcluded)
        }
        let paused = PermissionPreferences.normalize(paths: pausedFolderPaths).map {
            SightLimitRow(path: $0, reason: "Paused by you. Keeper does not record this folder.", kind: .userPaused)
        }
        return excluded + paused
    }

    static func allRows(excludedPaths: [String], pausedFolderPaths: [String]) -> [SightLimitRow] {
        systemClosedRows() + userRows(excludedPaths: excludedPaths, pausedFolderPaths: pausedFolderPaths)
    }
}
