import Foundation

public enum AnalyticsValue: Equatable, Sendable {
    case string(String)
    case integer(Int)
    case double(Double)
    case boolean(Bool)

    public var kind: AnalyticsValueKind {
        switch self {
        case .string: return .string
        case .integer: return .integer
        case .double: return .double
        case .boolean: return .boolean
        }
    }
}

public enum AnalyticsValueKind: String, Equatable, Sendable {
    case string
    case integer
    case double
    case boolean
}

public struct AnalyticsEvent: Equatable, Sendable {
    public let name: String
    public let properties: [String: AnalyticsValue]

    public init(name: String, properties: [String: AnalyticsValue] = [:]) {
        self.name = name
        self.properties = properties
    }
}

/// Privacy-safe layout metadata used to match an event with the correct
/// versioned screen reference. Values are coarse integers; no screenshot or
/// raw touch coordinate is collected.
public struct AnalyticsViewportContext: Equatable, Sendable {
    public let width: Int
    public let height: Int
    public let safeAreaTop: Int
    public let safeAreaBottom: Int
    public let deviceClass: String
    public let orientation: String

    public init(
        width: Int,
        height: Int,
        safeAreaTop: Int = 0,
        safeAreaBottom: Int = 0,
        deviceClass: String = "phone",
        orientation: String
    ) {
        self.width = max(1, width)
        self.height = max(1, height)
        self.safeAreaTop = max(0, safeAreaTop)
        self.safeAreaBottom = max(0, safeAreaBottom)
        self.deviceClass = deviceClass
        self.orientation = orientation
    }
}

public struct AnalyticsContext: Equatable, Sendable {
    public let screenID: String?
    public let screenViewID: String?
    public let elementID: String?
    public let componentID: String?
    public let screenStateID: String?
    public let layoutRevision: String?
    public let viewport: AnalyticsViewportContext?

    public init(
        screenID: String? = nil,
        screenViewID: String? = nil,
        elementID: String? = nil,
        componentID: String? = nil,
        screenStateID: String? = nil,
        layoutRevision: String? = nil,
        viewport: AnalyticsViewportContext? = nil
    ) {
        self.screenID = screenID
        self.screenViewID = screenViewID
        self.elementID = elementID
        self.componentID = componentID
        self.screenStateID = screenStateID
        self.layoutRevision = layoutRevision
        self.viewport = viewport
    }
}

public struct AnalyticsEventDefinition: Equatable, Sendable {
    public let required: [String: AnalyticsValueKind]
    public let optional: [String: AnalyticsValueKind]
    public let allowedStringValues: [String: Set<String>]
    public let nonEmptyStringProperties: Set<String>
    public let integerRanges: [String: ClosedRange<Int>]
    public let doubleRanges: [String: ClosedRange<Double>]
    public let allowsAdditionalProperties: Bool

    public init(
        required: [String: AnalyticsValueKind] = [:],
        optional: [String: AnalyticsValueKind] = [:],
        allowedStringValues: [String: Set<String>] = [:],
        nonEmptyStringProperties: Set<String> = [],
        integerRanges: [String: ClosedRange<Int>] = [:],
        doubleRanges: [String: ClosedRange<Double>] = [:],
        allowsAdditionalProperties: Bool = false
    ) {
        self.required = required
        self.optional = optional
        self.allowedStringValues = allowedStringValues
        self.nonEmptyStringProperties = nonEmptyStringProperties
        self.integerRanges = integerRanges
        self.doubleRanges = doubleRanges
        self.allowsAdditionalProperties = allowsAdditionalProperties
    }
}

public struct AnalyticsPrivacyPolicy: Equatable, Sendable {
    public static let `default` = AnalyticsPrivacyPolicy()

    public let blockedPropertyNames: Set<String>

    public init(blockedPropertyNames: Set<String> = [
        "address",
        "auth_token",
        "date_of_birth",
        "device_id",
        "email",
        "first_name",
        "full_name",
        "idfa",
        "last_name",
        "message",
        "password",
        "phone",
        "prompt",
        "query",
        "search_query",
        "token",
    ]) {
        self.blockedPropertyNames = blockedPropertyNames
    }

