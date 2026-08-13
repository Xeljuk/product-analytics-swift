import CryptoKit
import Foundation
import ProductAnalyticsCore

/// Production transport for the Product Intelligence collector.
///
/// The provider pseudonymizes identity before it leaves the device, writes a
/// bounded disk queue before delivery, retries transient failures and removes
/// a record only after the collector acknowledges it with a 2xx response.
public final class ProductAnalyticsHTTPProvider: AnalyticsProvider, @unchecked Sendable {
    public struct Configuration: Sendable {
        public let endpoint: URL
        public let projectID: String
        public let apiKey: String
        public let signingSecret: String?
        public let allowedUserPropertyNames: Set<String>
        public let maximumQueuedEvents: Int
        public let requestTimeout: TimeInterval
        public let queueDirectory: URL?

        public init(
            endpoint: URL,
            projectID: String,
            apiKey: String,
            signingSecret: String? = nil,
            allowedUserPropertyNames: Set<String> = [],
            maximumQueuedEvents: Int = 500,
            requestTimeout: TimeInterval = 10,
            queueDirectory: URL? = nil
        ) {
            self.endpoint = endpoint
            self.projectID = projectID
            self.apiKey = apiKey
            self.signingSecret = signingSecret
            self.allowedUserPropertyNames = allowedUserPropertyNames
            self.maximumQueuedEvents = max(10, maximumQueuedEvents)
            self.requestTimeout = max(2, requestTimeout)
            self.queueDirectory = queueDirectory
        }
    }

    public enum DeliveryResult: Equatable, Sendable {
        case delivered(eventID: String)
        case retrying(eventID: String, statusCode: Int?)
        case rejected(eventID: String, statusCode: Int)
    }

    public typealias DeliveryHandler = @Sendable (DeliveryResult) -> Void

    private struct QueueRecord: Codable, Equatable {
        let eventID: String
        let body: Data
        let createdAtMilliseconds: Int64
        var attempts: Int
    }

    private static let blockedPropertyNames: Set<String> = [
        "address", "auth_token", "date_of_birth", "device_id", "email",
        "first_name", "full_name", "idfa", "last_name", "message",
        "password", "phone", "prompt", "query", "search_query", "token",
    ]

    private let configuration: Configuration
    private let installationIDHash: String
    private let queueURL: URL
    private let sendRequest: @Sendable (
        URLRequest,
        @escaping @Sendable (Result<Int, Error>) -> Void
    ) -> Void
    private let deliveryHandler: DeliveryHandler?
    private let stateLock = NSLock()
    private let deliveryQueue = DispatchQueue(label: "product.analytics.transport.delivery")
    private var collectionEnabled = true
    private var userIDHash: String?
    private var userProperties: [String: String] = [:]
    private var records: [QueueRecord] = []
    private var isSending = false

    public convenience init(
        configuration: Configuration,
        defaults: UserDefaults = .standard,
        session: URLSession = .shared,
        deliveryHandler: DeliveryHandler? = nil
    ) {
        let installationKey = "product_analytics_installation_id_\(configuration.projectID)"
        let installationIdentifier: String
        if let stored = defaults.string(forKey: installationKey), !stored.isEmpty {
            installationIdentifier = stored
        } else {
            installationIdentifier = UUID().uuidString.lowercased()
            defaults.set(installationIdentifier, forKey: installationKey)
        }

        self.init(
            configuration: configuration,
            installationIdentifier: installationIdentifier,
            deliveryHandler: deliveryHandler,
            sendRequest: { request, completion in
                session.dataTask(with: request) { _, response, error in
                    if let error {
                        completion(.failure(error))
                        return
                    }
                    completion(.success((response as? HTTPURLResponse)?.statusCode ?? 0))
                }.resume()
            }
        )
    }

    init(
        configuration: Configuration,
        installationIdentifier: String,
        deliveryHandler: DeliveryHandler? = nil,
        sendRequest: @escaping @Sendable (
            URLRequest,
            @escaping @Sendable (Result<Int, Error>) -> Void
        ) -> Void
    ) {
        self.configuration = configuration
        self.deliveryHandler = deliveryHandler
        self.sendRequest = sendRequest
        installationIDHash = Self.hash(
            "\(configuration.projectID)|installation|\(installationIdentifier)"
        )
        let directory = configuration.queueDirectory ?? Self.defaultQueueDirectory()
        queueURL = directory.appendingPathComponent(
            "queue-\(Self.hash(configuration.projectID).prefix(16)).json"
        )
        records = Self.readQueue(at: queueURL)
        deliveryQueue.async { [weak self] in self?.drain() }
    }

