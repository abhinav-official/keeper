import Foundation

/// Maps Endpoint Security events to Keeper ChangeRecords (pure, testable).
/// D-003: metadata only, no file text read at watch time.
/// D-002: app name comes from ES process data only; never guessed.
enum ESEventMapper {
    struct Result: Equatable, Sendable {
        let record: ChangeRecord
    }

    /// Returns nil when the event must not produce a record (e.g. close modified=false).
    /// Size rule:
    /// - unlink: sizeBytesAfter is nil
    /// - create/write/truncate/rename/close(modified): use provided sizeBytesAfter (from stat)
    /// - sizeChange is computed only when both previous and after sizes are known
    static func map(_ event: ESEvent, sizeBytesAfter: Int64?, previousSizeBytes: Int64?) -> Result? {
        guard let kind = changeKind(for: event.action) else { return nil }

        let normalizedPath = NoiseRuleMatcher.normalize(path: event.path)
        guard !normalizedPath.isEmpty else { return nil }

        let resolvedSizeAfter: Int64?
        switch kind {
        case .deleted:
            resolvedSizeAfter = nil
        case .created, .modified, .renamed, .other:
            resolvedSizeAfter = sizeBytesAfter
        }

        let sizeChange: Int64?
        if let resolvedSizeAfter, let previousSizeBytes {
            sizeChange = resolvedSizeAfter - previousSizeBytes
        } else {
            sizeChange = nil
        }

        let record = ChangeRecord(
            path: normalizedPath,
            eventTime: event.eventTime,
            eventKind: kind,
            sizeBytesAfter: resolvedSizeAfter,
            sizeChange: sizeChange,
            appName: event.process.resolvedAppName
        )
        return Result(record: record)
    }

    static func changeKind(for action: ESEvent.Action) -> ChangeEventKind? {
        switch action {
        case .create:
            return .created
        case .write, .truncate:
            return .modified
        case .rename:
            return .renamed
        case .unlink:
            return .deleted
        case .close(let modified):
            return modified ? .modified : nil
        }
    }
}