    public func violation(for propertyName: String) -> AnalyticsValidationError? {
        guard blockedPropertyNames.contains(propertyName) else { return nil }
        return AnalyticsValidationError(
            "\(propertyName) may contain personal or free-form data and is blocked by the SDK"
        )
    }
}

public struct AnalyticsValidationError: Error, Equatable, CustomStringConvertible, Sendable {
    public let description: String

    public init(_ description: String) {
        self.description = description
    }
}

public struct AnalyticsEventCatalog: Sendable {
    public static let defaultReservedPropertyNames: Set<String> = [
        "analytics_schema_version",
        "event_version",
        "event_id",
        "occurred_at_ms",
        "sent_at_ms",
        "project_id",
        "environment",
        "app_version",
        "build_number",
        "session_id",
        "session_sequence",
        "screen_id",
        "screen_view_id",
        "element_id",
        "screen_state_id",
        "layout_revision",
        "traffic_type",
        "viewport_width",
        "viewport_height",
        "safe_area_top",
        "safe_area_bottom",
        "device_class",
    ]

    private let definitions: [String: AnalyticsEventDefinition]
    private let reservedPropertyNames: Set<String>
    private let maximumCustomPropertyCount: Int
    private let maximumStringLength: Int
    private let privacyPolicy: AnalyticsPrivacyPolicy

    public init(
        definitions: [String: AnalyticsEventDefinition],
        reservedPropertyNames: Set<String> = Self.defaultReservedPropertyNames,
        maximumCustomPropertyCount: Int = 10,
        maximumStringLength: Int = 100,
        privacyPolicy: AnalyticsPrivacyPolicy = .default
    ) {
        self.definitions = definitions
        self.reservedPropertyNames = reservedPropertyNames
        self.maximumCustomPropertyCount = maximumCustomPropertyCount
        self.maximumStringLength = maximumStringLength
        self.privacyPolicy = privacyPolicy
    }

    public var eventNames: [String] {
        definitions.keys.sorted()
    }

    public func definition(for eventName: String) -> AnalyticsEventDefinition? {
        definitions[eventName]
    }

    public func validationError(for event: AnalyticsEvent) -> AnalyticsValidationError? {
        guard Self.isValidName(event.name), let definition = definitions[event.name] else {
            return AnalyticsValidationError("Unknown or invalid event name: \(event.name)")
        }
        guard event.properties.count <= maximumCustomPropertyCount else {
            return AnalyticsValidationError(
                "\(event.name) can contain at most \(maximumCustomPropertyCount) custom properties"
            )
        }

        let allowed = definition.required.merging(definition.optional) { required, _ in required }
        for (name, expectedKind) in definition.required {
            guard let value = event.properties[name] else {
                return AnalyticsValidationError("\(event.name).\(name) is required")
            }
            guard value.kind == expectedKind else {
                return AnalyticsValidationError(
                    "\(event.name).\(name) must be \(expectedKind.rawValue)"
                )
            }
        }

        for (name, value) in event.properties {
            guard Self.isValidName(name) else {
                return AnalyticsValidationError("\(event.name) contains invalid property: \(name)")
            }
            guard !reservedPropertyNames.contains(name) else {
                return AnalyticsValidationError("\(event.name).\(name) is reserved by the SDK")
            }
            if let privacyError = privacyPolicy.violation(for: name) {
                return AnalyticsValidationError("\(event.name).\(privacyError.description)")
            }
            if let expectedKind = allowed[name] {
                guard value.kind == expectedKind else {
                    return AnalyticsValidationError(
                        "\(event.name).\(name) must be \(expectedKind.rawValue)"
                    )
                }
            } else if !definition.allowsAdditionalProperties {
                return AnalyticsValidationError("\(event.name).\(name) is not in the event contract")
            }

            if case .string(let string) = value, string.count > maximumStringLength {
                return AnalyticsValidationError(
                    "\(event.name).\(name) exceeds \(maximumStringLength) characters"
                )
            }
            if case .string(let string) = value,
               definition.nonEmptyStringProperties.contains(name),
               string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return AnalyticsValidationError(
                    "\(event.name).\(name) must not be empty"
                )
            }
            if case .string(let string) = value,
               let allowedValues = definition.allowedStringValues[name],
               !allowedValues.contains(string) {
                return AnalyticsValidationError(
                    "\(event.name).\(name) must be one of: \(allowedValues.sorted().joined(separator: ", "))"
                )
            }
            if case .integer(let integer) = value,
               let allowedRange = definition.integerRanges[name],
               !allowedRange.contains(integer) {
                return AnalyticsValidationError(
                    "\(event.name).\(name) must be in \(allowedRange.lowerBound)...\(allowedRange.upperBound)"
                )
            }
            if case .double(let double) = value,
               let allowedRange = definition.doubleRanges[name],
               !allowedRange.contains(double) {
                return AnalyticsValidationError(
                    "\(event.name).\(name) must be in \(allowedRange.lowerBound)...\(allowedRange.upperBound)"
                )
            }
        }
        return nil
    }

    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first,
              name.count <= 40,
              first.value >= 97,
              first.value <= 122 else {
            return false
        }
        return name.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 97 && scalar.value <= 122)
                || (scalar.value >= 48 && scalar.value <= 57)
                || scalar.value == 95
        }
    }
}

