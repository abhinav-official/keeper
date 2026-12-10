import Foundation

enum KeeperScopeMode: String, Codable, CaseIterable, Sendable {
    case fullDiskAccess
    case pickedFolders
}

enum KeeperPermissionState: Equatable, Sendable {
    case needsFirstRun
    case activeFull
    case activePickedFolders
    case revokedFullDiskAccess

    var isPaused: Bool {
        switch self {
        case .needsFirstRun, .revokedFullDiskAccess:
            return true
        case .activeFull, .activePickedFolders:
            return false
        }
    }

    var statusLine: String {
        switch self {
        case .needsFirstRun:
            return "Permission not set up yet."
        case .activeFull:
            return "Full Disk Access mode. Keeper watches your home and user temp folders."
        case .activePickedFolders:
            return "Small-scope mode. Keeper watches only the folders you picked."
        case .revokedFullDiskAccess:
            return "Full Disk Access was taken back. Watching is stopped."
        }
    }
}
