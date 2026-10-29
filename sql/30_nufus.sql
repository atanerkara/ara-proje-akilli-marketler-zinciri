-- TÜİK mahalle nüfusu ve OSM mahalleleriyle eşleştirme

CREATE SCHEMA IF NOT EXISTS nufus;
COMMENT ON SCHEMA nufus IS 'nüfus verileri';

CREATE TEMP TABLE tuik_ham (yil text, duzey text, nufus text, bos text);
COPY tuik_ham FROM :'dosya' WITH (FORMAT csv, DELIMITER '|', QUOTE E'\x01');

DROP TABLE IF EXISTS nufus.tuik_mahalle CASCADE;

CREATE TABLE nufus.tuik_mahalle AS
SELECT
    p[5]::int                                   AS tuik_kod,
    p[1]                                        AS il,
    p[2]                                        AS ilce,
    p[3]                                        AS belediye,
    p[4]                                        AS mahalle,
    round(h.nufus::numeric)::int                AS nufus,
    (SELECT max(yil) FROM tuik_ham WHERE yil ~ '^\d{4}$')::int AS yil
FROM tuik_ham h,
     regexp_match(h.duzey, '^(.+)\((.+?)/(.+?) Bel\./(.+) Mah\.\)-(\d+)$') AS p
WHERE p IS NOT NULL;

ALTER TABLE nufus.tuik_mahalle ADD PRIMARY KEY (tuik_kod);

DO $$
DECLARE n int;
BEGIN
    SELECT count(*) INTO n FROM tuik_ham h
    WHERE h.nufus ~ '^\d' AND NOT EXISTS (
        SELECT 1 FROM nufus.tuik_mahalle t WHERE h.duzey LIKE '%-' || t.tuik_kod);
    IF n > 0 THEN
        RAISE EXCEPTION '% veri satırı ayrıştırılamadı (TÜİK biçimi değişmiş olabilir)', n;
    END IF;
END $$;

CREATE OR REPLACE FUNCTION nufus.ad_anahtar(p text)
RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT regexp_replace(
               regexp_replace(public.ad_normal(p), '\s+(mahallesi|mah\.?)$', ''),
               '[^a-z0-9]', '', 'g');
$$;

DROP TABLE IF EXISTS nufus.eslesme_elle;
CREATE TABLE nufus.eslesme_elle (
    relation_id bigint PRIMARY KEY,
    tuik_kod    int NOT NULL REFERENCES nufus.tuik_mahalle (tuik_kod),
    aciklama    text
);
\copy nufus.eslesme_elle FROM pstdin WITH (FORMAT csv, HEADER)

DROP TABLE IF EXISTS nufus.mahalle CASCADE;

CREATE TABLE nufus.mahalle AS
WITH osm_mahalle AS (
    SELECT m.relation_id, m.name AS ad, m.geom,
           (SELECT i.name FROM osm.sinir i
            WHERE i.admin_level = 6 AND ST_Within(ST_PointOnSurface(m.geom), i.geom)
            LIMIT 1) AS ilce
    FROM osm.sinir m
    WHERE m.admin_level = 8
)
SELECT
    o.relation_id,
    o.ad,
    o.ilce,
    coalesce(e.tuik_kod, t.tuik_kod)                         AS tuik_kod,
    CASE WHEN e.tuik_kod IS NOT NULL THEN 'elle'
         WHEN t.tuik_kod IS NOT NULL THEN 'ad'
    END                                                      AS eslesme,
    tt.nufus,
    ST_Within(ST_PointOnSurface(o.geom), b.sinir)            AS bolge_ici,
    ST_Area(ST_Transform(o.geom, public.parametre_sayi('bolge_srid')::int)) / 1e6 AS alan_km2,
    o.geom
FROM osm_mahalle o
CROSS JOIN public.bolge b
LEFT JOIN nufus.eslesme_elle e ON e.relation_id = o.relation_id
LEFT JOIN nufus.tuik_mahalle t
       ON e.relation_id IS NULL
      AND nufus.ad_anahtar(t.ilce)    = nufus.ad_anahtar(o.ilce)
      AND nufus.ad_anahtar(t.mahalle) = nufus.ad_anahtar(o.ad)
LEFT JOIN nufus.tuik_mahalle tt ON tt.tuik_kod = coalesce(e.tuik_kod, t.tuik_kod);

ALTER TABLE nufus.mahalle ADD PRIMARY KEY (relation_id);
ALTER TABLE nufus.mahalle ADD COLUMN yogunluk_km2 double precision
    GENERATED ALWAYS AS (nufus / nullif(alan_km2, 0)) STORED;
CREATE INDEX ON nufus.mahalle USING gist (geom);

COMMENT ON TABLE nufus.tuik_mahalle IS 'TÜİK mahalle nüfusları';
COMMENT ON TABLE nufus.mahalle IS 'OSM mahalle sınırı, ilçe ve TÜİK nüfusu';