public struct AnalyticsSDKConfiguration: Equatable, Sendable {
    public let projectID: String
    public let environment: String
    public let appVersion: String
    public let buildNumber: String
    public let schemaVersion: Int
    public let trafficType: String

    public init(
        projectID: String,
        environment: String,
        appVersion: String,
        buildNumber: String,
        schemaVersion: Int = 1,
        trafficType: String? = nil
    ) {
        self.projectID = projectID
        self.environment = environment
        self.appVersion = appVersion
        self.buildNumber = buildNumber
        self.schemaVersion = schemaVersion
        self.trafficType = trafficType
            ?? (environment == "production" ? "production" : "internal")
    }
}

public struct AnalyticsSDKSettings: Equatable, Sendable {
    public let isEnabled: Bool

    public init(isEnabled: Bool) {
        self.isEnabled = isEnabled
    }
}

/// Ekran görüntüsü veya ham koordinat saklamadan tap konumunu sabit bir gride
/// böler. Grid sınırı çok ince, yeniden kimliklendirmeye açık koordinat üretimini
/// engeller; örnekleme oranı event hacmini uzaktan yönetmek içindir.
public struct AnalyticsHeatmapConfiguration: Equatable, Sendable {
    public static let disabled = AnalyticsHeatmapConfiguration(isEnabled: false)
    public static let standard = AnalyticsHeatmapConfiguration(isEnabled: true)

    public let isEnabled: Bool
    public let columns: Int
    public let rows: Int
    public let sampleRate: Double

    public init(
        isEnabled: Bool,
        columns: Int = 24,
        rows: Int = 40,
        sampleRate: Double = 1
    ) {
        self.isEnabled = isEnabled
        self.columns = min(40, max(4, columns))
        self.rows = min(40, max(4, rows))
        self.sampleRate = min(1, max(0, sampleRate))
    }

    public func shouldRecord(randomUnitInterval: Double) -> Bool {
        isEnabled
            && sampleRate > 0
            && min(1, max(0, randomUnitInterval)) < sampleRate
    }
}

public struct AnalyticsHeatmapCell: Equatable, Sendable {
    public let xIndex: Int
    public let yIndex: Int
    public let columns: Int
    public let rows: Int
    public let orientation: String

    public init?(
        xIndex: Int,
        yIndex: Int,
        columns: Int,
        rows: Int,
        orientation: String
    ) {
        guard (4...40).contains(columns),
              (4...40).contains(rows),
              (0..<columns).contains(xIndex),
              (0..<rows).contains(yIndex),
              ["portrait", "landscape"].contains(orientation) else {
            return nil
        }
        self.xIndex = xIndex
        self.yIndex = yIndex
        self.columns = columns
        self.rows = rows
        self.orientation = orientation
    }
}

/// Reklam sağlayıcılarından gelen kimlikleri tek, projeler arası sözleşmede
/// normalize eder. Reklam metni, URL, click ID veya cihaz reklam kimliği içermez.
public struct AnalyticsAttribution: Equatable, Sendable {
    public let provider: String
    public let isAttributed: Bool
    public let campaignID: String?
    public let adGroupID: String?
    public let keywordID: String?
    public let adID: String?
    public let creativeID: String?
    public let conversionType: String?
    public let claimType: String?
    public let country: String?
    public let touchpointID: String?
    public let linkID: String?
    public let attributionType: String?
    public let isReattribution: Bool

