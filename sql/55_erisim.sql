-- yol ağı üzerinden markete erişim

CREATE OR REPLACE FUNCTION konum.markete_uzaklik(kip text, sadece_super boolean)
RETURNS TABLE (dugum bigint, maliyet double precision)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    kenar text;
    filtre text := CASE WHEN sadece_super THEN $f$ WHERE tur = 'super'$f$ ELSE '' END;
BEGIN
    IF kip = 'yaya' THEN
        kenar := format($q$
            SELECT id, source, target, cost, reverse_cost FROM konum.yaya_kenar_m
            UNION ALL
            SELECT -market_id, 0, dugum_yaya, dugum_yaya_m, dugum_yaya_m
            FROM konum.market_yaya %s$q$, filtre);
        RETURN QUERY SELECT dd.node, dd.agg_cost
            FROM pgr_drivingDistance(kenar, 0, 1e9, directed => false) dd
            WHERE dd.node <> 0;
    ELSIF kip = 'arac' THEN
        kenar := format($q$
            SELECT id, source, target, arac_sure_ters_s AS cost, arac_sure_s AS reverse_cost
            FROM ag.kenar
            UNION ALL
            SELECT -mm.market_id, 0, m.dugum_arac, 0, -1
            FROM konum.market_yaya mm JOIN public.market m ON m.id = mm.market_id %s$q$,
            replace(filtre, 'tur', 'mm.tur'));
        RETURN QUERY SELECT dd.node, dd.agg_cost
            FROM pgr_drivingDistance(kenar, 0, 1e9, directed => true) dd
            WHERE dd.node <> 0;
    ELSE
        RAISE EXCEPTION 'kip yaya ya da arac olmalı: %', kip;
    END IF;
END $$;

-- nüfusu yerleşim yollarının uzunluğuna göre parçalara dağıtıyoruz
CREATE OR REPLACE PROCEDURE konum.erisim_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS konum.dugum_erisim CASCADE;
CREATE TABLE konum.dugum_erisim AS
SELECT d.id AS dugum,
       y1.maliyet AS yaya_market_m,  y2.maliyet AS yaya_super_m,
       a1.maliyet AS arac_market_s,  a2.maliyet AS arac_super_s
FROM ag.dugum d
LEFT JOIN konum.markete_uzaklik('yaya', false) y1 ON y1.dugum = d.id
LEFT JOIN konum.markete_uzaklik('yaya', true)  y2 ON y2.dugum = d.id
LEFT JOIN konum.markete_uzaklik('arac', false) a1 ON a1.dugum = d.id
LEFT JOIN konum.markete_uzaklik('arac', true)  a2 ON a2.dugum = d.id;
ALTER TABLE konum.dugum_erisim ADD PRIMARY KEY (dugum);
COMMENT ON TABLE konum.dugum_erisim IS
    'Düğümden en yakın (süper) markete yaya mesafesi (m) ve araç süresi (sn); NULL = ulaşılamıyor';

DROP TABLE IF EXISTS konum.yerlesim_yol CASCADE;
CREATE TABLE konum.yerlesim_yol AS
SELECT k.id AS kenar_id, ST_Transform(k.geom, p.srid) AS geom_m
FROM ag.kenar k
CROSS JOIN (SELECT public.parametre_sayi('bolge_srid')::int AS srid,
                   string_to_array(public.parametre_metin('konum_yerlesim_yol_turleri'), ',') AS yol_turleri) p
JOIN public.bolge b ON ST_Intersects(k.geom, b.sinir)
WHERE k.highway = ANY (p.yol_turleri);
CREATE INDEX ON konum.yerlesim_yol USING gist (geom_m);
ANALYZE konum.yerlesim_yol;

DROP TABLE IF EXISTS konum.erisim_parca CASCADE;
CREATE TABLE konum.erisim_parca AS
WITH p AS (
    SELECT public.parametre_sayi('bolge_srid')::int AS srid,
           public.parametre_sayi('konum_izgara_m') AS izgara_m
),
hucre AS (
    SELECT g.i, g.j, g.geom
    FROM public.bolge b, p, ST_SquareGrid(p.izgara_m, ST_Transform(b.sinir, p.srid)) g
),
parca AS (
    SELECT h.i, h.j, mk.relation_id, mk.ad AS mahalle, mk.nufus AS mahalle_nufus, mk.yogunluk_km2,
           ST_Multi(ST_CollectionExtract(ST_Intersection(h.geom, mk.geom_m), 3)) AS geom_m
    FROM hucre h
    JOIN konum.mahalle_kara mk ON mk.bolge_ici AND ST_Intersects(h.geom, mk.geom_m)
)
SELECT row_number() OVER (ORDER BY pa.relation_id, pa.i, pa.j)::int AS parca_id,
       pa.i, pa.j, pa.relation_id, pa.mahalle, pa.mahalle_nufus, pa.yogunluk_km2, pa.geom_m,
       ST_Area(pa.geom_m) AS alan_m2,
       coalesce(y.yol_m, 0) AS yol_m,
       y.yol_merkez
