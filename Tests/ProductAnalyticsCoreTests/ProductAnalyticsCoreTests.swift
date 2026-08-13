import XCTest
@testable import ProductAnalyticsCore
@testable import ProductAnalyticsDebug
@testable import ProductAnalyticsTransport
import ProductAnalyticsFirebase
import ProductAnalyticsSwiftUI

final class ProductAnalyticsCoreTests: XCTestCase {
    func testEnvelopeContainsStableCrossProjectFields() {
        let provider = RecordingProvider()
        let client = makeClient(provider: provider)

        let error = client.track(
            AnalyticsEvent(
                name: "paywall_shown",
                properties: ["reason": .string("onboarding_complete")]
            ),
            context: AnalyticsContext(
                screenID: "onboarding",
                screenViewID: "screen-view-1",
                elementID: "continue_cta"
            )
        )

        XCTAssertNil(error)
        XCTAssertEqual(provider.events.count, 1)
        XCTAssertEqual(provider.events[0].properties["project_id"], .string("test-project"))
        XCTAssertEqual(provider.events[0].properties["session_id"], .string("session-1"))
        XCTAssertEqual(provider.events[0].properties["session_sequence"], .integer(1))
        XCTAssertEqual(provider.events[0].properties["screen_id"], .string("onboarding"))
        XCTAssertEqual(provider.events[0].properties["traffic_type"], .string("internal"))
        XCTAssertEqual(provider.events[0].properties["reason"], .string("onboarding_complete"))
    }