    public init(
        provider: String,
        isAttributed: Bool,
        campaignID: String? = nil,
        adGroupID: String? = nil,
        keywordID: String? = nil,
        adID: String? = nil,
        creativeID: String? = nil,
        conversionType: String? = nil,
        claimType: String? = nil,
        country: String? = nil,
        touchpointID: String? = nil,
        linkID: String? = nil,
        attributionType: String? = nil,
        isReattribution: Bool = false
    ) {
        self.provider = provider
        self.isAttributed = isAttributed
        self.campaignID = campaignID
        self.adGroupID = adGroupID
        self.keywordID = keywordID
        self.adID = adID
        self.creativeID = creativeID
        self.conversionType = conversionType
        self.claimType = claimType
        self.country = country
        self.touchpointID = touchpointID
        self.linkID = linkID
        self.attributionType = attributionType
        self.isReattribution = isReattribution
    }
}

public enum AnalyticsStandardEvent {
    public static let heatmapTappedName = "heatmap_tapped"
    public static let attributionResolvedName = "acquisition_attribution_resolved"
    public static let sessionIntentSetName = "session_intent_set"

    public static let heatmapTappedDefinition = AnalyticsEventDefinition(
        required: [
            "x_cell": .integer,
            "y_cell": .integer,
            "grid_columns": .integer,
            "grid_rows": .integer,
            "orientation": .string,
            "sample_rate": .double,
        ],
        allowedStringValues: ["orientation": ["portrait", "landscape"]],
        integerRanges: [
            "x_cell": 0...39,
            "y_cell": 0...39,
            "grid_columns": 4...40,
            "grid_rows": 4...40,
        ],
        doubleRanges: ["sample_rate": 0.000_001...1]
    )

    public static let attributionResolvedDefinition = AnalyticsEventDefinition(
        required: [
            "provider": .string,
            "attribution": .boolean,
        ],
        optional: [
            "campaign_id": .string,
            "adgroup_id": .string,
            "keyword_id": .string,
            "ad_id": .string,
            "creative_id": .string,
            "conversion_type": .string,
            "claim_type": .string,
            "country": .string,
            "touchpoint_id": .string,
            "link_id": .string,
            "attribution_type": .string,
            "is_reattribution": .boolean,
        ],
        allowedStringValues: [
            "attribution_type": [
                "deterministic", "skan", "adservices", "self_attributing_network",
            ],
        ],
        nonEmptyStringProperties: ["provider", "touchpoint_id", "link_id"]
    )

    public static let sessionIntentSetDefinition = AnalyticsEventDefinition(
        required: [
            "intent": .string,
            "intent_source": .string,
            "confidence": .double,
        ],
        optional: [
            "evidence_count": .integer,
            "entry_context": .string,
        ],
        allowedStringValues: [
            "intent_source": [
                "explicit", "onboarding", "acquisition", "entry", "behavior", "derived",
            ],
        ],
        nonEmptyStringProperties: ["intent", "intent_source"],
        integerRanges: ["evidence_count": 1...20],
        doubleRanges: ["confidence": 0...1]
    )

    public static func heatmapTapped(
        cell: AnalyticsHeatmapCell,
        sampleRate: Double
    ) -> AnalyticsEvent {
        AnalyticsEvent(
            name: heatmapTappedName,
            properties: [
                "x_cell": .integer(cell.xIndex),
                "y_cell": .integer(cell.yIndex),
                "grid_columns": .integer(cell.columns),
                "grid_rows": .integer(cell.rows),
                "orientation": .string(cell.orientation),
                "sample_rate": .double(min(1, max(0, sampleRate))),
            ]
        )
    }

