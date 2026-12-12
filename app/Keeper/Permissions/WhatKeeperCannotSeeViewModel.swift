import Foundation

struct ManagedFolderRow: Identifiable, Equatable, Sendable {
    let path: String
    let isPaused: Bool

    var id: String { path }
}

final class WhatKeeperCannotSeeViewModel: ObservableObject {
    @Published private(set) var state: KeeperPermissionState
    @Published private(set) var systemRows: [SightLimitRow] = []
    @Published private(set) var excludedPaths: [String] = []
    @Published private(set) var managedFolders: [ManagedFolderRow] = []
    @Published var newExcludedPath: String = ""
    @Published private(set) var watchLevelStatus: WatchLevelStatus

    let preferences: PermissionPreferences
    private let checker: FullDiskAccessChecking
    private let onPolicyChanged: () -> Void
    private let onRevocationDetected: () -> Void

    init(
        preferences: PermissionPreferences,
        checker: FullDiskAccessChecking = FullDiskAccessChecker(),
        watchLevelStatus: WatchLevelStatus = WatchLevelStatus(),
        onPolicyChanged: @escaping () -> Void = {},
        onRevocationDetected: @escaping () -> Void = {}
    ) {
        self.preferences = preferences
        self.checker = checker
        self.watchLevelStatus = watchLevelStatus
        self.onPolicyChanged = onPolicyChanged
        self.onRevocationDetected = onRevocationDetected
        self.state = .needsFirstRun
        refresh()
    }

    var neverClaimFullSightText: String {
        "Keeper never claims full sight. It shows what it cannot see and what you paused or excluded."
    }

    var scopeText: String {
        switch preferences.scopeMode {
        case .fullDiskAccess:
            return "Scope mode: Full Disk Access (home and user temp folders)."
        case .pickedFolders:
            return "Scope mode: small scope (only folders you picked)."
        }
    }

    var levelRowText: String {
        "Level: \(watchLevelStatus.activeLevel.displayName)"
    }

    var watchLevelStatusLine: String {
        watchLevelStatus.statusLine
    }

    var appNameLimitText: String {
        watchLevelStatus.appNameLimitRowText
    }

    var systemSnapshotLimitText: String {
        "System snapshots record memory, CPU, disk free, and the names of up to 5 apps using the most memory. They do not include file contents, window titles, command lines, or what you typed."
    }

    func updateWatchLevelStatus(_ status: WatchLevelStatus) {
        watchLevelStatus = status
    }

    func refresh() {
        let result = checker.check()
        if !preferences.hasCompletedFirstRun {
            state = .needsFirstRun
        } else {
            switch preferences.scopeMode {
            case .fullDiskAccess:
                state = result.isGranted ? .activeFull : .revokedFullDiskAccess
            case .pickedFolders:
                state = .activePickedFolders
            }
        }
        systemRows = SightLimits.systemClosedRows()
        excludedPaths = preferences.excludedPaths
        managedFolders = managedFolderPaths().map { path in
            ManagedFolderRow(path: path, isPaused: preferences.pausedFolderPaths.contains(path))
        }
        if state == .revokedFullDiskAccess {
            onRevocationDetected()
        }
    }

    func togglePause(for path: String) {
        let currentlyPaused = preferences.pausedFolderPaths.contains(path)
        preferences.setPaused(!currentlyPaused, for: path)
        refresh()
        onPolicyChanged()
    }

    func addExcludedPath() {
        let trimmed = newExcludedPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        preferences.addExcludedPath(trimmed)
        newExcludedPath = ""
        refresh()
        onPolicyChanged()
    }

    func removeExcludedPath(_ path: String) {
        preferences.removeExcludedPath(path)
        refresh()
        onPolicyChanged()
    }

    func addPickedFolder(_ path: String) {
        let normalized = PermissionPreferences.normalize(path: path)
        guard !normalized.isEmpty else { return }
        var picked = preferences.pickedFolderPaths
        if !picked.contains(normalized) {
            picked.append(normalized)
            preferences.pickedFolderPaths = picked
        }
        refresh()
        onPolicyChanged()
    }

    func removePickedFolder(_ path: String) {
        let normalized = PermissionPreferences.normalize(path: path)
        preferences.pickedFolderPaths = preferences.pickedFolderPaths.filter { $0 != normalized }
        preferences.setPaused(false, for: normalized)
        refresh()
        onPolicyChanged()
    }

    private func managedFolderPaths() -> [String] {
        switch preferences.scopeMode {
        case .fullDiskAccess:
            let roots = WatchScope.levelB().roots
            let extras = preferences.pausedFolderPaths.filter { !roots.contains($0) }
            return PermissionPreferences.normalize(paths: roots + extras)
        case .pickedFolders:
            return preferences.pickedFolderPaths
        }
    }
}
