import Foundation

struct NoiseRuleMatcher: Sendable {
    private let rules: [NoiseRule]
    private let homeDirectory: String

    init(rules: [NoiseRule], homeDirectory: String = NSHomeDirectory()) {
        self.rules = rules
        self.homeDirectory = homeDirectory
    }

    init(rules: NoiseRules, homeDirectory: String = NSHomeDirectory()) {
        self.init(rules: rules.rules, homeDirectory: homeDirectory)
    }

    func match(path: String) -> NoiseRule? {
        let normalizedPath = Self.normalize(path: path, homeDirectory: homeDirectory)
        for rule in rules {
            let pattern = Self.normalize(path: rule.pattern, homeDirectory: homeDirectory)
            if matches(normalizedPath: normalizedPath, rule: rule, normalizedPattern: pattern) {
                return rule
            }
        }
        return nil
    }

    func isNoise(path: String) -> Bool {
        match(path: path) != nil
    }

    static func normalize(path: String, homeDirectory: String = NSHomeDirectory()) -> String {
        var expanded = path
        if expanded == "~" {
            expanded = homeDirectory
        } else if expanded.hasPrefix("~/") {
            expanded = homeDirectory + String(expanded.dropFirst(1))
        }
        let standardized = (expanded as NSString).standardizingPath
        return standardized
    }

    private func matches(normalizedPath: String, rule: NoiseRule, normalizedPattern: String) -> Bool {
        switch rule.matchType {
        case .pathPrefix:
            return hasPathPrefix(normalizedPath, prefix: normalizedPattern)
        case .glob:
            return matchesGlob(normalizedPath: normalizedPath, pattern: normalizedPattern)
        }
    }

    private func hasPathPrefix(_ path: String, prefix: String) -> Bool {
        if path == prefix { return true }
        let normalizedPrefix = prefix.hasSuffix("/") ? prefix : prefix + "/"
        return path.hasPrefix(normalizedPrefix)
    }

    private func matchesGlob(normalizedPath: String, pattern: String) -> Bool {
        // Minimal glob support for named config patterns used by noise-rules.json.
        // Supported forms: "**/segment/**" (contains path segment), "prefix*" handled literally except **.
        if pattern.hasPrefix("**/") && pattern.hasSuffix("/**") {
            let segment = String(pattern.dropFirst(3).dropLast(3))
            let needle = "/" + segment + "/"
            if normalizedPath.contains(needle) { return true }
            if normalizedPath.hasSuffix("/" + segment) { return true }
            if normalizedPath.contains("/" + segment + "/") { return true }
            // Also match when path is exactly inside a root named segment.
            if normalizedPath == segment || normalizedPath.hasPrefix(segment + "/") { return true }
            return false
        }
        if pattern.hasSuffix("/**") {
            let prefix = String(pattern.dropLast(3))
            return hasPathPrefix(normalizedPath, prefix: prefix)
        }
        if pattern.hasPrefix("**/") {
            let suffix = String(pattern.dropFirst(3))
            return normalizedPath.hasSuffix("/" + suffix) || normalizedPath == suffix
        }
        return normalizedPath == pattern
    }
}
