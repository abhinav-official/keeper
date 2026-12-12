import Foundation

enum SystemSnapshotTopAppsStatus: String, Codable, Equatable, Sendable {
    case ok
    case partial
    case unavailable
}

struct SystemSnapshotTopAppRow: Equatable, Sendable {
    let rank: Int
    let appName: String
    /// Measure name. v1 is locked to resident memory bytes.
    let measure: String
    let measureValueBytes: Int64

    static let rssMeasure = "rss_bytes"
}

struct SystemSnapshotRow: Equatable, Sendable {
    let capturedAt: Double
    let ramUsedBytes: Int64
    let ramTotalBytes: Int64
    /// CPU use percent over a real sample interval (delta used / delta total * 100), 0...100.
    let cpuPercent: Double
    /// Actual CPU sample interval in seconds used for the delta. > 0.
    let cpuSampleSeconds: Double
    let diskAvailableBytes: Int64
    let diskTotalBytes: Int64
    let topAppsStatus: SystemSnapshotTopAppsStatus
}

struct SystemSnapshotTopAppRecord: Equatable, Sendable {
    let snapshotID: Int64
    let rank: Int
    let appName: String
    let measure: String
    let measureValueBytes: Int64
}

struct SystemSnapshotRecord: Equatable, Sendable {
    let id: Int64
    let capturedAt: Double
    let ramUsedBytes: Int64
    let ramTotalBytes: Int64
    let cpuPercent: Double
    let cpuSampleSeconds: Double
    let diskAvailableBytes: Int64
    let diskTotalBytes: Int64
    let topAppsStatus: SystemSnapshotTopAppsStatus
    let topApps: [SystemSnapshotTopAppRecord]

    var capturedDate: Date {
        Date(timeIntervalSince1970: capturedAt)
    }
}
