# Akıllı Marketler Zinciri

YTÜ Bilgisayar Mühendisliği BLM3010 projesi. Pilot bölgede (Beykoz) market hizmet alanlarını,
erişim/ihtiyaç durumunu ve tedarik rotalarını PostgreSQL + PostGIS + pgRouting içinde SQL ile
hesaplayan bir uygulama.

Bileşenler:

- `sql/`, `scripts/`, `config/`, `compose.yaml`: veritabanı, veri yükleme ve hesaplama betikleri
- `backend/`: Go ile GeoJSON dönen REST servisi
- `android/`: en yakın market ve yolu gösteren Kotlin/Compose uygulaması
- `qgis-plugin/`: sonuçları QGIS'te gösteren eklenti

Hesaplamaların tamamı SQL/PL/pgSQL tarafında; istemciler sadece veritabanını çağırır.

## Gereksinimler

- Docker ve Docker Compose
- `osm2pgsql`, `osmium-tool`, `ogr2ogr` (GDAL)
- Go 1.23+
- Python 3 (`psycopg`, `matplotlib`; yalnızca `validation/` betikleri için)
- Android Studio / Android SDK (uygulama için)
- QGIS 4.x (eklenti için)

Arch/CachyOS örneği:

```sh
sudo pacman -S docker docker-compose qgis osm2pgsql go
paru -S osmium-tool
```

## Veritabanı

```sh
cp .env.example .env
docker compose up -d
docker compose ps
```

Bağlantı bilgileri `.env` içinde (varsayılan: `localhost:5432`, veritabanı `akilli_market`,
kullanıcı/parola `akilli`). İmaj: `pgrouting/pgrouting:17-3.5-4.0.1`.

> Proje diski takılı değilken konteyner otomatik başlamaz. `docker compose down -v` bütün
> veriyi siler.

## Veri

Veri yükleme ve hesaplama (sırayla):

```sh
./scripts/01_osm_indir.sh      # Türkiye OSM verisini indirir (Geofabrik)
./scripts/02_bolge_kes.sh      # bölge sınırı + tampon, bölge PBF'i
./scripts/03_osm_yukle.sh      # osm.yol, osm.market, osm.sinir
./scripts/04_ag_kur.sh         # yönlendirme grafı (kavşaklarda bölme, hızlar, bileşenler)
./scripts/05_market.sh         # market türü (mini/süper/hariç) ve grafa bağlama
./scripts/06_nufus.sh          # TÜİK mahalle nüfusu ve eşleştirme
./scripts/07_depo.sh           # gerçek depo ve ideal depo
./scripts/08_konum.sh          # Voronoi, kapatma/genişletme, erişim, ihtiyaç
./scripts/09_tedarik.sh        # maliyet matrisi, TSP
./scripts/10_musteri.sh        # en yakın market ve rota fonksiyonları
```