    func testCatalogRejectsUnknownReservedAndWrongType() {
        let catalog = makeCatalog()

        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(name: "unknown")))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "paywall_shown",
            properties: [
                "reason": .string("test"),
                "session_id": .string("override"),
            ]
        )))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .integer(1)]
        )))
    }

    func testCollectionConsentStopsProviderAndResetsIdentity() {
        let provider = RecordingProvider()
        let client = makeClient(provider: provider)

        client.setCollectionConsent(false)
        client.track(AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .string("test")]
        ))

        XCTAssertEqual(provider.collectionEnabled, [true, false])
        XCTAssertEqual(provider.resetCount, 1)
        XCTAssertTrue(provider.events.isEmpty)
    }

    func testSDKKillSwitchDoesNotDisableProviderCollection() {
        let provider = RecordingProvider()
        let client = makeClient(provider: provider)

        client.setSDKEnabled(false)
        client.track(AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .string("test")]
        ))

        XCTAssertEqual(provider.collectionEnabled, [true])
        XCTAssertTrue(provider.events.isEmpty)
    }

    func testResetCreatesNewSessionAndRestartsSequence() {
        let provider = RecordingProvider()
        let client = makeClient(provider: provider)
        let event = AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .string("test")]
        )

        client.track(event)
        client.reset()
        client.track(event)

        XCTAssertEqual(provider.events[0].properties["session_id"], .string("session-1"))
        XCTAssertEqual(provider.events[1].properties["session_id"], .string("session-2"))
        XCTAssertEqual(provider.events[1].properties["session_sequence"], .integer(1))
    }

    func testDeduplicationKeyForwardsCriticalEventOnlyOnce() {
        let provider = RecordingProvider()
        let client = ProductAnalyticsClient(
            providers: [provider],
            configuration: AnalyticsSDKConfiguration(
                projectID: "test-project",
                environment: "test",
                appVersion: "1.0",
                buildNumber: "1"
            ),
            catalog: makeCatalog(),
            clock: FixedClock(),
            idGenerator: SequencedIDGenerator(),
            deduplicationStore: RecordingDeduplicationStore()
        )
        let event = AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .string("test")]
        )

        client.track(event, deduplicationKey: "transaction-1")
        client.track(event, deduplicationKey: "transaction-1")

        XCTAssertEqual(provider.events.count, 1)
    }

    func testPrivacyPolicyRejectsFreeFormAndPersonalFieldsEvenForOpenContract() {
        let catalog = AnalyticsEventCatalog(definitions: [
            "element_tapped": .init(allowsAdditionalProperties: true),
        ])

        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "element_tapped",
            properties: ["email": .string("person@example.com")]
        )))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "element_tapped",
            properties: ["prompt": .string("private free-form request")]
        )))
        XCTAssertNil(catalog.validationError(for: AnalyticsEvent(
            name: "element_tapped",
            properties: ["message_length": .integer(12)]
        )))
    }

    func testAllowedStringValuesRejectSchemaDrift() {
        let catalog = AnalyticsEventCatalog(definitions: [
            "login_failed": .init(
                required: ["error_category": .string],
                allowedStringValues: ["error_category": ["network", "unknown"]]
            ),
        ])

        XCTAssertNil(catalog.validationError(for: AnalyticsEvent(
            name: "login_failed",
            properties: ["error_category": .string("network")]
        )))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "login_failed",
            properties: ["error_category": .string("wifi broke")]
        )))
    }

    func testNumericRangesRejectOutOfContractValues() {
        let catalog = AnalyticsEventCatalog(definitions: [
            "sampled_event": .init(
                required: ["cell": .integer, "rate": .double],
                integerRanges: ["cell": 0...39],
                doubleRanges: ["rate": 0.01...1]
            ),
        ])

        XCTAssertNil(catalog.validationError(for: AnalyticsEvent(
            name: "sampled_event",
            properties: ["cell": .integer(12), "rate": .double(0.25)]
        )))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "sampled_event",
            properties: ["cell": .integer(40), "rate": .double(0.25)]
        )))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: "sampled_event",
            properties: ["cell": .integer(12), "rate": .double(0)]
        )))
    }

    func testTrackResultDistinguishesDispatchKillSwitchAndValidation() {
        let provider = RecordingProvider()
        let client = makeClient(provider: provider)

        let dispatched = client.trackResult(AnalyticsEvent(
            name: "paywall_shown",
            properties: ["reason": .string("test")]
        ))
        guard case .dispatched(let event, let providerCount) = dispatched else {
            return XCTFail("Expected dispatched result")
        }
        XCTAssertEqual(event.name, "paywall_shown")
        XCTAssertEqual(providerCount, 1)

        client.setSDKEnabled(false)
        XCTAssertEqual(
            client.trackResult(AnalyticsEvent(
                name: "paywall_shown",
                properties: ["reason": .string("test")]
            )),
            .dropped(reason: .sdkDisabled)
        )

        guard case .validationFailed = client.trackResult(AnalyticsEvent(name: "unknown")) else {
            return XCTFail("Expected validation failure")
        }
    }

    func testExperimentExposureIsDeduplicated() {
        let provider = RecordingProvider()
        let client = ProductAnalyticsClient(
            providers: [provider],
            configuration: AnalyticsSDKConfiguration(
                projectID: "test-project",
                environment: "test",
                appVersion: "1.0",
                buildNumber: "1"
            ),
            catalog: AnalyticsEventCatalog(definitions: [
                "experiment_exposure": .init(required: [
                    "experiment_id": .string,
                    "variant_id": .string,
                ]),
            ]),
            clock: FixedClock(),
            idGenerator: SequencedIDGenerator(),
            deduplicationStore: RecordingDeduplicationStore()
        )
        let assignment = AnalyticsExperimentAssignment(
            experimentID: "paywall_copy_v1",
            variantID: "treatment"
        )

        client.trackExperimentExposure(assignment)
        client.trackExperimentExposure(assignment)

        XCTAssertEqual(provider.events.count, 1)
        XCTAssertEqual(provider.events[0].properties["variant_id"], .string("treatment"))
    }

    func testReusableDebugProviderHasBoundedNewestFirstSnapshot() {
        let provider = AnalyticsRecordingProvider(capacity: 2)
        provider.track(AnalyticsEvent(name: "first"))
        provider.track(AnalyticsEvent(name: "second"))
        provider.track(AnalyticsEvent(name: "third"))

        XCTAssertEqual(provider.snapshot().map(\.event.name), ["third", "second"])
    }

    func testHTTPDebugProviderPseudonymizesIdentityAndFiltersPersonalFields() throws {
        let requests = RequestStore()
        let provider = AnalyticsHTTPDebugProvider(
            configuration: .init(
                endpoint: URL(string: "http://127.0.0.1:8787/ingest")!,
                projectID: "test-project",
                token: "local-token",
                allowedUserPropertyNames: ["subscription_tier"]
            ),
            installationIdentifier: "raw-installation-id",
            sendRequest: { request in
                requests.append(request)
            }
        )

        provider.identify(userID: "raw-user-id")
        provider.setUserProperty("pro", name: "subscription_tier")
        provider.track(AnalyticsEvent(
            name: "screen_viewed",
            properties: [
                "project_id": .string("test-project"),
                "session_id": .string("session-1"),
                "email": .string("person@example.com"),
            ]
        ))

        let request = try XCTUnwrap(requests.snapshot().first)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Analytics-Debug-Token"), "local-token")
        let data = try XCTUnwrap(request.httpBody)
        let json = try XCTUnwrap(
            JSONSerialization.jsonObject(with: data) as? [String: Any]
        )
        let serialized = String(data: data, encoding: .utf8) ?? ""
        XCTAssertFalse(serialized.contains("raw-user-id"))
        XCTAssertFalse(serialized.contains("raw-installation-id"))
        XCTAssertFalse(serialized.contains("person@example.com"))

        let identity = try XCTUnwrap(json["debug_identity"] as? [String: Any])
        XCTAssertEqual((identity["user_id_hash"] as? String)?.count, 64)
        XCTAssertEqual((identity["installation_id_hash"] as? String)?.count, 64)
        XCTAssertEqual(
            (identity["user_properties"] as? [String: String])?["subscription_tier"],
            "pro"
        )

        provider.setCollectionEnabled(false)
        provider.track(AnalyticsEvent(name: "screen_viewed"))
        XCTAssertEqual(requests.snapshot().count, 1)
    }

    func testProductionTransportPersistsSignsAndAcknowledgesPseudonymousEnvelope() throws {
        let requestReady = expectation(description: "request ready")
        let delivered = expectation(description: "delivered")
        let requestStore = TransportRequestStore()
        let queueDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: queueDirectory) }

        let provider = ProductAnalyticsHTTPProvider(
            configuration: .init(
                endpoint: URL(string: "https://collector.example/ingest")!,
                projectID: "test-project",
                apiKey: "publishable-key",
                signingSecret: "test-signing-secret",
                allowedUserPropertyNames: ["subscription_tier"],
                queueDirectory: queueDirectory
            ),
            installationIdentifier: "raw-installation-id",
            deliveryHandler: { result in
                if case .delivered(eventID: "event-1") = result { delivered.fulfill() }
            },
            sendRequest: { request, completion in
                requestStore.append(request)
                requestReady.fulfill()
                completion(.success(202))
            }
        )
        provider.identify(userID: "raw-user-id")
        provider.setUserProperty("pro", name: "subscription_tier")
        provider.track(AnalyticsEvent(
            name: "screen_viewed",
            properties: [
                "event_id": .string("event-1"),
                "project_id": .string("test-project"),
                "session_id": .string("session-1"),
                "email": .string("person@example.com"),
            ]
        ))

        wait(for: [requestReady, delivered], timeout: 2)
        let request = try XCTUnwrap(requestStore.snapshot().first)
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "X-Product-Analytics-Key"),
            "publishable-key"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "X-Product-Analytics-Event-ID"),
            "event-1"
        )
        XCTAssertEqual(
            request.value(forHTTPHeaderField: "X-Product-Analytics-Signature")?.count,
            64
        )
        let body = try XCTUnwrap(request.httpBody)
        let serialized = String(data: body, encoding: .utf8) ?? ""
        XCTAssertFalse(serialized.contains("raw-installation-id"))
        XCTAssertFalse(serialized.contains("raw-user-id"))
        XCTAssertFalse(serialized.contains("person@example.com"))
        let payload = try XCTUnwrap(
            JSONSerialization.jsonObject(with: body) as? [String: Any]
        )
        XCTAssertEqual(payload["protocol_version"] as? Int, 2)
        let identity = try XCTUnwrap(payload["identity"] as? [String: Any])
        XCTAssertEqual((identity["installation_id_hash"] as? String)?.count, 64)
        XCTAssertEqual((identity["user_id_hash"] as? String)?.count, 64)
        XCTAssertEqual(provider.pendingEventCount(), 0)
    }

    func testProductionTransportKeepsTransientFailureInDurableQueue() {
        let retrying = expectation(description: "retrying")
        let queueDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: queueDirectory) }

        let provider = ProductAnalyticsHTTPProvider(
            configuration: .init(
                endpoint: URL(string: "https://collector.example/ingest")!,
                projectID: "test-project",
                apiKey: "publishable-key",
                queueDirectory: queueDirectory
            ),
            installationIdentifier: "installation-1",
            deliveryHandler: { result in
                if case .retrying(eventID: "event-retry", statusCode: 503) = result {
                    retrying.fulfill()
                }
            },
            sendRequest: { _, completion in completion(.success(503)) }
        )
        provider.track(AnalyticsEvent(
            name: "app_opened",
            properties: ["event_id": .string("event-retry")]
        ))

        wait(for: [retrying], timeout: 2)
        XCTAssertEqual(provider.pendingEventCount(), 1)
    }

    func testFirebaseAdapterMapsBoolAndResetsIdentity() {
        let backend = RecordingFirebaseBackend()
        let provider = ProductAnalyticsFirebaseProvider(backend: backend)

        provider.track(AnalyticsEvent(
            name: "test_event",
            properties: ["enabled": .boolean(true), "count": .integer(2)]
        ))
        provider.identify(userID: "user-1")
        provider.reset()

        XCTAssertEqual(backend.events.first?.parameters["enabled"], .integer(1))
        XCTAssertEqual(backend.events.first?.parameters["count"], .integer(2))
        XCTAssertEqual(backend.userIDs, ["user-1", nil])
        XCTAssertEqual(backend.resetCount, 1)
    }

    func testSharedVisibilityCalculatorUsesViewportIntersection() {
        XCTAssertEqual(
            AnalyticsVisibility.visibleRatio(
                frame: CGRect(x: 0, y: 0, width: 100, height: 100),
                viewport: CGRect(x: 50, y: 0, width: 100, height: 100)
            ),
            0.5,
            accuracy: 0.001
        )
    }

    func testHeatmapQuantizesGlobalTapWithoutRawCoordinates() {
        let configuration = AnalyticsHeatmapConfiguration(
            isEnabled: true,
            columns: 12,
            rows: 20,
            sampleRate: 0.5
        )
        let cell = AnalyticsHeatmap.cell(
            location: CGPoint(x: 150, y: 250),
            viewport: CGRect(x: 100, y: 100, width: 200, height: 400),
            configuration: configuration
        )

        XCTAssertEqual(cell?.xIndex, 3)
        XCTAssertEqual(cell?.yIndex, 7)
        XCTAssertEqual(cell?.orientation, "portrait")
        XCTAssertTrue(configuration.shouldRecord(randomUnitInterval: 0.49))
        XCTAssertFalse(configuration.shouldRecord(randomUnitInterval: 0.5))
    }

    func testStandardHeatmapEventPassesSharedContract() {
        let cell = AnalyticsHeatmapCell(
            xIndex: 2,
            yIndex: 9,
            columns: 12,
            rows: 20,
            orientation: "portrait"
        )!
        let event = AnalyticsStandardEvent.heatmapTapped(cell: cell, sampleRate: 0.25)
        let catalog = AnalyticsEventCatalog(definitions: [
            AnalyticsStandardEvent.heatmapTappedName:
                AnalyticsStandardEvent.heatmapTappedDefinition,
        ])

        XCTAssertNil(catalog.validationError(for: event))
        XCTAssertEqual(event.properties["x_cell"], .integer(2))
        XCTAssertEqual(event.properties["sample_rate"], .double(0.25))
        XCTAssertNil(event.properties["x_coordinate"])
    }

    func testStandardAttributionEventUsesProviderIndependentContract() {
        let event = AnalyticsStandardEvent.attributionResolved(
            AnalyticsAttribution(
                provider: "apple_search_ads",
                isAttributed: true,
                campaignID: "campaign-1",
                adGroupID: "group-1",
                touchpointID: "touchpoint-1",
                linkID: "link-1",
                attributionType: "deterministic",
                isReattribution: true
            )
        )
        let catalog = AnalyticsEventCatalog(definitions: [
            AnalyticsStandardEvent.attributionResolvedName:
                AnalyticsStandardEvent.attributionResolvedDefinition,
        ])

        XCTAssertNil(catalog.validationError(for: event))
        XCTAssertEqual(event.properties["provider"], .string("apple_search_ads"))
        XCTAssertEqual(event.properties["campaign_id"], .string("campaign-1"))
        XCTAssertEqual(event.properties["touchpoint_id"], .string("touchpoint-1"))
        XCTAssertEqual(event.properties["link_id"], .string("link-1"))
        XCTAssertEqual(event.properties["is_reattribution"], .boolean(true))
        XCTAssertNotNil(catalog.validationError(for: AnalyticsEvent(
            name: AnalyticsStandardEvent.attributionResolvedName,
            properties: [
                "provider": .string("   "),
                "attribution": .boolean(false),
            ]
        )))
    }

    func testSessionIntentAndVersionedLayoutMetadataUseSharedContract() {
        let provider = RecordingProvider()
        let catalog = AnalyticsEventCatalog(definitions: [
            AnalyticsStandardEvent.sessionIntentSetName:
                AnalyticsStandardEvent.sessionIntentSetDefinition,
        ])
        let client = ProductAnalyticsClient(
            providers: [provider],
            configuration: AnalyticsSDKConfiguration(
                projectID: "portfolio-app",
                environment: "production",
                appVersion: "2.1",
                buildNumber: "42"
            ),
            catalog: catalog,
            clock: FixedClock(),
            idGenerator: SequencedIDGenerator()
        )

        let result = client.trackSessionIntent(
            intent: "sleep",
            source: "onboarding",
            confidence: 0.9,
            evidenceCount: 2,
            entryContext: "notification",
            context: AnalyticsContext(
                screenID: "home",
                screenStateID: "recommendations_loaded",
                layoutRevision: "home-v3",
                viewport: AnalyticsViewportContext(
                    width: 390,
                    height: 844,
                    safeAreaTop: 59,
                    safeAreaBottom: 34,
                    orientation: "portrait"
                )
            )
        )

        guard case .dispatched = result else { return XCTFail("Expected dispatch") }
        let event = provider.events[0]
        XCTAssertEqual(event.properties["intent"], .string("sleep"))
        XCTAssertEqual(event.properties["traffic_type"], .string("production"))
        XCTAssertEqual(event.properties["screen_state_id"], .string("recommendations_loaded"))
        XCTAssertEqual(event.properties["layout_revision"], .string("home-v3"))
        XCTAssertEqual(event.properties["viewport_width"], .integer(390))
        XCTAssertEqual(event.properties["safe_area_top"], .integer(59))
    }

    func testSessionReplayRequiresConsentAndAlwaysMasksSensitiveUI() {
        let provider = RecordingSessionReplayProvider()
        let coordinator = AnalyticsSessionReplayCoordinator(provider: provider)
        let configuration = AnalyticsSessionReplayConfiguration(
            isEnabled: true,
            sampleRate: 0.1
        )

        XCTAssertTrue(configuration.masksTextInputs)
        XCTAssertTrue(configuration.masksImagesAndVideo)

        coordinator.apply(configuration, hasCollectionConsent: false)
        XCTAssertTrue(provider.configurations.isEmpty)

        coordinator.apply(configuration, hasCollectionConsent: true)
        XCTAssertEqual(provider.configurations.map(\.sampleRate), [0.1])
        XCTAssertTrue(provider.configurations[0].masksTextInputs)
        XCTAssertTrue(provider.configurations[0].masksImagesAndVideo)

        coordinator.apply(.disabled, hasCollectionConsent: true)
        XCTAssertEqual(provider.stopCount, 1)
    }

    private func makeClient(provider: RecordingProvider) -> ProductAnalyticsClient {
        ProductAnalyticsClient(
            providers: [provider],
            configuration: AnalyticsSDKConfiguration(
                projectID: "test-project",
                environment: "test",
                appVersion: "1.0",
                buildNumber: "1"
            ),
            catalog: makeCatalog(),
            clock: FixedClock(),
            idGenerator: SequencedIDGenerator()
        )
    }

    private func makeCatalog() -> AnalyticsEventCatalog {
        AnalyticsEventCatalog(definitions: [
            "paywall_shown": AnalyticsEventDefinition(required: ["reason": .string]),
        ])
    }
}