    public static func attributionResolved(_ attribution: AnalyticsAttribution) -> AnalyticsEvent {
        var properties: [String: AnalyticsValue] = [
            "provider": .string(attribution.provider),
            "attribution": .boolean(attribution.isAttributed),
        ]
        if let value = attribution.campaignID { properties["campaign_id"] = .string(value) }
        if let value = attribution.adGroupID { properties["adgroup_id"] = .string(value) }
        if let value = attribution.keywordID { properties["keyword_id"] = .string(value) }
        if let value = attribution.adID { properties["ad_id"] = .string(value) }
        if let value = attribution.creativeID { properties["creative_id"] = .string(value) }
        if let value = attribution.conversionType {
            properties["conversion_type"] = .string(value)
        }
        if let value = attribution.claimType { properties["claim_type"] = .string(value) }
        if let value = attribution.country { properties["country"] = .string(value) }
        if let value = attribution.touchpointID { properties["touchpoint_id"] = .string(value) }
        if let value = attribution.linkID { properties["link_id"] = .string(value) }
        if let value = attribution.attributionType {
            properties["attribution_type"] = .string(value)
        }
        if attribution.isReattribution {
            properties["is_reattribution"] = .boolean(true)
        }
        return AnalyticsEvent(name: attributionResolvedName, properties: properties)
    }

    public static func sessionIntentSet(
        intent: String,
        source: String,
        confidence: Double,
        evidenceCount: Int = 1,
        entryContext: String? = nil
    ) -> AnalyticsEvent {
        var properties: [String: AnalyticsValue] = [
            "intent": .string(intent),
            "intent_source": .string(source),
            "confidence": .double(min(1, max(0, confidence))),
            "evidence_count": .integer(min(20, max(1, evidenceCount))),
        ]
        if let entryContext { properties["entry_context"] = .string(entryContext) }
        return AnalyticsEvent(name: sessionIntentSetName, properties: properties)
    }
}

public protocol AnalyticsSDKSettingsProviding: Sendable {
    func fetchSettings() async throws -> AnalyticsSDKSettings
}

/// Session replay bu SDK'da varsayılan olarak kapalıdır. Bir vendor bağlanırsa
/// yalnız açık consent, pozitif örnekleme ve zorunlu maskeleme ile çalışabilir.
public struct AnalyticsSessionReplayConfiguration: Equatable, Sendable {
    public static let disabled = AnalyticsSessionReplayConfiguration(
        isEnabled: false,
        sampleRate: 0
    )

    public let isEnabled: Bool
    public let sampleRate: Double
    public let masksTextInputs: Bool = true
    public let masksImagesAndVideo: Bool = true

    public init(isEnabled: Bool, sampleRate: Double) {
        self.isEnabled = isEnabled
        self.sampleRate = min(1, max(0, sampleRate))
    }
}

public protocol AnalyticsSessionReplayProviding: AnyObject, Sendable {
    func start(configuration: AnalyticsSessionReplayConfiguration)
    func stop()
}

public final class AnalyticsSessionReplayCoordinator: @unchecked Sendable {
    private let provider: any AnalyticsSessionReplayProviding
    private let lock = NSLock()
    private var isRunning = false

    public init(provider: any AnalyticsSessionReplayProviding) {
        self.provider = provider
    }

    public func apply(
        _ configuration: AnalyticsSessionReplayConfiguration,
        hasCollectionConsent: Bool
    ) {
        let shouldRun = configuration.isEnabled
            && configuration.sampleRate > 0
            && hasCollectionConsent

        lock.lock()
        guard shouldRun != isRunning else {
            lock.unlock()
            return
        }
        isRunning = shouldRun
        lock.unlock()

        if shouldRun {
            provider.start(configuration: configuration)
        } else {
            provider.stop()
        }
    }
}

public struct AnalyticsExperimentAssignment: Equatable, Sendable {
    public let experimentID: String
    public let variantID: String

    public init(experimentID: String, variantID: String) {
        self.experimentID = experimentID
        self.variantID = variantID
    }
}

public enum AnalyticsDropReason: Equatable, Sendable {
    case consentDisabled
    case sdkDisabled
    case duplicate
}

public enum AnalyticsTrackResult: Equatable, Sendable {
    /// Provider çağrısının tamamlandığını belirtir; backend teslim onayı değildir.
    case dispatched(event: AnalyticsEvent, providerCount: Int)
    case dropped(reason: AnalyticsDropReason)
    case validationFailed(AnalyticsValidationError)
}

public typealias AnalyticsDiagnosticsHandler = @Sendable (AnalyticsTrackResult) -> Void