Veri dosyaları `data/` altında tutulur (git'e girmez).

TÜİK nüfus CSV'si `data/tuik_mahalle_nufus_istanbul_2025.csv` olarak repoda hazırdır (İstanbul, 2025). Başka bir il için TÜİK MEDAS > ADNKS > Belediye, köy ve mahalle nüfusları seçilip CSV indirilir.

Depo ayarları `config/bolge.env` içindedir; gerçek depo boş bırakılırsa sadece ideal depo hesaplanır.

## Doğrulama

Python betikleri yalnızca SQL sonuçlarını bağımsız olarak denetler; analiz yapmaz
(`psycopg`, `matplotlib` gerekir). Veri tabanı ve ilgili modül hesapları hazır olmalıdır:

```sh
python3 validation/erisim_dogrula.py     # erişim mesafeleri: bağımsız Dijkstra ile
python3 validation/tsp_dogrula.py        # TSP: Held-Karp ile kesin çözüm karşılaştırması
python3 validation/musteri_dogrula.py    # müşteri: en yakın market, bağımsız Dijkstra ile
python3 validation/algoritma_dogrula.py  # en kısa yol algoritmaları: bağımsız Dijkstra ile
python3 validation/hizmet_alani_gorsel.py <cikti.png>
python3 validation/aday_gorsel.py <cikti.png>
python3 validation/ihtiyac_gorsel.py <cikti.png>
python3 validation/ornek_rota_gorsel.py <cikti.png>
python3 validation/tsp_gorsel.py <cikti.png>
python3 validation/musteri_gorsel.py <cikti.png> [lon lat]
python3 validation/overture_gorsel.py <cikti.png>
```

Görsel betiklerin ve doğrulamaların ön koşulları dosyaların başında yazılıdır.

## Konum modülü

Voronoi hizmet alanları, kapatma/genişletme adayları, erişim ve market ihtiyacı hesapları
`konum` şemasında tutulur:

```sh
./scripts/08_konum.sh
```

Parametreler `public.parametre` tablosundaki `konum_*` değerleridir. Sadece konum modülünü
yeniden hesaplamak için `CALL konum.hesapla();` çalıştırılabilir.

## Tedarik modülü

Depo, maliyet matrisi ve TSP rotaları `tedarik` şemasındadır:

```sh
./scripts/09_tedarik.sh
```

Aktif depo `depo_secim` parametresiyle seçilir (`ideal` veya `gercek`). TSP markası `tsp_marka`,
maliyet ölçütü `tsp_maliyet` parametrelerinden okunur. Sadece tedarik modülünü yeniden hesaplamak
için `CALL tedarik.hesapla();` çalıştırılabilir.

## Müşteri modülü

En yakın market ve yaya/araç rotası fonksiyonları:

```sh
./scripts/10_musteri.sh
```

Fonksiyonlar `musteri` şemasındadır: `musteri.en_yakin_market`, `musteri.rota`,
`musteri.rota_adim`. `kip` olarak `yaya` veya `arac` kullanılır; süper marketler mini market
isteğini de karşılar.

## İsteğe bağlı veriler

Overture Maps marketleri, saha kontrol listesi ve zincir şubeleri (veri dosyaları `data/` altında,
git'e girmez). Zincir listesi `data/zincir/zincir_magaza.csv` dosyasında
`zincir,sube,adres,lat,lon,kaynak,tarih` sütunlarıyla tutulur.

```sh
./scripts/11_overture.sh      # Overture Maps marketleri ile OSM'yi karşılaştırır
./scripts/13_saha_kontrol.sh   # saha kontrol listesi (CSV/KML)
./scripts/14_zincir.sh         # zincir mağaza listesini yükler
```

Hesapları yeniden çalıştırmak için:

```sql
CALL public.hepsini_hesapla();   -- market + konum + tedarik + müşteri
CALL konum.hesapla();            -- sadece konum modülü
CALL tedarik.hesapla();          -- sadece tedarik modülü
```

Parametreler `public.parametre` tablosunda; örneğin market kaynağını değiştirmek için
`market_kaynak` değerini `osm+overture` veya `osm+zincir+overture` yapıp
`CALL public.hepsini_hesapla();` çalıştırabilirsiniz.

## Algoritma deneyi

En kısa yol algoritmalarının (Dijkstra, çift yönlü Dijkstra, A*, çift yönlü A*, Floyd-Warshall,
Johnson) karşılaştırması:

```sh
./scripts/12_algoritma_deneyi.sh
```

Sonuçlar `deney` şemasındadır ve modüllerin sonuçlarını etkilemez.

## Backend (Go servisi)

Veritabanı ayakta ve modüller hesaplanmış olmalı:

```sh
./scripts/servis.sh              # derler, 127.0.0.1:8080'de başlatır
./scripts/servis_test.sh         # go vet + testler
```

Uç noktalar ve örnek istekler `backend/README.md` içinde.

## Android uygulaması

```sh
cd android
./gradlew assembleDebug
./gradlew installDebug
```

Uygulama emülatörde varsayılan olarak `http://10.0.2.2:8080` adresindeki servise bağlanır.
USB ile bağlı telefon ve yerel servis için:

```sh
./scripts/android_baglan.sh [cihaz_seri]   # adb reverse tcp:8080 tcp:8080
cd android && ./gradlew -PakilliMarket.apiUrl=http://127.0.0.1:8080 installDebug
```

Başka bir sunucu için: `./gradlew -PakilliMarket.apiUrl=http://ADRES:8080 installDebug`.
Harita OpenStreetMap (osmdroid) tabanlı, arayüz Türkçe. Testler:
`./gradlew testDebugUnitTest` (sayı biçimi) ve
`ANDROID_SERIAL=emulator-5554 ./gradlew connectedDebugAndroidTest` (JSON ayrıştırma).

## QGIS eklentisi

```sh
./scripts/qgis_eklenti_kur.sh    # aktif QGIS profiline sembolik bağ
./scripts/qgis_eklenti_test.sh   # arayüzsüz test
```

Kurduktan sonra QGIS'te Eklentiler > Eklentileri Yönet ve Yükle > Yüklü altından
"Akıllı Market" eklentisini işaretleyin. Panelden kayıtlı PostGIS bağlantısı seçilir;
parametreler düzenlenir, hesaplama düğmeleri saklı yordamları çağırır.
