import Foundation

struct EventRow: Equatable, Sendable {
    let id: String
    let path: String
    let eventTime: Double
    let eventKind: String
    let sizeBytesAfter: Int64?
    let sizeChange: Int64?
    let appName: String?
    let recordedAt: Double
}

struct NoiseCountRow: Equatable, Sendable {
    let ruleID: String
    let ruleName: String
    let eventTime: Double
    let count: Int
    let recordedAt: Double
}

enum StoreRow {
    static func eventRow(from record: ChangeRecord, recordedAt: Date = Date()) -> EventRow {
        EventRow(
            id: record.id.uuidString,
            path: record.path,
            eventTime: record.eventTime.timeIntervalSince1970,
            eventKind: record.eventKind.rawValue,
            sizeBytesAfter: record.sizeBytesAfter,
            sizeChange: record.sizeChange,
            appName: record.appName,
            recordedAt: recordedAt.timeIntervalSince1970
        )
    }

    static func noiseRow(from noise: NoiseCount, recordedAt: Date = Date()) -> NoiseCountRow {
        NoiseCountRow(
            ruleID: noise.ruleID,
            ruleName: noise.ruleName,
            eventTime: noise.eventTime.timeIntervalSince1970,
            count: noise.count,
            recordedAt: recordedAt.timeIntervalSince1970
        )
    }

    static func changeRecord(from row: EventRow) -> ChangeRecord? {
        guard let uuid = UUID(uuidString: row.id),
              let kind = ChangeEventKind(rawValue: row.eventKind) else {
            return nil
        }
        return ChangeRecord(
            id: uuid,
            path: row.path,
            eventTime: Date(timeIntervalSince1970: row.eventTime),
            eventKind: kind,
            sizeBytesAfter: row.sizeBytesAfter,
            sizeChange: row.sizeChange,
            appName: row.appName
        )
    }

    static func noiseCount(from row: NoiseCountRow) -> NoiseCount {
        NoiseCount(
            ruleID: row.ruleID,
            ruleName: row.ruleName,
            eventTime: Date(timeIntervalSince1970: row.eventTime),
            count: row.count
        )
    }
}
