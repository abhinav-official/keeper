import Foundation

struct StorePaths: Sendable {
    let directoryURL: URL
    let databaseURL: URL
    let backupURL: URL

    init(directoryURL: URL, databaseName: String = "keeper.sqlite", backupName: String = "keeper.backup.sqlite") {
        self.directoryURL = directoryURL
        self.databaseURL = directoryURL.appendingPathComponent(databaseName)
        self.backupURL = directoryURL.appendingPathComponent(backupName)
    }

    static func `default`(fileManager: FileManager = .default) -> StorePaths {
        let appSupport = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = appSupport.appendingPathComponent("Keeper", isDirectory: true)
        return StorePaths(directoryURL: dir)
    }

    func ensureDirectoryExists(fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }
}