public protocol AnalyticsProvider: AnyObject, Sendable {
    func track(_ event: AnalyticsEvent)
    func identify(userID: String?)
    func setUserProperty(_ value: String?, name: String)
    func setCollectionEnabled(_ enabled: Bool)
    func reset()
}

public extension AnalyticsProvider {
    func identify(userID: String?) {}
    func setUserProperty(_ value: String?, name: String) {}
    func setCollectionEnabled(_ enabled: Bool) {}
    func reset() {}
}

public protocol AnalyticsClock: Sendable {
    func now() -> Date
}

public struct SystemAnalyticsClock: AnalyticsClock {
    public init() {}
    public func now() -> Date { Date() }
}

public protocol AnalyticsIDGenerating: Sendable {
    func eventID(at date: Date) -> String
    func sessionID(at date: Date) -> String
}

public protocol AnalyticsDeduplicationStoring: Sendable {
    func registerIfNew(scope: String, identifier: String) -> Bool
}

public final class UserDefaultsAnalyticsDeduplicationStore:
    AnalyticsDeduplicationStoring,
    @unchecked Sendable
{
    private let defaults: UserDefaults
    private let key: String
    private let capacity: Int
    private let lock = NSLock()

    public init(
        defaults: UserDefaults = .standard,
        key: String = "product_analytics_deduplication_ids",
        capacity: Int = 200
    ) {
        self.defaults = defaults
        self.key = key
        self.capacity = capacity
    }

    public func registerIfNew(scope: String, identifier: String) -> Bool {
        let scopedIdentifier = "\(scope):\(identifier)"
        lock.lock()
        defer { lock.unlock() }

        var identifiers = defaults.stringArray(forKey: key) ?? []
        guard !identifiers.contains(scopedIdentifier) else { return false }

        identifiers.append(scopedIdentifier)
        if identifiers.count > capacity {
            identifiers.removeFirst(identifiers.count - capacity)
        }
        defaults.set(identifiers, forKey: key)
        return true
    }
}

public struct UUIDv7AnalyticsIDGenerator: AnalyticsIDGenerating {
    public init() {}

    public func eventID(at date: Date) -> String {
        uuidV7(at: date)
    }

    public func sessionID(at date: Date) -> String {
        uuidV7(at: date)
    }

    private func uuidV7(at date: Date) -> String {
        let milliseconds = UInt64(max(0, date.timeIntervalSince1970 * 1_000))
        var bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max) }

        bytes[0] = UInt8((milliseconds >> 40) & 0xff)
        bytes[1] = UInt8((milliseconds >> 32) & 0xff)
        bytes[2] = UInt8((milliseconds >> 24) & 0xff)
        bytes[3] = UInt8((milliseconds >> 16) & 0xff)
        bytes[4] = UInt8((milliseconds >> 8) & 0xff)
        bytes[5] = UInt8(milliseconds & 0xff)
        bytes[6] = (bytes[6] & 0x0f) | 0x70
        bytes[8] = (bytes[8] & 0x3f) | 0x80

        return UUID(uuid: (
            bytes[0], bytes[1], bytes[2], bytes[3],
            bytes[4], bytes[5], bytes[6], bytes[7],
            bytes[8], bytes[9], bytes[10], bytes[11],
            bytes[12], bytes[13], bytes[14], bytes[15]
        )).uuidString.lowercased()
    }
}

public final class ProductAnalyticsClient: @unchecked Sendable {
    private struct State {
        var hasCollectionConsent: Bool
        var isSDKEnabled: Bool
        var sessionID: String
        var sequence = 0

        var canTrack: Bool {
            hasCollectionConsent && isSDKEnabled
        }
    }

    private let providers: [any AnalyticsProvider]
    private let configuration: AnalyticsSDKConfiguration
    private let catalog: AnalyticsEventCatalog
    private let clock: any AnalyticsClock
    private let idGenerator: any AnalyticsIDGenerating
    private let deduplicationStore: (any AnalyticsDeduplicationStoring)?
    private let diagnosticsHandler: AnalyticsDiagnosticsHandler?
    private let lock = NSLock()
    private var state: State

