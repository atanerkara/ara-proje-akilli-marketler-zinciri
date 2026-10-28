# Akıllı Marketler Zinciri

YTÜ Bilgisayar Mühendisliği BLM3010 projesi. Pilot bölgede (Beykoz) market hizmet alanlarını,
erişim/ihtiyaç durumunu ve tedarik rotalarını PostgreSQL + PostGIS + pgRouting içinde SQL ile
hesaplayan bir uygulama.

Bileşenler:

- `sql/`, `scripts/`, `config/`, `compose.yaml`: veritabanı, veri yükleme ve hesaplama betikleri

Hesaplamaların tamamı SQL/PL/pgSQL tarafında; istemciler sadece veritabanını çağırır.

## Gereksinimler

- Docker ve Docker Compose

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
