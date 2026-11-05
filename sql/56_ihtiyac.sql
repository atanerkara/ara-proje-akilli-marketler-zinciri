-- market ihtiyacı olan bölgeler ve önerilen konumlar

CREATE OR REPLACE PROCEDURE konum.ihtiyac_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS konum.ihtiyac_parca CASCADE;
CREATE TABLE konum.ihtiyac_parca AS
WITH acik AS (
    SELECT parca_id, nufus, geom_m,
           CASE WHEN NOT super_erisim THEN 'super' ELSE 'mini' END AS tur
    FROM konum.erisim_parca
    WHERE nufus > 0 AND (NOT super_erisim OR NOT mini_erisim)
)
SELECT a.parca_id, a.tur, a.nufus, a.geom_m,
       ST_ClusterDBSCAN(a.geom_m, 0, 1) OVER (PARTITION BY a.tur) AS kume
FROM acik a;

DROP TABLE IF EXISTS konum.ihtiyac_bolge CASCADE;
CREATE TABLE konum.ihtiyac_bolge AS
WITH med AS (
    SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY nufus) AS m
    FROM konum.hizmet_alani WHERE bolge_ici
),
b AS (
    SELECT tur, kume, count(*) AS parca_sayisi, sum(nufus) AS nufus,
           ST_Multi(ST_Union(geom_m)) AS geom_m
    FROM konum.ihtiyac_parca GROUP BY tur, kume
)
SELECT row_number() OVER (ORDER BY b.tur DESC, b.nufus DESC)::int AS bolge_id,
       b.tur, b.kume, b.parca_sayisi, b.nufus, ST_Area(b.geom_m) / 1e6 AS alan_km2,
       CASE WHEN b.nufus < med.m * public.parametre_sayi('konum_ihtiyac_min_kat') THEN 0
            ELSE least(b.parca_sayisi, greatest(1, round(b.nufus / med.m)))::int
       END AS gereken_market,
       b.geom_m
FROM b CROSS JOIN med;

ALTER TABLE konum.ihtiyac_bolge ADD PRIMARY KEY (bolge_id);
ALTER TABLE konum.ihtiyac_parca ADD COLUMN bolge_id int;
UPDATE konum.ihtiyac_parca ip SET bolge_id = ib.bolge_id
FROM konum.ihtiyac_bolge ib WHERE ib.tur = ip.tur AND ib.kume = ip.kume;

ALTER TABLE konum.ihtiyac_bolge
    ADD COLUMN mahalleler text,
    ADD COLUMN geom geometry(MultiPolygon, 4326);
UPDATE konum.ihtiyac_bolge ib SET
    mahalleler = (SELECT string_agg(x.mahalle, ', ' ORDER BY x.n DESC)
                  FROM (SELECT ep.mahalle, sum(ep.nufus) AS n
                        FROM konum.ihtiyac_parca ip JOIN konum.erisim_parca ep USING (parca_id)
                        WHERE ip.bolge_id = ib.bolge_id GROUP BY ep.mahalle) x),
    geom = ST_Transform(ib.geom_m, 4326);
CREATE INDEX ON konum.ihtiyac_bolge USING gist (geom);

COMMENT ON TABLE konum.ihtiyac_bolge IS
    'Erişimi olmayan bitişik parçalar; tur: gereken market (super | mini); gereken_market: sayı (0 = nüfus az)';

DROP TABLE IF EXISTS konum.ihtiyac_oneri CASCADE;
CREATE TABLE konum.ihtiyac_oneri AS
WITH alt AS (
    SELECT ib.bolge_id, ib.tur, k.parca_id, k.nufus, k.merkez, k.alt_kume
    FROM konum.ihtiyac_bolge ib
    CROSS JOIN LATERAL (
        SELECT ip.parca_id, ip.nufus, ST_Centroid(ip.geom_m) AS merkez,
               ST_ClusterKMeans(ST_Centroid(ip.geom_m), ib.gereken_market) OVER () AS alt_kume
        FROM konum.ihtiyac_parca ip WHERE ip.bolge_id = ib.bolge_id
    ) k
    WHERE ib.gereken_market > 0
),
merkez AS (
    SELECT bolge_id, tur, alt_kume, sum(nufus) AS nufus, count(*) AS parca_sayisi,
           ST_SetSRID(ST_MakePoint(sum(ST_X(merkez) * nufus) / sum(nufus),
                                   sum(ST_Y(merkez) * nufus) / sum(nufus)),
                      public.parametre_sayi('bolge_srid')::int) AS merkez_m
    FROM alt GROUP BY bolge_id, tur, alt_kume
)
SELECT row_number() OVER (ORDER BY m.bolge_id, m.nufus DESC)::int AS oneri_id,
       m.bolge_id, m.tur, m.alt_kume, m.parca_sayisi, m.nufus,
       d.id AS dugum, d.geom
FROM merkez m
CROSS JOIN LATERAL (
    SELECT dd.id, dd.geom FROM ag.dugum dd
    WHERE dd.ana_yaya AND dd.ana_arac
    ORDER BY dd.geom <-> ST_Transform(m.merkez_m, 4326) LIMIT 1
) d;

ALTER TABLE konum.ihtiyac_oneri ADD PRIMARY KEY (oneri_id);
COMMENT ON TABLE konum.ihtiyac_oneri IS
    'Yeni market önerisi: ihtiyaç bölgesinin alt bölgesi (k-means), nüfus ağırlıklı merkeze en yakın düğüm';
END $yordam$;
COMMENT ON PROCEDURE konum.ihtiyac_hesapla() IS 'Market ihtiyacı olan bölgeler ve önerilen konumlar';

CALL konum.ihtiyac_hesapla();
