import Foundation
import ProductAnalyticsCore

public struct AnalyticsDebugRecord: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let recordedAt: Date
    public let event: AnalyticsEvent

    public init(id: UUID = UUID(), recordedAt: Date = Date(), event: AnalyticsEvent) {
        self.id = id
        self.recordedAt = recordedAt
        self.event = event
    }
}

/// Provider dispatch'lerini yerel bellekte tutar. Backend teslim makbuzu değildir.
public final class AnalyticsRecordingProvider: AnalyticsProvider, @unchecked Sendable {
    public static let shared = AnalyticsRecordingProvider()

    private let capacity: Int
    private let lock = NSLock()
    private var records: [AnalyticsDebugRecord] = []
    private var collectionEnabled = true

    public init(capacity: Int = 100) {
        self.capacity = max(1, capacity)
    }

    public func track(_ event: AnalyticsEvent) {
        lock.lock()
        defer { lock.unlock() }
        guard collectionEnabled else { return }
        records.append(AnalyticsDebugRecord(event: event))
        if records.count > capacity {
            records.removeFirst(records.count - capacity)
        }
    }

    public func setCollectionEnabled(_ enabled: Bool) {
        lock.lock()
        collectionEnabled = enabled
        lock.unlock()
    }

    public func reset() {
        clear()
    }

    public func snapshot(newestFirst: Bool = true) -> [AnalyticsDebugRecord] {
        lock.lock()
        defer { lock.unlock() }
        return newestFirst ? records.reversed() : records
    }

    public func isCollectionEnabled() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return collectionEnabled
    }

    public func clear() {
        lock.lock()
        records.removeAll()
        lock.unlock()
    }
}
