import XCTest
@testable import Keeper

final class NoiseRuleMatcherTests: XCTestCase {
    private func makeRules() -> NoiseRules {
        NoiseRules(version: 1, rules: [
            NoiseRule(id: "apple-user-caches", name: "Apple user caches", matchType: .pathPrefix, pattern: "~/Library/Caches/"),
            NoiseRule(id: "git-objects", name: "Git object store churn", matchType: .glob, pattern: "**/.git/objects/**"),
        ])
    }

    func testMatchesNamedCacheRule() {
        let matcher = NoiseRuleMatcher(rules: makeRules(), homeDirectory: "/Users/test")

        let match = matcher.match(path: "/Users/test/Library/Caches/com.apple.Safari/Cache.db")

        XCTAssertEqual(match?.id, "apple-user-caches")
        XCTAssertEqual(match?.name, "Apple user caches")
    }

    func testUserFileDoesNotMatchNoiseRules() {
        let matcher = NoiseRuleMatcher(rules: makeRules(), homeDirectory: "/Users/test")

        let match = matcher.match(path: "/Users/test/Documents/plan.md")

        XCTAssertNil(match)
    }

    func testNormalizesPathBeforeMatch() {
        let matcher = NoiseRuleMatcher(rules: makeRules(), homeDirectory: "/Users/test")

        let match = matcher.match(path: "~/Library/Caches/../Caches/com.apple.Safari/tmp")

        XCTAssertEqual(match?.id, "apple-user-caches")
    }
}
