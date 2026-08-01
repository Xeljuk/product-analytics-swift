import Foundation
import CryptoKit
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

/// DEBUG/QA build'lerinden yalnız geliştiricinin makinesindeki canlı analiz
/// kolektörüne event gönderir. Ham kullanıcı kimliği gönderilmez; kullanıcı ve
/// kurulum kimlikleri proje namespace'i içinde SHA-256 ile pseudonymize edilir.
public final class AnalyticsHTTPDebugProvider: AnalyticsProvider, @unchecked Sendable {
    public struct Configuration: Sendable {
        public let endpoint: URL
        public let projectID: String
        public let token: String
        public let allowedUserPropertyNames: Set<String>

        public init(
            endpoint: URL,
            projectID: String,
            token: String,
            allowedUserPropertyNames: Set<String> = []
        ) {
            self.endpoint = endpoint
            self.projectID = projectID
            self.token = token
            self.allowedUserPropertyNames = allowedUserPropertyNames
        }
    }

    private static let blockedPropertyNames: Set<String> = [
        "address", "auth_token", "date_of_birth", "device_id", "email",
        "first_name", "full_name", "idfa", "last_name", "message",
        "password", "phone", "prompt", "query", "search_query", "token",
    ]

    private let configuration: Configuration
    private let installationIDHash: String
    private let sendRequest: @Sendable (URLRequest) -> Void
    private let lock = NSLock()
    private var collectionEnabled = true
    private var userIDHash: String?
    private var userProperties: [String: String] = [:]

    public convenience init(
        configuration: Configuration,
        defaults: UserDefaults = .standard,
        session: URLSession = .shared
    ) {
        let key = "product_analytics_debug_installation_id_\(configuration.projectID)"
        let installationIdentifier: String
        if let stored = defaults.string(forKey: key), !stored.isEmpty {
            installationIdentifier = stored
        } else {
            installationIdentifier = UUID().uuidString.lowercased()
            defaults.set(installationIdentifier, forKey: key)
        }

        self.init(
            configuration: configuration,
            installationIdentifier: installationIdentifier,
            sendRequest: { request in
                session.dataTask(with: request).resume()
            }
        )
    }

    init(
        configuration: Configuration,
        installationIdentifier: String,
        sendRequest: @escaping @Sendable (URLRequest) -> Void
    ) {
        self.configuration = configuration
        installationIDHash = Self.hash(
            "\(configuration.projectID)|installation|\(installationIdentifier)"
        )
        self.sendRequest = sendRequest
    }

    public func track(_ event: AnalyticsEvent) {
        lock.lock()
        guard collectionEnabled else {
            lock.unlock()
            return
        }
        let identity = userIDHash
        let properties = userProperties
        lock.unlock()

        let safeEventProperties = event.properties.compactMapValues { value -> Any? in
            value.jsonValue
        }.filter { !Self.blockedPropertyNames.contains($0.key) }

        var debugIdentity: [String: Any] = [
            "installation_id_hash": installationIDHash,
        ]
        if let identity { debugIdentity["user_id_hash"] = identity }
        if !properties.isEmpty { debugIdentity["user_properties"] = properties }

        let payload: [String: Any] = [
            "protocol_version": 1,
            "kind": "event",
            "debug_identity": debugIdentity,
            "event": [
                "name": event.name,
                "properties": safeEventProperties,
            ],
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let data = try? JSONSerialization.data(withJSONObject: payload) else {
            return
        }

        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.httpBody = data
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.token, forHTTPHeaderField: "X-Analytics-Debug-Token")
        request.timeoutInterval = 2
        sendRequest(request)
    }

    public func identify(userID: String?) {
        lock.lock()
        userIDHash = userID.map {
            Self.hash("\(configuration.projectID)|user|\($0)")
        }
        lock.unlock()
    }

    public func setUserProperty(_ value: String?, name: String) {
        guard configuration.allowedUserPropertyNames.contains(name),
              !Self.blockedPropertyNames.contains(name) else {
            return
        }
        lock.lock()
        userProperties[name] = value
        lock.unlock()
    }

    public func setCollectionEnabled(_ enabled: Bool) {
        lock.lock()
        collectionEnabled = enabled
        lock.unlock()
    }

    public func reset() {
        lock.lock()
        userIDHash = nil
        userProperties.removeAll()
        lock.unlock()
    }

    private static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

private extension AnalyticsValue {
    var jsonValue: Any {
        switch self {
        case .string(let value): return value
        case .integer(let value): return value
        case .double(let value): return value
        case .boolean(let value): return value
        }
    }
}
