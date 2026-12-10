import Foundation

struct NoiseRules: Codable, Equatable, Sendable {
    let version: Int
    let rules: [NoiseRule]
}

struct NoiseRule: Codable, Equatable, Sendable, Identifiable {
    enum MatchType: String, Codable, Equatable, Sendable {
        case pathPrefix
        case glob
    }

    let id: String
    let name: String
    let matchType: MatchType
    let pattern: String

    var isPathPrefix: Bool { matchType == .pathPrefix }
}

enum NoiseRulesLoader {
    static func loadBundled(bundle: Bundle = .main, resource: String = "noise-rules", subdirectory: String? = nil) throws -> NoiseRules {
        let url = bundle.url(forResource: resource, withExtension: "json", subdirectory: subdirectory)
            ?? bundle.url(forResource: resource, withExtension: "json", subdirectory: "Config")
            ?? bundle.url(forResource: resource, withExtension: "json")
        guard let url else {
            throw NoiseRulesError.missingResource(resource)
        }
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(NoiseRules.self, from: data)
    }

    static func load(from url: URL) throws -> NoiseRules {
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(NoiseRules.self, from: data)
    }
}

enum NoiseRulesError: Error, Equatable {
    case missingResource(String)
}
