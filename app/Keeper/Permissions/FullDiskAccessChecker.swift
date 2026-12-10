import Foundation

struct FullDiskAccessCheckResult: Equatable, Sendable {
    let isGranted: Bool
    let probedPath: String?
}

protocol FullDiskAccessChecking: Sendable {
    func check() -> FullDiskAccessCheckResult
}

struct FullDiskAccessChecker: FullDiskAccessChecking, Sendable {
    let probePaths: [String]
    let isReadable: @Sendable (String) -> Bool

    init(
        homeDirectory: String = NSHomeDirectory(),
        fileManager: FileManager = .default,
        probePaths: [String]? = nil
    ) {
        let home = PermissionPreferences.normalize(path: homeDirectory)
        let defaults = [
            (home as NSString).appendingPathComponent("Library/Mail"),
            (home as NSString).appendingPathComponent("Library/Safari"),
            (home as NSString).appendingPathComponent("Library/Application Support/com.apple.TCC")
        ]
        self.probePaths = (probePaths ?? defaults).map { PermissionPreferences.normalize(path: $0) }
        self.isReadable = { path in
            fileManager.isReadableFile(atPath: path)
        }
    }

    init(probePaths: [String], isReadable: @escaping @Sendable (String) -> Bool) {
        self.probePaths = probePaths.map { PermissionPreferences.normalize(path: $0) }
        self.isReadable = isReadable
    }

    func check() -> FullDiskAccessCheckResult {
        for path in probePaths {
            if isReadable(path) {
                return FullDiskAccessCheckResult(isGranted: true, probedPath: path)
            }
        }
        return FullDiskAccessCheckResult(isGranted: false, probedPath: nil)
    }
}
