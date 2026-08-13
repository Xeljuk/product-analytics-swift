# ProductAnalyticsCore

Provider bağımsız, projeler arası Swift ürün analitiği SDK paketi.

## Swift Package Manager ile kurulum

Xcode'da **File → Add Package Dependencies** ekranına şu URL'yi ekleyin:

```text
https://github.com/Xeljuk/product-analytics-swift.git
```

Production uygulamalarında Dependency Rule olarak **Exact Version** ve sürüm
olarak `0.4.0` seçin. Böylece ekip SDK güncellemesini kontrollü biçimde yapar.
Paket public olduğu için indirme amacıyla GitHub hesabı, SSH anahtarı, deploy key
veya token gerekmez. SDK kaynaklarına katkı yapmak isteyen geliştiriciler normal
GitHub branch/PR akışını kullanır; yazma yetkisi yalnız katkı için gereklidir.

Başka bir Swift package içinden kullanım:

```swift
dependencies: [
    .package(
        url: "https://github.com/Xeljuk/product-analytics-swift.git",
        exact: "0.4.0"
    ),
]
```

Uygulama target'ına yalnız ihtiyacı olan ürünleri ekleyin:

```swift
.product(name: "ProductAnalyticsCore", package: "product-analytics-swift"),
.product(name: "ProductAnalyticsTransport", package: "product-analytics-swift"),
.product(name: "ProductAnalyticsFirebase", package: "product-analytics-swift"),
.product(name: "ProductAnalyticsSwiftUI", package: "product-analytics-swift"),
```

`ProductAnalyticsDebug` yalnız DEBUG/QA yüzeylerinde kullanılmalıdır.

## Paket ürünleri

- `ProductAnalyticsCore`: event sözleşmesi, timestamp/UUIDv7/session zarfı,
  consent, Remote Config uyumlu kill switch, dedup, deney exposure ve güvenli
  session replay koordinatörü.
- `ProductAnalyticsFirebase`: Firebase Apple SDK'sını doğrudan bağımlılık olarak
  çekmeden, uygulamanın verdiği dar backend arayüzüyle çalışan adapter.
- `ProductAnalyticsDebug`: son eventleri sınırlandırılmış bellekte tutan recording
  provider ve yalnız DEBUG/QA sürümleri için pseudonymous HTTP sağlayıcısı. Bu
  kayıtlar production backend teslim makbuzu değildir.
- `ProductAnalyticsTransport`: production collector için pseudonymous kimlik,
  disk kuyruğu, idempotent event ID, transient retry ve isteğe bağlı HMAC istek
  imzası sağlayan HTTP adapter'ı.
- `ProductAnalyticsSwiftUI`: projeler arası screen/tap modifier yüzeyi ve gerçek
  viewport görünürlük hesabı; anonim grid tabanlı heatmap yakalama.

Paket şunları standartlaştırır:

- tipli event değerleri;
- event kataloğu ve çalışma zamanı sözleşme doğrulaması;
- reserved alan koruması;
- timestamp, UUIDv7, project/environment/version ve session zarfı;
- consent ile operasyonel SDK kill switch'inin ayrılması;
- ödeme ve diğer kritik eventler için kalıcı, scope bazlı dedup;
- provider protokolü.
- hassas/serbest metin property adları için varsayılan-deny gizlilik kapısı;
- sınırlı string enum değerleriyle schema drift koruması;
- `dispatched`, consent/kill-switch/dedup nedeniyle `dropped` ve
  `validationFailed` sonuçları;
- Remote Config'e bağlanabilen settings protokolü ve kalıcı deney exposure dedup'u.
- ham koordinat/ekran görüntüsü toplamayan, 4–40 grid sınırına ve örneklemeye sahip
  heatmap sözleşmesi;
- reklam sağlayıcılarından bağımsız acquisition attribution sözleşmesi.

Firebase, Amplitude veya başka bir vendor SDK'sı paketin içinde değildir. Firebase
modülü, host uygulamanın vendor çağrılarını uyguladığı bir backend protokolü sunar.
Böylece ürün kodu sağlayıcı adı bilmez ve ortak paket vendor sürümüne kilitlenmez.

## Canlı DEBUG akışı

