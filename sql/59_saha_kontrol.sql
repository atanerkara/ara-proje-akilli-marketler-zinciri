-- saha kontrol listesi (isteğe bağlı)

CREATE SCHEMA IF NOT EXISTS saha;
COMMENT ON SCHEMA saha IS 'saha kontrol listesi';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('saha_alan_min_nufus', '100',
     'Saha kontrol listesine girecek marketsiz alanın en az nüfusu (kişi); daha küçük alanlar listelenmez')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE PROCEDURE saha.kontrol_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
IF public.parametre_metin('market_kaynak') <> 'osm' THEN
    RAISE WARNING 'market_kaynak = %: marketsiz alanlar bu kaynağa göre; OSM eksiklerini görmek için ''osm'' olmalı',
        public.parametre_metin('market_kaynak');
END IF;

DROP TABLE IF EXISTS saha.kontrol_nokta CASCADE;
CREATE TABLE saha.kontrol_nokta (
    nokta_id      serial PRIMARY KEY,
    kontrol       text NOT NULL,
    mahalle       text,
    osm_id        text,
    market_id     integer,
    overture_id   text,
    ad            text,
    marka         text,
    tur           text,
    kategori      text,
    overture_guven double precision,
    geom          geometry(Point, 4326)
);

INSERT INTO saha.kontrol_nokta (kontrol, osm_id, market_id, ad, marka, tur, kategori, geom)
SELECT 'yalniz_osm', lower(m.osm_type) || m.osm_id, m.id, m.ad, m.marka, m.tur, m.shop, m.geom
FROM public.market m
WHERE m.kaynak = 'osm' AND m.bolge_ici AND m.tur <> 'haric';

IF to_regclass('overture.market') IS NOT NULL THEN
    UPDATE saha.kontrol_nokta k SET kontrol = 'iki_kaynak'
    WHERE EXISTS (SELECT 1 FROM overture.market o WHERE o.osm_market_id = k.market_id);

    INSERT INTO saha.kontrol_nokta (kontrol, overture_id, ad, marka, tur, kategori, overture_guven, geom)
    SELECT 'overture_yeni', o.overture_id, o.ad, o.marka, o.kural_tur, o.kategori, o.guven, o.geom
    FROM overture.market o
    WHERE o.bolge_ici AND o.eslesme IS NULL;
END IF;

UPDATE saha.kontrol_nokta k SET mahalle = mh.ad
FROM nufus.mahalle mh
WHERE mh.bolge_ici AND ST_Intersects(mh.geom, k.geom);
CREATE INDEX ON saha.kontrol_nokta USING gist (geom);

DROP TABLE IF EXISTS saha.kontrol_alan CASCADE;
CREATE TABLE saha.kontrol_alan AS
WITH p AS (
    SELECT parca_id, mahalle, nufus, geom_m,
           ST_ClusterDBSCAN(geom_m, 0, 1) OVER (PARTITION BY mahalle) AS kume
    FROM konum.erisim_parca
    WHERE nufus > 0 AND NOT mini_erisim
),
a AS (
    SELECT mahalle, kume, count(*) AS parca_sayisi, sum(nufus) AS nufus,
           ST_Multi(ST_Union(geom_m)) AS geom_m
    FROM p GROUP BY mahalle, kume
)
SELECT row_number() OVER (ORDER BY a.nufus DESC)::int AS alan_id,
       a.mahalle, a.parca_sayisi, round(a.nufus)::int AS nufus, ST_Area(a.geom_m) / 1e6 AS alan_km2,
       ST_Transform(a.geom_m, 4326)::geometry(MultiPolygon, 4326) AS geom
FROM a
WHERE a.nufus >= public.parametre_sayi('saha_alan_min_nufus');
ALTER TABLE saha.kontrol_alan ADD PRIMARY KEY (alan_id);
CREATE INDEX ON saha.kontrol_alan USING gist (geom);

DROP TABLE IF EXISTS saha.mahalle_ozet CASCADE;
CREATE TABLE saha.mahalle_ozet AS
SELECT row_number() OVER (ORDER BY x.olasi_fark DESC, x.nufus DESC)::int AS oncelik, x.*
FROM (
    SELECT mh.ad AS mahalle, mh.nufus, round(mh.yogunluk_km2)::int AS yogunluk_km2,
           count(*) FILTER (WHERE k.kontrol IN ('yalniz_osm', 'iki_kaynak')) AS osm_market,
           count(*) FILTER (WHERE k.kontrol = 'iki_kaynak')    AS iki_kaynak,
           count(*) FILTER (WHERE k.kontrol = 'yalniz_osm')    AS yalniz_osm,
           count(*) FILTER (WHERE k.kontrol = 'overture_yeni') AS overture_yeni,
           (SELECT count(*) FROM saha.kontrol_alan a WHERE a.mahalle = mh.ad) AS marketsiz_alan,
           coalesce((SELECT sum(a.nufus) FROM saha.kontrol_alan a WHERE a.mahalle = mh.ad), 0)::int
               AS marketsiz_nufus,
           count(*) FILTER (WHERE k.kontrol IN ('yalniz_osm', 'overture_yeni'))
               + (SELECT count(*) FROM saha.kontrol_alan a WHERE a.mahalle = mh.ad) AS olasi_fark
    FROM nufus.mahalle mh
    LEFT JOIN saha.kontrol_nokta k ON k.mahalle = mh.ad
    WHERE mh.bolge_ici
    GROUP BY mh.ad, mh.nufus, mh.yogunluk_km2
) x;
END $yordam$;
COMMENT ON PROCEDURE saha.kontrol_hesapla() IS 'Saha gözlemi kontrol listesi';

CALL saha.kontrol_hesapla();
