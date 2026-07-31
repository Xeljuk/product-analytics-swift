import ProductAnalyticsCore

public enum FirebaseAnalyticsParameter: Equatable, Sendable {
    case string(String)
    case integer(Int)
    case double(Double)

    public var foundationValue: Any {
        switch self {
        case .string(let value): return value
        case .integer(let value): return value
        case .double(let value): return value
        }
    }
}

/// Uygulama target'ı FirebaseAnalytics çağrılarını bu dar arayüzle sağlar.
public protocol FirebaseAnalyticsBackend: AnyObject, Sendable {
    func logEvent(_ name: String, parameters: [String: FirebaseAnalyticsParameter])
    func setUserID(_ userID: String?)
    func setUserProperty(_ value: String?, name: String)
    func setCollectionEnabled(_ enabled: Bool)
    func resetUserProperties()
}

public final class ProductAnalyticsFirebaseProvider: AnalyticsProvider, @unchecked Sendable {
    private let backend: any FirebaseAnalyticsBackend

    public init(backend: any FirebaseAnalyticsBackend) {
        self.backend = backend
    }

    public func track(_ event: AnalyticsEvent) {
        backend.logEvent(
            event.name,
            parameters: event.properties.mapValues { value in
                switch value {
                case .string(let value): return .string(value)
                case .integer(let value): return .integer(value)
                case .double(let value): return .double(value)
                case .boolean(let value): return .integer(value ? 1 : 0)
                }
            }
        )
    }

    public func identify(userID: String?) {
        backend.setUserID(userID)
    }

    public func setUserProperty(_ value: String?, name: String) {
        backend.setUserProperty(value, name: name)
    }

    public func setCollectionEnabled(_ enabled: Bool) {
        backend.setCollectionEnabled(enabled)
    }

    public func reset() {
        backend.setUserID(nil)
        backend.resetUserProperties()
    }
}
