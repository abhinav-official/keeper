import Foundation
import Darwin
import AppKit

// S10b: native system snapshot capture. No shell-out. No window titles, no command lines, no file contents.
struct SystemSnapshotCPUTicks: Equatable, Sendable {
    let user: UInt64
    let system: UInt64
    let idle: UInt64
    let nice: UInt64

    var used: UInt64 { user &+ system &+ nice }
    var total: UInt64 { user &+ system &+ idle &+ nice }
}

struct SystemSnapshotRAMSample: Equatable, Sendable {
    let usedBytes: Int64
    let totalBytes: Int64
}

struct SystemSnapshotDiskSample: Equatable, Sendable {
    let availableBytes: Int64
    let totalBytes: Int64
}

struct SystemSnapshotAppSample: Equatable, Sendable {
    let name: String
    let rssBytes: Int64
}

struct SystemSnapshotCaptureResult: Equatable, Sendable {
    let row: SystemSnapshotRow
    let topApps: [SystemSnapshotTopAppRow]
}

enum SystemSnapshotCaptureError: Error, Equatable {
    case ramUnavailable
    case cpuUnavailable
    case cpuDeltaInvalid
    case diskUnavailable
}

protocol SystemSnapshotHostProviding: Sendable {
    func ramSample() throws -> SystemSnapshotRAMSample
    func cpuTicks() throws -> SystemSnapshotCPUTicks
}

protocol SystemSnapshotDiskProviding: Sendable {
    func diskSample() throws -> SystemSnapshotDiskSample
}

protocol SystemSnapshotAppsProviding: Sendable {
    func topApps(limit: Int) -> (apps: [SystemSnapshotAppSample], status: SystemSnapshotTopAppsStatus)
}

struct LiveSystemSnapshotHostProvider: SystemSnapshotHostProviding {
    func ramSample() throws -> SystemSnapshotRAMSample {
        var pageSize: vm_size_t = 0
        let pageResult = host_page_size(mach_host_self(), &pageSize)
        guard pageResult == KERN_SUCCESS, pageSize > 0 else { throw SystemSnapshotCaptureError.ramUnavailable }

        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result: kern_return_t = withUnsafeMutablePointer(to: &stats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(mach_host_self(), HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw SystemSnapshotCaptureError.ramUnavailable }

        // RAM use = active + wired + compressed pages (app + wired + compressed). No speculative/file-cache.
        let usedPages = UInt64(stats.active_count) + UInt64(stats.wire_count) + UInt64(stats.compressor_page_count)
        let usedBytes = UInt64(usedPages) * UInt64(pageSize)
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        return SystemSnapshotRAMSample(usedBytes: Int64(clamping: usedBytes), totalBytes: Int64(clamping: totalBytes))
    }

    func cpuTicks() throws -> SystemSnapshotCPUTicks {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result: kern_return_t = withUnsafeMutablePointer(to: &info) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw SystemSnapshotCaptureError.cpuUnavailable }
        // cpu_ticks: USER, SYSTEM, IDLE, NICE
        let user = UInt64(info.cpu_ticks.0)
        let system = UInt64(info.cpu_ticks.1)
        let idle = UInt64(info.cpu_ticks.2)
        let nice = UInt64(info.cpu_ticks.3)
        return SystemSnapshotCPUTicks(user: user, system: system, idle: idle, nice: nice)
    }
}

struct LiveSystemSnapshotDiskProvider: SystemSnapshotDiskProviding {
    func diskSample() throws -> SystemSnapshotDiskSample {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let values = try url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        guard let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity else {
            throw SystemSnapshotCaptureError.diskUnavailable
        }
        return SystemSnapshotDiskSample(availableBytes: Int64(available), totalBytes: Int64(total))
    }
}

struct LiveSystemSnapshotAppsProvider: SystemSnapshotAppsProviding {
    func topApps(limit: Int) -> (apps: [SystemSnapshotAppSample], status: SystemSnapshotTopAppsStatus) {
        let regular = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        guard !regular.isEmpty else { return ([], .ok) }

        var samples: [SystemSnapshotAppSample] = []
        var failures = 0
        for app in regular {
            let pid = app.processIdentifier
            var rssBytes: UInt64 = 0
            let rc = keeper_proc_pid_rss_bytes(pid, &rssBytes)
            guard rc == 0 else {
                failures += 1
                continue
            }
            let rss = Int64(clamping: rssBytes)
            let name = app.localizedName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let bundle = app.bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines)
            let resolved = (name?.isEmpty == false ? name : nil) ?? (bundle?.isEmpty == false ? bundle : nil) ?? "PID \(pid)"
            samples.append(SystemSnapshotAppSample(name: resolved, rssBytes: max(0, rss)))
        }

        if samples.isEmpty {
            return ([], .unavailable)
        }
        let sorted = samples.sorted { lhs, rhs in
            if lhs.rssBytes == rhs.rssBytes { return lhs.name < rhs.name }
            return lhs.rssBytes > rhs.rssBytes
        }
        let top = Array(sorted.prefix(max(0, limit)))
        let status: SystemSnapshotTopAppsStatus = failures > 0 ? .partial : .ok
        return (top, status)
    }
}

struct SystemSnapshotCapture: Sendable {
    let host: any SystemSnapshotHostProviding
    let disk: any SystemSnapshotDiskProviding
    let apps: any SystemSnapshotAppsProviding
    let topAppsLimit: Int

    init(host: any SystemSnapshotHostProviding = LiveSystemSnapshotHostProvider(),
         disk: any SystemSnapshotDiskProviding = LiveSystemSnapshotDiskProvider(),
         apps: any SystemSnapshotAppsProviding = LiveSystemSnapshotAppsProvider(),
         topAppsLimit: Int = 5) {
        self.host = host
        self.disk = disk
        self.apps = apps
        self.topAppsLimit = topAppsLimit
    }

    func capture(cpuDeltaPercent: Double, cpuSampleSeconds: Double, capturedAt: Date) throws -> SystemSnapshotCaptureResult {
        guard cpuSampleSeconds > 0, cpuDeltaPercent.isFinite else { throw SystemSnapshotCaptureError.cpuDeltaInvalid }
        let clampedCPU = min(100.0, max(0.0, cpuDeltaPercent))
        let ram = try host.ramSample()
        let disk = try disk.diskSample()
        let top = apps.topApps(limit: topAppsLimit)

        let row = SystemSnapshotRow(
            capturedAt: capturedAt.timeIntervalSince1970,
            ramUsedBytes: ram.usedBytes,
            ramTotalBytes: ram.totalBytes,
            cpuPercent: clampedCPU,
            cpuSampleSeconds: cpuSampleSeconds,
            diskAvailableBytes: disk.availableBytes,
            diskTotalBytes: disk.totalBytes,
            topAppsStatus: top.status
        )
        let appRows = top.apps.enumerated().map { idx, app in
            SystemSnapshotTopAppRow(rank: idx + 1, appName: app.name, measure: SystemSnapshotTopAppRow.rssMeasure, measureValueBytes: app.rssBytes)
        }
        return SystemSnapshotCaptureResult(row: row, topApps: appRows)
    }

    static func cpuPercent(previous: SystemSnapshotCPUTicks, current: SystemSnapshotCPUTicks) -> Double? {
        let usedDelta = current.used >= previous.used ? (current.used - previous.used) : 0
        let totalDelta = current.total >= previous.total ? (current.total - previous.total) : 0
        guard totalDelta > 0 else { return nil }
        let pct = (Double(usedDelta) / Double(totalDelta)) * 100.0
        guard pct.isFinite else { return nil }
        return min(100.0, max(0.0, pct))
    }
}
