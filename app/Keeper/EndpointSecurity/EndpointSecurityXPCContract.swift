import Foundation

/// S9 XPC hand-off shape (app <-> Endpoint Security system extension).
/// The extension receives ES messages, maps/drops them, then sends records to the app.
/// The app owns store/index/UI. No file text crosses this boundary.
enum EndpointSecurityXPC {
    static let serviceName = "com.keeper.endpoint-security.xpc"

    /// Wire-safe payload for a mapped record. App converts this to ChangeRecord.
    struct RecordPayload: Codable, Equatable, Sendable {
        let path: String
        let eventTime: Date
        let eventKindRawValue: String
        let sizeBytesAfter: Int64?
        let sizeChange: Int64?
        let appName: String?

        init(record: ChangeRecord) {
            self.path = record.path
            self.eventTime = record.eventTime
            self.eventKindRawValue = record.eventKind.rawValue
            self.sizeBytesAfter = record.sizeBytesAfter
            self.sizeChange = record.sizeChange
            self.appName = record.appName
        }

        func makeRecord() -> ChangeRecord? {
            guard let kind = ChangeEventKind(rawValue: eventKindRawValue) else { return nil }
            return ChangeRecord(
                path: path,
                eventTime: eventTime,
                eventKind: kind,
                sizeBytesAfter: sizeBytesAfter,
                sizeChange: sizeChange,
                appName: appName
            )
        }
    }

    struct NoisePayload: Codable, Equatable, Sendable {
        let ruleID: String
        let ruleName: String
        let eventTime: Date
        let count: Int

        init(noise: NoiseCount) {
            self.ruleID = noise.ruleID
            self.ruleName = noise.ruleName
            self.eventTime = noise.eventTime
            self.count = noise.count
        }

        func makeNoiseCount() -> NoiseCount {
            NoiseCount(ruleID: ruleID, ruleName: ruleName, eventTime: eventTime, count: count)
        }
    }
}

/// App-side receiver. Extension calls this over XPC after policy/noise mapping.
@objc protocol KeeperEndpointSecurityXPCProtocol {
    func sendRecord(_ payloadData: Data)
    func sendNoise(_ payloadData: Data)
    func ping(_ reply: @escaping (Bool) -> Void)
}
