import Foundation

final class PermissionPreferences: @unchecked Sendable {
    enum Keys {
        static let hasCompletedFirstRun = "keeper.permission.hasCompletedFirstRun"
        static let scopeMode = "keeper.permission.scopeMode"
        static let pickedFolderPaths = "keeper.permission.pickedFolderPaths"
        static let pausedFolderPaths = "keeper.permission.pausedFolderPaths"
        static let excludedPaths = "keeper.permission.excludedPaths"
    }

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var hasCompletedFirstRun: Bool {
        get { defaults.bool(forKey: Keys.hasCompletedFirstRun) }
        set { defaults.set(newValue, forKey: Keys.hasCompletedFirstRun) }
    }

    var scopeMode: KeeperScopeMode {
        get {
            guard let raw = defaults.string(forKey: Keys.scopeMode),
                  let mode = KeeperScopeMode(rawValue: raw) else {
                return .fullDiskAccess
            }
            return mode
        }
        set { defaults.set(newValue.rawValue, forKey: Keys.scopeMode) }
    }

    var pickedFolderPaths: [String] {
        get { normalizedPaths(forKey: Keys.pickedFolderPaths) }
        set { defaults.set(Self.normalize(paths: newValue), forKey: Keys.pickedFolderPaths) }
    }

    var pausedFolderPaths: [String] {
        get { normalizedPaths(forKey: Keys.pausedFolderPaths) }
        set { defaults.set(Self.normalize(paths: newValue), forKey: Keys.pausedFolderPaths) }
    }

    var excludedPaths: [String] {
        get { normalizedPaths(forKey: Keys.excludedPaths) }
        set { defaults.set(Self.normalize(paths: newValue), forKey: Keys.excludedPaths) }
    }

    func setPaused(_ paused: Bool, for path: String) {
        let normalized = Self.normalize(path: path)
        var current = pausedFolderPaths
        if paused {
            if !current.contains(normalized) { current.append(normalized) }
        } else {
            current.removeAll { $0 == normalized }
        }
        pausedFolderPaths = current
    }

    func addExcludedPath(_ path: String) {
        let normalized = Self.normalize(path: path)
        guard !normalized.isEmpty else { return }
        var current = excludedPaths
        if !current.contains(normalized) {
            current.append(normalized)
            excludedPaths = current
        }
    }

    func removeExcludedPath(_ path: String) {
        let normalized = Self.normalize(path: path)
        excludedPaths = excludedPaths.filter { $0 != normalized }
    }

    private func normalizedPaths(forKey key: String) -> [String] {
        let raw = defaults.stringArray(forKey: key) ?? []
        return Self.normalize(paths: raw)
    }

    static func normalize(path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let standardized = URL(fileURLWithPath: expanded).standardizedFileURL.path
        return URL(fileURLWithPath: standardized).resolvingSymlinksInPath().path
    }

    static func normalize(paths: [String]) -> [String] {
        var seen: Set<String> = []
        var result: [String] = []
        for path in paths {
            let normalized = normalize(path: path)
            guard !normalized.isEmpty, !seen.contains(normalized) else { continue }
            seen.insert(normalized)
            result.append(normalized)
        }
        return result.sorted()
    }
}
