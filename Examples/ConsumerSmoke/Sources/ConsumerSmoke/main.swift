import ProductAnalyticsCore
import ProductAnalyticsDebug
import ProductAnalyticsFirebase
import ProductAnalyticsSwiftUI

let recorder = AnalyticsRecordingProvider(capacity: 10)
let catalog = AnalyticsEventCatalog(definitions: [
    "consumer_smoke_started": .init(),
])
let client = ProductAnalyticsClient(
    providers: [recorder],
    configuration: AnalyticsSDKConfiguration(
        projectID: "consumer_smoke",
        environment: "test",
        appVersion: "1.0.0",
        buildNumber: "1"
    ),
    catalog: catalog
)

let result = client.trackResult(AnalyticsEvent(name: "consumer_smoke_started"))
guard case .dispatched(_, let providerCount) = result,
      providerCount == 1,
      recorder.snapshot().count == 1 else {
    fatalError("Product Analytics Swift consumer smoke failed")
}

print("Product Analytics Swift consumer smoke passed")