    public func track(_ event: AnalyticsEvent) {
        stateLock.lock()
        guard collectionEnabled else {
            stateLock.unlock()
            return
        }
        let identity = userIDHash
        let properties = userProperties
        stateLock.unlock()

        let safeProperties = event.properties.compactMapValues(\.jsonValue)
            .filter { !Self.blockedPropertyNames.contains($0.key) }
        let eventID: String
        if case .string(let value) = event.properties["event_id"], !value.isEmpty {
            eventID = value
        } else {
            eventID = UUID().uuidString.lowercased()
        }
        var identityPayload: [String: Any] = [
            "installation_id_hash": installationIDHash,
        ]
        if let identity { identityPayload["user_id_hash"] = identity }
        if !properties.isEmpty { identityPayload["user_properties"] = properties }
        let payload: [String: Any] = [
            "protocol_version": 2,
            "kind": "event",
            "identity": identityPayload,
            "event": [
                "name": event.name,
                "properties": safeProperties,
            ],
        ]
        guard JSONSerialization.isValidJSONObject(payload),
              let body = try? JSONSerialization.data(
                withJSONObject: payload,
                options: [.sortedKeys]
              ) else { return }

        let record = QueueRecord(
            eventID: eventID,
            body: body,
            createdAtMilliseconds: Int64(Date().timeIntervalSince1970 * 1_000),
            attempts: 0
        )
        deliveryQueue.async { [weak self] in
            guard let self else { return }
            self.records.removeAll { $0.eventID == eventID }
            self.records.append(record)
            if self.records.count > self.configuration.maximumQueuedEvents {
                self.records.removeFirst(
                    self.records.count - self.configuration.maximumQueuedEvents
                )
            }
            self.persistQueue()
            self.drain()
        }
    }

    public func identify(userID: String?) {
        stateLock.lock()
        userIDHash = userID.map {
            Self.hash("\(configuration.projectID)|user|\($0)")
        }
        stateLock.unlock()
    }

    public func setUserProperty(_ value: String?, name: String) {
        guard configuration.allowedUserPropertyNames.contains(name),
              !Self.blockedPropertyNames.contains(name) else { return }
        stateLock.lock()
        if let value {
            userProperties[name] = value
        } else {
            userProperties.removeValue(forKey: name)
        }
        stateLock.unlock()
    }

    public func setCollectionEnabled(_ enabled: Bool) {
        stateLock.lock()
        collectionEnabled = enabled
        if !enabled {
            userIDHash = nil
            userProperties.removeAll()
        }
        stateLock.unlock()
        if !enabled {
            deliveryQueue.async { [weak self] in
                self?.records.removeAll()
                self?.persistQueue()
            }
        }
    }

    public func reset() {
        stateLock.lock()
        userIDHash = nil
        userProperties.removeAll()
        stateLock.unlock()
    }

    /// Retry pending delivery immediately after foreground/network regain.
    public func flush() {
        deliveryQueue.async { [weak self] in self?.drain() }
    }

    public func pendingEventCount() -> Int {
        deliveryQueue.sync { records.count }
    }

    private func drain() {
        guard !isSending, let record = records.first else { return }
        isSending = true
        sendRequest(request(for: record)) { [weak self] result in
            self?.deliveryQueue.async {
                self?.complete(record: record, result: result)
            }
        }
    }

    private func complete(record: QueueRecord, result: Result<Int, Error>) {
        isSending = false
        guard let index = records.firstIndex(where: { $0.eventID == record.eventID }) else {
            drain()
            return
        }
        switch result {
        case .success(let status) where (200...299).contains(status):
            records.remove(at: index)
            persistQueue()
            deliveryHandler?(.delivered(eventID: record.eventID))
            drain()
        case .success(let status) where (400...499).contains(status)
            && ![408, 425, 429].contains(status):
            records.remove(at: index)
            persistQueue()
            deliveryHandler?(.rejected(eventID: record.eventID, statusCode: status))
            drain()
        case .success(let status):
            scheduleRetry(index: index, statusCode: status)
        case .failure:
            scheduleRetry(index: index, statusCode: nil)
        }
    }

    private func scheduleRetry(index: Int, statusCode: Int?) {
        records[index].attempts += 1
        let record = records[index]
        persistQueue()
        deliveryHandler?(.retrying(eventID: record.eventID, statusCode: statusCode))
        let delay = min(60.0, pow(2.0, Double(min(6, record.attempts))))
        deliveryQueue.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.drain()
        }
    }

    private func request(for record: QueueRecord) -> URLRequest {
        var request = URLRequest(url: configuration.endpoint)
        request.httpMethod = "POST"
        request.httpBody = record.body
        request.timeoutInterval = configuration.requestTimeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(configuration.apiKey, forHTTPHeaderField: "X-Product-Analytics-Key")
        request.setValue(record.eventID, forHTTPHeaderField: "X-Product-Analytics-Event-ID")
        if let secret = configuration.signingSecret, !secret.isEmpty {
            let timestamp = String(Int(Date().timeIntervalSince1970))
            request.setValue(timestamp, forHTTPHeaderField: "X-Product-Analytics-Timestamp")
            request.setValue(
                Self.signature(timestamp: timestamp, body: record.body, secret: secret),
                forHTTPHeaderField: "X-Product-Analytics-Signature"
            )
        }
        return request
    }

    private func persistQueue() {
        do {
            try FileManager.default.createDirectory(
                at: queueURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(records).write(to: queueURL, options: .atomic)
        } catch {
            // Analytics transport must never block or crash the product flow.
        }
    }

    private static func readQueue(at url: URL) -> [QueueRecord] {
        guard let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([QueueRecord].self, from: data)
        else { return [] }
        return records
    }

    private static func defaultQueueDirectory() -> URL {
        let root = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return root.appendingPathComponent("ProductAnalyticsTransport", isDirectory: true)
    }

    private static func signature(timestamp: String, body: Data, secret: String) -> String {
        var message = Data("\(timestamp).".utf8)
        message.append(body)
        let key = SymmetricKey(data: Data(secret.utf8))
        return HMAC<SHA256>.authenticationCode(for: message, using: key)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func hash(_ value: String) -> String {
        SHA256.hash(data: Data(value.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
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