`AnalyticsHTTPDebugProvider`, uygulama eventlerini ekip bilgisayarındaki yerel
collector'a göndererek geliştirme sırasında Customer 360/timeline görünümünü
canlı test etmeyi sağlar. Ham kullanıcı ID'si ve kurulum ID'si gönderilmez; ikisi
de `projectID` namespace'i içinde SHA-256 ile pseudonymize edilir. Kullanıcı
property'leri varsayılan olarak kapalıdır ve yalnız açıkça izin verilen anahtarlar
taşınır.

```swift
#if DEBUG
import ProductAnalyticsDebug

let liveDebug = AnalyticsHTTPDebugProvider(
    configuration: .init(
        endpoint: URL(string: "http://127.0.0.1:8787/ingest")!,
        projectID: "my_app",
        token: "local-debug-token",
        allowedUserPropertyNames: ["subscription_tier"]
    )
)

let client = ProductAnalyticsClient(
    providers: [myProductionProvider, liveDebug],
    configuration: configuration,
    catalog: catalog
)
#endif
```

Bu provider yalnız `#if DEBUG` bloğunda bağlanmalıdır. Endpoint internete açık
bir servise çevrilmemelidir; production ingestion için Firebase/Amplitude ve
yetkilendirilmiş warehouse pipeline'ı kullanılmalıdır.

## Production collector

Production uygulamalarında `ProductAnalyticsDebug` yerine sürümlü transport
ürününü kullanın. `apiKey` client içine konabilen, yalnız ilgili proje için event
ingest yetkili publishable anahtardır; dashboard veya reklam hesabı yetkisi
vermemelidir. `signingSecret` opsiyoneldir ve mobil binary içinden çıkarılabilen
bir sır olduğu için fraud güven sınırı değil, taşıma bütünlüğü katmanıdır.

```swift
import ProductAnalyticsTransport

let collector = ProductAnalyticsHTTPProvider(
    configuration: .init(
        endpoint: URL(string: "https://product.example/ingest")!,
        projectID: "my_app",
        apiKey: configuration.publishableIngestKey,
        signingSecret: configuration.transportSigningSecret,
        allowedUserPropertyNames: ["subscription_tier"]
    )
)
```

Event cihazda önce sınırlı Application Support kuyruğuna atomik yazılır. 2xx
yanıtında silinir; ağ hatası, 408, 425, 429 ve 5xx yanıtlarında exponential
backoff ile tekrar denenir. Kalıcı 4xx eventleri sonsuz döngüye girmeden düşer.
Consent kapatıldığında kimlik, user property ve bekleyen kuyruk temizlenir.

## Yeni projede kullanım

```swift
import ProductAnalyticsCore

let catalog = AnalyticsEventCatalog(definitions: [
    "onboarding_started": .init(),
    "paywall_shown": .init(required: ["reason": .string]),
])

let client = ProductAnalyticsClient(
    providers: [MyFirebaseAdapter()],
    configuration: AnalyticsSDKConfiguration(
        projectID: "new_app",
        environment: "production",
        appVersion: "1.0",
        buildNumber: "1"
    ),
    catalog: catalog
)

client.track(
    AnalyticsEvent(
        name: "paywall_shown",
        properties: ["reason": .string("onboarding_complete")]
    )
)

client.trackExperimentExposure(
    AnalyticsExperimentAssignment(
        experimentID: "paywall_copy_v1",
        variantID: "treatment"
    )
)

client.track(
    purchaseEvent,
    deduplicationKey: storeTransactionID
)

let heatmapConfiguration = AnalyticsHeatmapConfiguration(
    isEnabled: true,
    columns: 12,
    rows: 20,
    sampleRate: 0.25
)

client.trackAttributionResolved(
    AnalyticsAttribution(
        provider: "apple_search_ads",
        isAttributed: true,
        campaignID: "12345"
    )
)
```

SwiftUI `analyticsScreen` modifier'ına `heatmapConfiguration` verildiğinde tüm
ekran tap'leri otomatik yakalanır. Host tracker `trackHeatmapTap` çağrısını
`ProductAnalyticsClient.trackHeatmapTap` metoduna iletir. Varsayılan kapalıdır;
uygulama açık analytics consent'i ve Remote Config tercihiyle etkinleştirmelidir.

