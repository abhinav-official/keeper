import Foundation

struct IndexableFilePolicy: Sendable {
    let watchPolicy: WatchPolicy
    let noiseMatcher: NoiseRuleMatcher
    let storePaths: StorePaths
    let maxBytes: Int64

    static let allowedExtensions: Set<String> = [
        "md", "markdown", "txt", "text",
        "swift", "m", "mm", "h", "c", "cc", "cpp", "hpp",
        "js", "jsx", "ts", "tsx", "json", "yaml", "yml", "toml", "xml", "html", "htm", "css", "scss",
        "sh", "bash", "zsh", "fish",
        "py", "rb", "go", "rs", "java", "kt", "kts", "scala", "php",
        "sql", "csv", "tsv", "log",
        "plist", "strings", "env", "gitignore", "gitattributes",
        "rst", "adoc", "tex"
    ]

    static let allowedBasenames: Set<String> = [
        "README", "LICENSE", "Makefile", "Dockerfile", "Podfile", "Gemfile", "Rakefile",
        ".gitignore", ".gitattributes", ".env", ".env.example"
    ]

    init(watchPolicy: WatchPolicy, noiseMatcher: NoiseRuleMatcher, storePaths: StorePaths = .default(), maxBytes: Int64 = 1_048_576) {
        self.watchPolicy = watchPolicy
        self.noiseMatcher = noiseMatcher
        self.storePaths = storePaths
        self.maxBytes = max(1, maxBytes)
    }

    func evaluate(path rawPath: String, fileSize: Int64? = nil) -> IndexSkipReason? {
        let path = PermissionPreferences.normalize(path: rawPath)
        guard !path.isEmpty else { return .missing }

        if isInternalKeeperPath(path) { return .internalKeeperPath }
        if !watchPolicy.allows(path: path) { return .notAllowedByPolicy }
        if noiseMatcher.match(path: path) != nil { return .noisePath }
        if !isSupportedTextPath(path) { return .unsupportedFileType }
        if let fileSize, fileSize > maxBytes { return .tooLarge }
        return nil
    }

    func isSupportedTextPath(_ path: String) -> Bool {
        let url = URL(fileURLWithPath: path)
        let ext = url.pathExtension.lowercased()
        if !ext.isEmpty, Self.allowedExtensions.contains(ext) { return true }
        let base = url.lastPathComponent
        if Self.allowedBasenames.contains(base) { return true }
        // Allow extensionless README/LICENSE-like names
        if Self.allowedBasenames.contains(base.uppercased()) { return true }
        return false
    }

    func isInternalKeeperPath(_ path: String) -> Bool {
        let normalized = PermissionPreferences.normalize(path: path)
        let db = PermissionPreferences.normalize(path: storePaths.databaseURL.path)
        let backup = PermissionPreferences.normalize(path: storePaths.backupURL.path)
        if normalized == db || normalized == backup { return true }
        if normalized == db + "-wal" || normalized == db + "-shm" { return true }
        if normalized == backup + "-wal" || normalized == backup + "-shm" { return true }
        // Never index anything inside the Keeper app support store directory by accident.
        let dir = PermissionPreferences.normalize(path: storePaths.directoryURL.path)
        let prefix = dir.hasSuffix("/") ? dir : dir + "/"
        if normalized.hasPrefix(prefix) { return true }
        return false
    }
}