FROM parca pa
LEFT JOIN LATERAL (
    SELECT sum(ST_Length(ST_Intersection(yol.geom_m, pa.geom_m))) AS yol_m,
           ST_Centroid(ST_Collect(ST_Intersection(yol.geom_m, pa.geom_m))) AS yol_merkez
    FROM konum.yerlesim_yol yol WHERE ST_Intersects(yol.geom_m, pa.geom_m)
) y ON true
WHERE NOT ST_IsEmpty(pa.geom_m);

ALTER TABLE konum.erisim_parca ADD PRIMARY KEY (parca_id);
CREATE INDEX ON konum.erisim_parca USING gist (geom_m);

ALTER TABLE konum.erisim_parca ADD COLUMN nufus double precision;
UPDATE konum.erisim_parca ep SET nufus = CASE
        WHEN t.yol_m > 0 THEN ep.mahalle_nufus * ep.yol_m / t.yol_m
        ELSE ep.mahalle_nufus * ep.alan_m2 / t.alan_m2 END
FROM (SELECT relation_id, sum(yol_m) AS yol_m, sum(alan_m2) AS alan_m2
      FROM konum.erisim_parca GROUP BY relation_id) t
WHERE t.relation_id = ep.relation_id;

ALTER TABLE konum.erisim_parca
    ADD COLUMN seyrek          boolean,
    ADD COLUMN dugum_yaya      bigint,
    ADD COLUMN dugum_arac      bigint,
    ADD COLUMN market_mesafe   double precision,
    ADD COLUMN super_mesafe    double precision,
    ADD COLUMN mini_erisim     boolean,
    ADD COLUMN super_erisim    boolean;

UPDATE konum.erisim_parca ep SET
    seyrek = ep.yogunluk_km2 < public.parametre_sayi('konum_seyrek_yogunluk_km2'),
    dugum_yaya = (SELECT d.id FROM ag.dugum d WHERE d.ana_yaya
                  ORDER BY d.geom <-> x.nokta LIMIT 1),
    dugum_arac = (SELECT d.id FROM ag.dugum d WHERE d.ana_arac
                  ORDER BY d.geom <-> x.nokta LIMIT 1)
FROM (SELECT parca_id,
             ST_Transform(coalesce(yol_merkez, ST_PointOnSurface(geom_m)), 4326) AS nokta
      FROM konum.erisim_parca) x
WHERE x.parca_id = ep.parca_id;

UPDATE konum.erisim_parca ep SET
    market_mesafe = CASE WHEN ep.seyrek THEN da.arac_market_s / 60 ELSE dy.yaya_market_m END,
    super_mesafe  = CASE WHEN ep.seyrek THEN da.arac_super_s  / 60 ELSE dy.yaya_super_m  END
FROM konum.dugum_erisim dy, konum.dugum_erisim da
WHERE dy.dugum = ep.dugum_yaya AND da.dugum = ep.dugum_arac;

UPDATE konum.erisim_parca SET
    mini_erisim  = coalesce(market_mesafe <= CASE WHEN seyrek THEN public.parametre_sayi('konum_mini_arac_dk')
                                                  ELSE public.parametre_sayi('konum_mini_yuru_m') END, false),
    super_erisim = coalesce(super_mesafe  <= CASE WHEN seyrek THEN public.parametre_sayi('konum_super_arac_dk')
                                                  ELSE public.parametre_sayi('konum_super_yuru_m') END, false);

ALTER TABLE konum.erisim_parca DROP COLUMN yol_merkez;
ALTER TABLE konum.erisim_parca ADD COLUMN geom geometry(MultiPolygon, 4326);
UPDATE konum.erisim_parca SET geom = ST_Transform(geom_m, 4326);
CREATE INDEX ON konum.erisim_parca USING gist (geom);

COMMENT ON TABLE konum.erisim_parca IS
    'Izgara hücresi ∩ mahalle; yerleşim yoluna göre nüfus; yoğunda yürüme (m), seyrekte araç (dk) erişimi';
END $yordam$;
COMMENT ON PROCEDURE konum.erisim_hesapla() IS 'Yol ağı üzerinden erişim, ızgara parçaları ve nüfus';

CALL konum.erisim_hesapla();
