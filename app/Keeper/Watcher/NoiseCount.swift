import Foundation

struct NoiseCount: Equatable, Codable, Sendable {
    let ruleID: String
    let ruleName: String
    let eventTime: Date
    let count: Int

    init(ruleID: String, ruleName: String, eventTime: Date, count: Int = 1) {
        self.ruleID = ruleID
        self.ruleName = ruleName
        self.eventTime = eventTime
        self.count = count
    }
}