private final class RequestStore: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        requests.append(request)
        lock.unlock()
    }

    func snapshot() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }
}

private final class TransportRequestStore: @unchecked Sendable {
    private let lock = NSLock()
    private var requests: [URLRequest] = []

    func append(_ request: URLRequest) {
        lock.lock()
        requests.append(request)
        lock.unlock()
    }

    func snapshot() -> [URLRequest] {
        lock.lock()
        defer { lock.unlock() }
        return requests
    }
}

private final class RecordingFirebaseBackend:
    FirebaseAnalyticsBackend,
    @unchecked Sendable
{
    struct Event {
        let name: String
        let parameters: [String: FirebaseAnalyticsParameter]
    }

    var events: [Event] = []
    var userIDs: [String?] = []
    var resetCount = 0

    func logEvent(_ name: String, parameters: [String: FirebaseAnalyticsParameter]) {
        events.append(Event(name: name, parameters: parameters))
    }

    func setUserID(_ userID: String?) {
        userIDs.append(userID)
    }

    func setUserProperty(_ value: String?, name: String) {}
    func setCollectionEnabled(_ enabled: Bool) {}

    func resetUserProperties() {
        resetCount += 1
    }
}

private final class RecordingSessionReplayProvider:
    AnalyticsSessionReplayProviding,
    @unchecked Sendable
{
    var configurations: [AnalyticsSessionReplayConfiguration] = []
    var stopCount = 0

    func start(configuration: AnalyticsSessionReplayConfiguration) {
        configurations.append(configuration)
    }

    func stop() {
        stopCount += 1
    }
}

private final class RecordingProvider: AnalyticsProvider, @unchecked Sendable {
    var events: [AnalyticsEvent] = []
    var collectionEnabled: [Bool] = []
    var resetCount = 0

    func track(_ event: AnalyticsEvent) {
        events.append(event)
    }

    func setCollectionEnabled(_ enabled: Bool) {
        collectionEnabled.append(enabled)
    }

    func reset() {
        resetCount += 1
    }
}

private struct FixedClock: AnalyticsClock {
    func now() -> Date {
        Date(timeIntervalSince1970: 1_000)
    }
}

private final class SequencedIDGenerator: AnalyticsIDGenerating, @unchecked Sendable {
    private var sessionCount = 0

    func eventID(at date: Date) -> String {
        "event-\(Int(date.timeIntervalSince1970))"
    }

    func sessionID(at date: Date) -> String {
        sessionCount += 1
        return "session-\(sessionCount)"
    }
}

private final class RecordingDeduplicationStore:
    AnalyticsDeduplicationStoring,
    @unchecked Sendable
{
    private var identifiers: Set<String> = []

    func registerIfNew(scope: String, identifier: String) -> Bool {
        identifiers.insert("\(scope):\(identifier)").inserted
    }
}
