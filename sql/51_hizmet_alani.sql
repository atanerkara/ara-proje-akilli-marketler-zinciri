-- Voronoi hizmet alanları, nüfus ve yük

CREATE OR REPLACE PROCEDURE konum.hizmet_alani_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS konum.voronoi_market CASCADE;
CREATE TABLE konum.voronoi_market AS
SELECT m.id AS market_id, m.ad, m.tur, m.bolge_ici, m.geom,
       (SELECT d.ana_yaya FROM ag.dugum d
        WHERE d.bilesen_yaya IS NOT NULL
        ORDER BY d.geom <-> m.geom LIMIT 1) AS ayni_yaka
FROM public.market m
WHERE m.tur <> 'haric';

ALTER TABLE konum.voronoi_market ADD PRIMARY KEY (market_id);
COMMENT ON TABLE konum.voronoi_market IS 'Voronoi için market adayları; ayni_yaka=false olanlar karşı kıyı';

DROP TABLE IF EXISTS konum.mahalle_kara CASCADE;
CREATE TABLE konum.mahalle_kara AS
SELECT h.relation_id, h.ad, h.ilce, h.bolge_ici, h.nufus, h.yogunluk_km2,
       ST_Transform(h.geom, p.srid) AS geom_m,
       ST_Area(ST_Transform(h.geom, p.srid))  AS alan_m2
FROM nufus.mahalle h
CROSS JOIN (SELECT public.parametre_sayi('bolge_srid')::int AS srid) p
WHERE h.nufus IS NOT NULL
  AND (SELECT d.ana_yaya FROM ag.dugum d
       WHERE d.bilesen_yaya IS NOT NULL
       ORDER BY d.geom <-> ST_PointOnSurface(h.geom) LIMIT 1);
CREATE INDEX ON konum.mahalle_kara USING gist (geom_m);

DROP TABLE IF EXISTS konum.hizmet_alani CASCADE;
CREATE TABLE konum.hizmet_alani AS
WITH p AS (SELECT public.parametre_sayi('bolge_srid')::int AS srid),
kara AS (
    SELECT ST_Intersection(ST_Union(mk.geom_m), ST_Transform(b.tampon, p.srid)) AS g
    FROM konum.mahalle_kara mk, public.bolge b, p
    GROUP BY b.tampon, p.srid
),
uretec AS (
    SELECT vm.market_id, ST_Transform(vm.geom, p.srid) AS g
    FROM konum.voronoi_market vm, p
    WHERE vm.ayni_yaka
),
hucre AS (
    SELECT (x.d).path[1] AS hucre_id, (x.d).geom AS g
    FROM (SELECT ST_Dump(-- Voronoi metrik koordinatta hesaplanmalı
                     ST_VoronoiPolygons(
                         ST_Collect(u.g), 0,
                         ST_Expand(ST_Envelope(ST_Transform(b.tampon, p.srid)), 1000))) AS d
          FROM uretec u, public.bolge b, p
          GROUP BY b.tampon, p.srid) x
)
SELECT vm.market_id, vm.ad, vm.tur, vm.bolge_ici,
       count(*) OVER (PARTITION BY h.hucre_id)::int AS hucre_market,
       ST_Multi(ST_CollectionExtract(ST_Intersection(h.g, k.g), 3)) AS geom_m
FROM hucre h
JOIN uretec u ON ST_Contains(h.g, u.g)
JOIN konum.voronoi_market vm USING (market_id)
CROSS JOIN kara k;

ALTER TABLE konum.hizmet_alani ADD PRIMARY KEY (market_id);
CREATE INDEX ON konum.hizmet_alani USING gist (geom_m);

ALTER TABLE konum.hizmet_alani
    ADD COLUMN alan_km2        double precision,
    ADD COLUMN nufus           double precision,
    ADD COLUMN nufus_ilce_ici  double precision;

UPDATE konum.hizmet_alani SET alan_km2 = ST_Area(geom_m) / 1e6;

UPDATE konum.hizmet_alani ha SET
    nufus          = coalesce(x.nufus, 0) / ha.hucre_market,
    nufus_ilce_ici = coalesce(x.nufus_ilce_ici, 0) / ha.hucre_market
FROM (
    SELECT ha2.market_id,
           sum(mk.nufus * ST_Area(ST_Intersection(ha2.geom_m, mk.geom_m)) / mk.alan_m2) AS nufus,
           sum(mk.nufus * ST_Area(ST_Intersection(ha2.geom_m, mk.geom_m)) / mk.alan_m2)
               FILTER (WHERE mk.bolge_ici) AS nufus_ilce_ici
    FROM konum.hizmet_alani ha2
    JOIN konum.mahalle_kara mk ON ST_Intersects(ha2.geom_m, mk.geom_m)
    GROUP BY ha2.market_id
) x
WHERE x.market_id = ha.market_id;

ALTER TABLE konum.hizmet_alani
    ADD COLUMN yuk_orani  double precision,
    ADD COLUMN yuk        text;

WITH med AS (
    SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY nufus) AS m
    FROM konum.hizmet_alani WHERE bolge_ici
)
UPDATE konum.hizmet_alani ha SET
    yuk_orani = ha.nufus / med.m,
    yuk = CASE
        WHEN ha.nufus > med.m * public.parametre_sayi('konum_asiri_yuk_kat') THEN 'asiri'
        WHEN ha.nufus < med.m * public.parametre_sayi('konum_dusuk_yuk_kat') THEN 'dusuk'
        ELSE 'normal'
    END
FROM med;

ALTER TABLE konum.hizmet_alani ADD COLUMN geom geometry(MultiPolygon, 4326);
UPDATE konum.hizmet_alani SET geom = ST_Transform(geom_m, 4326);
CREATE INDEX ON konum.hizmet_alani USING gist (geom);

COMMENT ON TABLE konum.hizmet_alani IS
    'Voronoi hizmet alanı (karaya ve tampona kırpılmış), alan ağırlıklı nüfus, yük oranı (medyana göre)';
END $yordam$;
COMMENT ON PROCEDURE konum.hizmet_alani_hesapla() IS 'Voronoi hizmet alanları, market başına nüfus ve yük';

CALL konum.hizmet_alani_hesapla();
