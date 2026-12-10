import AppKit
import Foundation

final class PermissionAskViewModel: ObservableObject {
    @Published private(set) var statusLine: String
    @Published private(set) var hasCompletedChoice: Bool = false
    @Published private(set) var selectedMode: KeeperScopeMode?
    @Published private(set) var pickedFolders: [String] = []

    let preferences: PermissionPreferences
    private let checker: FullDiskAccessChecking
    private let onComplete: (KeeperScopeMode, [String]) -> Void

    init(
        preferences: PermissionPreferences,
        checker: FullDiskAccessChecking = FullDiskAccessChecker(),
        onComplete: @escaping (KeeperScopeMode, [String]) -> Void
    ) {
        self.preferences = preferences
        self.checker = checker
        self.onComplete = onComplete
        self.statusLine = "Keeper needs your choice before it starts watching."
    }

    var grantExplanation: String {
        "If you grant Full Disk Access, Keeper can watch file changes in your home and user temp folders. Some system paths stay closed by macOS (for example System Integrity Protection paths). You can take the grant back at any time in System Settings."
    }

    var cannotSeeExplanation: String {
        "Keeper never claims full sight. It cannot see system-protected paths, and it will only watch the folders you allow."
    }

    var smallScopeExplanation: String {
        "If you do not grant Full Disk Access, you can pick folders instead. That starts Keeper in a small scope and it will miss changes outside those folders."
    }

    func openSystemSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") else { return }
        NSWorkspace.shared.open(url)
        statusLine = "System Settings opened. After granting access, return here and choose “I granted access”."
    }

    func confirmFullDiskAccess() {
        let result = checker.check()
        if result.isGranted {
            selectedMode = .fullDiskAccess
            pickedFolders = []
            preferences.scopeMode = .fullDiskAccess
            preferences.pickedFolderPaths = []
            preferences.hasCompletedFirstRun = true
            statusLine = "Full Disk Access detected. Keeper will start in full-scope mode."
            hasCompletedChoice = true
            onComplete(.fullDiskAccess, [])
        } else {
            statusLine = "Full Disk Access is not detected yet. You can grant it in System Settings, or choose picked folders for a small scope."
        }
    }

    func choosePickedFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.prompt = "Choose folders"
        panel.message = "Pick folders for Keeper to watch. This is a small scope."
        let response = panel.runModal()
        guard response == .OK else {
            statusLine = "No folders picked. You can try again, or grant Full Disk Access."
            return
        }
        confirmPickedFolders(panel.urls.map { $0.path })
    }

    func confirmPickedFolders(_ paths: [String]) {
        let normalized = PermissionPreferences.normalize(paths: paths)
        guard !normalized.isEmpty else {
            statusLine = "No valid folders were picked."
            return
        }
        pickedFolders = normalized
        selectedMode = .pickedFolders
        preferences.scopeMode = .pickedFolders
        preferences.pickedFolderPaths = normalized
        preferences.hasCompletedFirstRun = true
        statusLine = "Small-scope mode selected. Keeper will watch only the folders you picked."
        hasCompletedChoice = true
        onComplete(.pickedFolders, normalized)
    }
}