    public init(
        providers: [any AnalyticsProvider],
        configuration: AnalyticsSDKConfiguration,
        catalog: AnalyticsEventCatalog,
        hasCollectionConsent: Bool = true,
        isSDKEnabled: Bool = true,
        clock: any AnalyticsClock = SystemAnalyticsClock(),
        idGenerator: any AnalyticsIDGenerating = UUIDv7AnalyticsIDGenerator(),
        deduplicationStore: (any AnalyticsDeduplicationStoring)? = nil,
        diagnosticsHandler: AnalyticsDiagnosticsHandler? = nil
    ) {
        self.providers = providers
        self.configuration = configuration
        self.catalog = catalog
        self.clock = clock
        self.idGenerator = idGenerator
        self.deduplicationStore = deduplicationStore
        self.diagnosticsHandler = diagnosticsHandler
        state = State(
            hasCollectionConsent: hasCollectionConsent,
            isSDKEnabled: isSDKEnabled,
            sessionID: idGenerator.sessionID(at: clock.now())
        )
        providers.forEach { $0.setCollectionEnabled(hasCollectionConsent) }
    }

    @discardableResult
    public func track(
        _ event: AnalyticsEvent,
        context: AnalyticsContext? = nil,
        deduplicationKey: String? = nil
    ) -> AnalyticsValidationError? {
        switch trackResult(event, context: context, deduplicationKey: deduplicationKey) {
        case .validationFailed(let error): return error
        case .dispatched, .dropped: return nil
        }
    }

    @discardableResult
    public func trackResult(
        _ event: AnalyticsEvent,
        context: AnalyticsContext? = nil,
        deduplicationKey: String? = nil
    ) -> AnalyticsTrackResult {
        if let error = catalog.validationError(for: event) {
            let result = AnalyticsTrackResult.validationFailed(error)
            diagnosticsHandler?(result)
            return result
        }

        let now = clock.now()
        lock.lock()
        guard state.hasCollectionConsent else {
            lock.unlock()
            let result = AnalyticsTrackResult.dropped(reason: .consentDisabled)
            diagnosticsHandler?(result)
            return result
        }
        guard state.isSDKEnabled else {
            lock.unlock()
            let result = AnalyticsTrackResult.dropped(reason: .sdkDisabled)
            diagnosticsHandler?(result)
            return result
        }
        if let deduplicationKey,
           let deduplicationStore,
           !deduplicationStore.registerIfNew(
               scope: event.name,
               identifier: deduplicationKey
            ) {
            lock.unlock()
            let result = AnalyticsTrackResult.dropped(reason: .duplicate)
            diagnosticsHandler?(result)
            return result
        }
        state.sequence += 1
        let sequence = state.sequence
        let sessionID = state.sessionID
        lock.unlock()

        var core: [String: AnalyticsValue] = [
            "analytics_schema_version": .integer(configuration.schemaVersion),
            "event_version": .integer(1),
            "event_id": .string(idGenerator.eventID(at: now)),
            "occurred_at_ms": .integer(Int(now.timeIntervalSince1970 * 1_000)),
            "sent_at_ms": .integer(Int(now.timeIntervalSince1970 * 1_000)),
            "project_id": .string(configuration.projectID),
            "environment": .string(configuration.environment),
            "app_version": .string(configuration.appVersion),
            "build_number": .string(configuration.buildNumber),
            "session_id": .string(sessionID),
            "session_sequence": .integer(sequence),
            "traffic_type": .string(configuration.trafficType),
        ]
        if let screenID = context?.screenID { core["screen_id"] = .string(screenID) }
        if let screenViewID = context?.screenViewID {
            core["screen_view_id"] = .string(screenViewID)
        }
        if let elementID = context?.elementID { core["element_id"] = .string(elementID) }
        if let componentID = context?.componentID { core["component_id"] = .string(componentID) }
        if let stateID = context?.screenStateID { core["screen_state_id"] = .string(stateID) }
        if let revision = context?.layoutRevision { core["layout_revision"] = .string(revision) }
        if let viewport = context?.viewport {
            core["viewport_width"] = .integer(viewport.width)
            core["viewport_height"] = .integer(viewport.height)
            core["safe_area_top"] = .integer(viewport.safeAreaTop)
            core["safe_area_bottom"] = .integer(viewport.safeAreaBottom)
            core["device_class"] = .string(viewport.deviceClass)
            core["orientation"] = .string(viewport.orientation)
        }

        let envelope = AnalyticsEvent(
            name: event.name,
            properties: core.merging(event.properties) { sdkValue, _ in sdkValue }
        )
        providers.forEach { $0.track(envelope) }
        let result = AnalyticsTrackResult.dispatched(
            event: envelope,
            providerCount: providers.count
        )
        diagnosticsHandler?(result)
        return result
    }