## Host uygulama ile sınır

Bu repo yalnız ortak SDK motorunun kaynak deposudur. Her host uygulamanın event
kataloğu, uygulamaya özgü facade'ı, Firebase/Amplitude backend'i, Remote Config
anahtarları, kullanıcı izin ekranı ve warehouse bağlantısı kendi reposunda kalır.
Aruna bu ayrımın ilk referans entegrasyonudur.

İkinci projede kontrollü kullanım:

1. Projeye sürümlü Git URL Swift Package bağımlılığını ekle; SDK kaynaklarını
   uygulama reposuna kopyalama.
2. Projeye özgü stabil `projectID` ve event kataloğunu tanımla.
3. `ProductAnalyticsFirebase` backend'ini veya Amplitude adapter'ını uygulama
   target'ında tut.
4. Ortak consent, envelope, validation ve dedup davranışını değiştirme.
5. Aynı BigQuery semantic layer'a `project_id` boyutuyla bağla.

Paket testi:

```bash
swift test
swift run --package-path Examples/ConsumerSmoke ConsumerSmoke
```

Test paketi gizlilik, sözleşme, zarf, session, kill switch, dedup, deney,
Firebase dönüşümü, Debug buffer, SwiftUI görünürlük, heatmap quantization,
attribution ve replay consent sınırını korur.

## Heatmap gizlilik sınırı

SDK ekran görüntüsü, view metni, accessibility etiketi veya ham `x/y` pikseli
saklamaz. Tap yalnız ekranın normalize edilmiş 4–40 arası grid hücresine çevrilir.

## 0.3: karar bağlamı ve doğru ekran eşleme

SDK her event zarfına `traffic_type` ekler. Production dışı environment'lar
varsayılan olarak `internal` kabul edilir; böylece simulator, QA ve ekip içi
trafiği gerçek müşteri metriklerine karışmaz. Gerekirse yapılandırmada açıkça
`trafficType: "qa"` verilebilir.

`AnalyticsContext`, aynı ekranın farklı UI durumlarını ve cihaz geometrisini
ayırt etmek için `screenStateID`, `layoutRevision`, `componentID` ve
`AnalyticsViewportContext` taşır. Bu alanlar ham koordinat veya screenshot
içermez; dashboard yalnız event ile aynı sürümdeki sanitized golden screenshot'ı
eşleştirebilir. Eşleşme yoksa nötr grid gösterilmelidir.

```swift
let context = AnalyticsContext(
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

client.trackSessionIntent(
    intent: "sleep",
    source: "onboarding",
    confidence: 0.9,
    evidenceCount: 2,
    entryContext: "notification",
    context: context
)
```

Session intent bir kullanıcı beyanı değilse kesin gerçek sayılmaz. Dashboard
`source`, `confidence` ve outcome'u birlikte göstermelidir. Varsayılan heatmap
çözünürlüğü `24 × 40` hücredir; çıktı hâlâ tap density'dir, exact-touch veya göz
takibi değildir.
`sampleRate` event hacmini kontrol eder ve eventin içinde taşındığı için warehouse
tahmini gerçek hacmi ağırlıklandırabilir. Heatmap bakış/göz hareketi ölçmez;
görülme analizi component impression ve aktif ekran süresiyle yapılır.

## Session replay sınırı

Paket ekran kaydı yapan bir vendor içermez ve replay varsayılan olarak kapalıdır.
İleride bir provider eklenirse `AnalyticsSessionReplayCoordinator` yalnız açık
collection consent'i, pozitif örnekleme oranı ve zorunlu text input + görsel/video
maskelemesiyle provider'ı başlatır. Aruna'da şu an semantic analytics kullanılır;
ekran, kamera, mesaj veya prompt kaydı yoktur.

## Sürüm politikası

Paket Semantic Versioning kullanır. Uygulamalar branch veya `main` yerine sürüm
etiketine bağlanmalıdır. Patch/minor sürümlerde mevcut public API ve event zarfı
geriye uyumlu kalır; geriye uyumsuz değişiklik major sürüm gerektirir.

Sürüm geçmişi için [CHANGELOG.md](CHANGELOG.md), katkı ve release akışı için
[CONTRIBUTING.md](CONTRIBUTING.md) okunmalıdır.
