# Akıllı Market REST servisi

Go ile yazılmış salt okunur GeoJSON servisi. Bütün hesaplar PostgreSQL/PostGIS içindeki SQL
fonksiyonlarında ve sonuç tablolarında; servis sadece parametreleri kontrol edip tek sorgu
çalıştırıyor ve veritabanının döndürdüğü JSON'u iletiyor.

## Çalıştırma

Veritabanı ayakta ve modüller hesaplanmış olmalı (`../scripts/01..10_*.sh`).

```sh
../scripts/servis.sh                      # derler ve 127.0.0.1:8080'de başlatır
ADDR=0.0.0.0:8080 ../scripts/servis.sh    # bütün ağ arayüzlerini dinler
../scripts/servis_test.sh [-v]            # go vet + testler
```

Ayarlar: `DATABASE_URL` ya da `PGHOST`, `PGPORT`, `PGDATABASE`, `PGUSER`, `PGPASSWORD`
(`servis.sh` bunları `../.env` dosyasından alır) ve `ADDR`.

## Uç noktalar

- `GET /health` - servis ve bölge adı
- `GET /api/region` - bölge sınırı
- `GET /api/location/service-areas` - Voronoi hizmet alanları, nüfus ve yük
- `GET /api/location/access?all=true` - 250 m'lik erişim parçaları
- `GET /api/location/need-areas` - market ihtiyacı olan bölgeler
- `GET /api/location/need-suggestions` - önerilen market konumları
- `GET /api/location/closure-candidates` - kapatma adayları
- `GET /api/location/expansion-candidates` - genişletme adayları
- `GET /api/supply/tsp?depot=ideal|real` - TSP durakları, rota parçaları ve yöntem karşılaştırması
- `GET /api/markets?type=mini|super` - marketler
- `GET /api/markets/nearest?lon=&lat=&mode=walk|drive&type=&limit=` - en yakın marketler ve rota
- `GET /api/route?lon=&lat=&market_id=&mode=walk|drive` - seçilen markete rota ve adımlar

Örnek:

```sh
curl 'http://127.0.0.1:8080/api/markets/nearest?lon=29.10178&lat=41.06436&mode=walk&type=mini&limit=3'
```

Hata durumlarında `{"error": "..."}` döner: 400 parametre hatası, 404 bulunamadı,
422 nokta yola çok uzak, 503 veritabanı yok, 504 zaman aşımı.

Not: JSON alan ve değer adları İngilizce (`walk`/`drive`, `mini`/`super`), veritabanındaki
karşılıkları Türkçe. Yer adları OpenStreetMap'ten geldiği gibi kalır.
