# Changelog

## 0.4.0

- Production için ayrı `ProductAnalyticsTransport` ürünü eklendi.
- Pseudonymous identity, atomik ve sınırlı disk kuyruğu, 2xx teslim makbuzu,
  idempotent event ID ve transient exponential retry eklendi.
- Publishable proje anahtarı ve opsiyonel HMAC taşıma imzası eklendi.
- Consent kapatıldığında bekleyen production kuyruğunun silinmesi zorunlu kılındı.

Bu proje [Semantic Versioning](https://semver.org/) kullanır.

## 0.2.0

- Yalnız DEBUG/QA kullanımına yönelik `AnalyticsHTTPDebugProvider` eklendi.
- Ham kurulum ve kullanıcı kimlikleri proje bazlı SHA-256 anahtarlara dönüştürülür.
- Kullanıcı property'leri allowlist ile sınırlanır; hassas alanlar ikinci kez
  provider sınırında filtrelenir.
- Canlı yerel Customer 360 collector entegrasyonu ve test örneği belgelendi.
- SDK test sayısı 19'a çıkarıldı.

## 0.1.0

İlk dağıtılabilir Swift Package sürümü.

- Provider bağımsız event sözleşmesi ve doğrulama.
- Timestamp, UUIDv7, session ve proje zarfı.
- Consent, operasyonel kill switch ve kalıcı dedup sınırları.
- Deney exposure, attribution ve anonim grid heatmap sözleşmeleri.
- Firebase backend adapter arayüzü.
- SwiftUI ekran, görünürlük ve tap modifier'ları.
- Sınırlı bellek kullanan debug recording provider.
- 18 SDK unit testi ve bağımsız consumer smoke örneği.
