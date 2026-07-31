# Katkı ve sürümleme

`main` her zaman yayınlanabilir durumda tutulur. Değişiklikler pull request ve
başarılı CI sonrasında birleştirilir.

Uygulamalar SDK kaynak kodunu kendi repolarına kopyalamaz. Ortak değişiklik bu
repoda branch ve pull request ile yapılır; uygulamalar yalnız yayınlanmış SemVer
etiketine güncellenir.

## Uyumluluk kuralı

- Patch (`0.1.1`): hata düzeltmesi, public API değişmez.
- Minor (`0.2.0`): geriye uyumlu yeni özellik veya API.
- Major (`1.0.0`): geriye uyumsuz public API veya event sözleşmesi değişikliği.

Event zarfındaki mevcut alanların anlamı minor veya patch sürümde değiştirilemez.
Yeni kişisel/serbest metin alanları eklenemez. Her yeni event veya SDK davranışı
unit test ve changelog girdisiyle birlikte gelmelidir.

## Yerel kontrol

```bash
swift package dump-package > /dev/null
swift test
swift run --package-path Examples/ConsumerSmoke ConsumerSmoke
```

## Sürüm çıkarma

1. `CHANGELOG.md` güncellenir.
2. CI başarılı olmalıdır.
3. SemVer etiketi oluşturulur: `git tag -a 0.1.1 -m "Product Analytics Swift 0.1.1"`.
4. Etiket pushlanır: `git push origin 0.1.1`.
5. En az bir tüketici uygulamada bağımlılık güncellenip smoke test yapılır.