    /// Bir deney varyantının görülmesini aynı atama kimliği için yalnız bir kez ölçer.
    @discardableResult
    public func trackExperimentExposure(
        _ assignment: AnalyticsExperimentAssignment,
        eventName: String = "experiment_exposure",
        exposureID: String? = nil,
        context: AnalyticsContext? = nil
    ) -> AnalyticsTrackResult {
        trackResult(
            AnalyticsEvent(
                name: eventName,
                properties: [
                    "experiment_id": .string(assignment.experimentID),
                    "variant_id": .string(assignment.variantID),
                ]
            ),
            context: context,
            deduplicationKey: exposureID
                ?? "\(assignment.experimentID):\(assignment.variantID)"
        )
    }

    /// Standard, anonim grid tap eventi. Context içindeki screen ID ve varsa
    /// semantic element ID SDK zarfına eklenir.
    @discardableResult
    public func trackHeatmapTap(
        cell: AnalyticsHeatmapCell,
        sampleRate: Double,
        context: AnalyticsContext
    ) -> AnalyticsTrackResult {
        trackResult(
            AnalyticsStandardEvent.heatmapTapped(
                cell: cell,
                sampleRate: sampleRate
            ),
            context: context
        )
    }

    /// Apple Ads, Google Ads veya gelecekteki MMP adapter'ları aynı provider
    /// bağımsız acquisition sözleşmesine yazabilir.
    @discardableResult
    public func trackAttributionResolved(
        _ attribution: AnalyticsAttribution
    ) -> AnalyticsTrackResult {
        trackResult(AnalyticsStandardEvent.attributionResolved(attribution))
    }

    /// Records the best-known reason for the current session. Applications may
    /// update it as stronger evidence appears; dashboards keep the highest
    /// confidence observation and expose the evidence source.
    @discardableResult
    public func trackSessionIntent(
        intent: String,
        source: String,
        confidence: Double,
        evidenceCount: Int = 1,
        entryContext: String? = nil,
        context: AnalyticsContext? = nil
    ) -> AnalyticsTrackResult {
        trackResult(
            AnalyticsStandardEvent.sessionIntentSet(
                intent: intent,
                source: source,
                confidence: confidence,
                evidenceCount: evidenceCount,
                entryContext: entryContext
            ),
            context: context
        )
    }

    public func refreshSettings(from provider: any AnalyticsSDKSettingsProviding) async throws {
        let settings = try await provider.fetchSettings()
        setSDKEnabled(settings.isEnabled)
    }

    public func identify(userID: String?) {
        guard canTrack else { return }
        providers.forEach { $0.identify(userID: userID) }
    }

    public func setUserProperty(_ value: String?, name: String) {
        guard canTrack else { return }
        providers.forEach { $0.setUserProperty(value, name: name) }
    }

    public func setCollectionConsent(_ enabled: Bool) {
        let now = clock.now()
        lock.lock()
        guard state.hasCollectionConsent != enabled else {
            lock.unlock()
            return
        }
        state.hasCollectionConsent = enabled
        resetSessionLocked(at: now)
        lock.unlock()

        if !enabled {
            providers.forEach { $0.reset() }
        }
        providers.forEach { $0.setCollectionEnabled(enabled) }
    }

    public func setSDKEnabled(_ enabled: Bool) {
        let now = clock.now()
        lock.lock()
        guard state.isSDKEnabled != enabled else {
            lock.unlock()
            return
        }
        state.isSDKEnabled = enabled
        resetSessionLocked(at: now)
        lock.unlock()
    }

    public func reset() {
        let now = clock.now()
        lock.lock()
        resetSessionLocked(at: now)
        lock.unlock()
        providers.forEach { $0.reset() }
    }

    private var canTrack: Bool {
        lock.lock()
        defer { lock.unlock() }
        return state.canTrack
    }

    private func resetSessionLocked(at date: Date) {
        state.sessionID = idGenerator.sessionID(at: date)
        state.sequence = 0
    }
}
