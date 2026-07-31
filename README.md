# ProductAnalyticsCore

Provider bağımsız, projeler arası Swift ürün analitiği SDK paketi.

## Swift Package Manager ile kurulum

Xcode'da **File → Add Package Dependencies** ekranına şu URL'yi ekleyin:

```text
https://github.com/Xeljuk/product-analytics-swift.git
```

Production uygulamalarında Dependency Rule olarak **Exact Version** ve sürüm
olarak `0.1.0` seçin. Böylece ekip SDK güncellemesini kontrollü biçimde yapar.
Repo private olduğu sürece Xcode/Git ortamının bu GitHub reposuna erişim yetkisi
bulunmalıdır.

### Private repo erişimi

1. Repo sahibi geliştiriciyi GitHub collaborator veya organization team üyesi yapar.
2. Geliştirici GitHub SSH anahtarını tanımlar ve `ssh -T git@github.com` ile doğrular.
3. Xcode'da gerekirse HTTPS yerine şu adres kullanılır:

```text
git@github.com:Xeljuk/product-analytics-swift.git
```

CI ortamına yalnız bu private repoyu okuyabilen deploy key veya GitHub token
verilmelidir. Anahtar ve token uygulama reposuna yazılmamalıdır.

Başka bir Swift package içinden kullanım:

```swift
dependencies: [
    .package(
        url: "https://github.com/Xeljuk/product-analytics-swift.git",
        exact: "0.1.0"
    ),
]
```

Uygulama target'ına yalnız ihtiyacı olan ürünleri ekleyin:

```swift
.product(name: "ProductAnalyticsCore", package: "product-analytics-swift"),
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
  provider. Bu kayıt backend teslim makbuzu değildir.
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
