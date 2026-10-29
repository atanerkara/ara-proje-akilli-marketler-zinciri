-- kapatma ve genişletme adayları

CREATE OR REPLACE VIEW konum.yaya_kenar_m AS
SELECT id, source, target,
       CASE WHEN yaya_sure_s >= 0 THEN uzunluk_m ELSE -1 END AS cost,
       CASE WHEN yaya_sure_s >= 0 THEN uzunluk_m ELSE -1 END AS reverse_cost
FROM ag.kenar;
COMMENT ON VIEW konum.yaya_kenar_m IS 'Yaya ağı, maliyet metre (pgRouting edges_sql için)';

CREATE OR REPLACE FUNCTION konum.kapatma_sec()
RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    a record;
BEGIN
    UPDATE konum.kapatma_aday
    SET kapat_oneri = false, kalan_alternatif_id = NULL, kalan_alternatif_yeni_yuk_orani = NULL;
    FOR a IN SELECT market_id FROM konum.kapatma_aday ORDER BY nufus, market_id LOOP
        IF EXISTS (
               SELECT 1 FROM konum.kapatma_komsu kk
               WHERE kk.market_id = a.market_id
                 AND NOT EXISTS (SELECT 1 FROM konum.kapatma_aday x
                                 WHERE x.market_id = kk.komsu_id AND x.kapat_oneri))
           AND NOT EXISTS (
               SELECT 1 FROM konum.kapatma_aday y
               JOIN konum.kapatma_komsu ky ON ky.market_id = y.market_id AND ky.komsu_id = a.market_id
               WHERE y.kapat_oneri
                 AND NOT EXISTS (SELECT 1 FROM konum.kapatma_komsu kz
                                 WHERE kz.market_id = y.market_id AND kz.komsu_id <> a.market_id
                                   AND NOT EXISTS (SELECT 1 FROM konum.kapatma_aday z
                                                   WHERE z.market_id = kz.komsu_id AND z.kapat_oneri)))
        THEN
            UPDATE konum.kapatma_aday SET kapat_oneri = true WHERE market_id = a.market_id;
        END IF;
    END LOOP;

    UPDATE konum.kapatma_aday ka SET kalan_alternatif_id = (
        SELECT kk.komsu_id FROM konum.kapatma_komsu kk
        WHERE kk.market_id = ka.market_id
          AND NOT EXISTS (SELECT 1 FROM konum.kapatma_aday x
                          WHERE x.market_id = kk.komsu_id AND x.kapat_oneri)
        ORDER BY kk.yuru_m LIMIT 1)
    WHERE ka.kapat_oneri;

    UPDATE konum.kapatma_aday ka SET kalan_alternatif_yeni_yuk_orani = (
        SELECT (ha.nufus + sum(y.nufus)) / ha.nufus * ha.yuk_orani
        FROM konum.kapatma_aday y
        JOIN konum.hizmet_alani ha ON ha.market_id = y.kalan_alternatif_id
        WHERE y.kalan_alternatif_id = ka.kalan_alternatif_id
        GROUP BY ha.nufus, ha.yuk_orani)
    WHERE ka.kapat_oneri;
END $$;

CREATE OR REPLACE PROCEDURE konum.kapatma_genisletme_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
CREATE OR REPLACE VIEW konum.market_yaya AS
SELECT ha.market_id, ha.ad, ha.tur, ha.bolge_ici, ha.nufus, ha.yuk, ha.yuk_orani,
       m.dugum_yaya, m.dugum_yaya_m, m.geom
FROM konum.hizmet_alani ha
JOIN public.market m ON m.id = ha.market_id;

DROP TABLE IF EXISTS konum.kapatma_aday CASCADE;
CREATE TABLE konum.kapatma_aday AS
WITH p AS (SELECT public.parametre_sayi('konum_kapatma_komsu_m') AS komsu_m),
dusuk AS (
    SELECT * FROM konum.market_yaya WHERE bolge_ici AND yuk = 'dusuk'
),
erisim AS (
    SELECT dd.start_vid, dd.node, dd.agg_cost
    FROM p, pgr_drivingDistance(
        'SELECT * FROM konum.yaya_kenar_m',
        (SELECT array_agg(DISTINCT dugum_yaya) FROM dusuk),
        p.komsu_m, directed => false) dd
),
komsu AS (
    SELECT d.market_id,
           k.market_id AS alternatif_id, k.ad AS alternatif_ad,
           d.dugum_yaya_m + e.agg_cost + k.dugum_yaya_m AS yuru_m,
           ST_Distance(d.geom::geography, k.geom::geography) AS kus_m,
           row_number() OVER (PARTITION BY d.market_id
                              ORDER BY d.dugum_yaya_m + e.agg_cost + k.dugum_yaya_m) AS sira
    FROM dusuk d
    JOIN erisim e ON e.start_vid = d.dugum_yaya
    JOIN konum.market_yaya k ON k.dugum_yaya = e.node
                            AND k.tur = d.tur AND k.market_id <> d.market_id
    CROSS JOIN p
    WHERE d.dugum_yaya_m + e.agg_cost + k.dugum_yaya_m <= p.komsu_m
)
SELECT d.market_id, d.ad, d.tur, d.nufus, d.yuk_orani,
       k.alternatif_id, k.alternatif_ad, k.yuru_m AS alternatif_yuru_m, k.kus_m AS alternatif_kus_m,
       d.geom
FROM dusuk d
JOIN komsu k ON k.market_id = d.market_id AND k.sira = 1;

ALTER TABLE konum.kapatma_aday ADD PRIMARY KEY (market_id);

ALTER TABLE konum.kapatma_aday ADD COLUMN alternatif_de_aday boolean;
UPDATE konum.kapatma_aday ka
SET alternatif_de_aday = EXISTS (SELECT 1 FROM konum.kapatma_aday x WHERE x.market_id = ka.alternatif_id);

COMMENT ON TABLE konum.kapatma_aday IS
    'Kapatma adayı: düşük yük + yürüyerek konum_kapatma_komsu_m içinde aynı türden market (en yakını)';

DROP TABLE IF EXISTS konum.kapatma_komsu CASCADE;
CREATE TABLE konum.kapatma_komsu AS
WITH p AS (SELECT public.parametre_sayi('konum_kapatma_komsu_m') AS komsu_m),
erisim AS (
    SELECT dd.start_vid, dd.node, dd.agg_cost
    FROM p, pgr_drivingDistance(
        'SELECT * FROM konum.yaya_kenar_m',
        (SELECT array_agg(DISTINCT m.dugum_yaya)
         FROM konum.kapatma_aday ka JOIN public.market m ON m.id = ka.market_id),
        p.komsu_m, directed => false) dd
)
SELECT ka.market_id, k.market_id AS komsu_id,
       d.dugum_yaya_m + e.agg_cost + k.dugum_yaya_m AS yuru_m
FROM konum.kapatma_aday ka
JOIN konum.market_yaya d ON d.market_id = ka.market_id
JOIN erisim e ON e.start_vid = d.dugum_yaya
JOIN konum.market_yaya k ON k.dugum_yaya = e.node AND k.tur = d.tur AND k.market_id <> d.market_id
CROSS JOIN p
WHERE d.dugum_yaya_m + e.agg_cost + k.dugum_yaya_m <= p.komsu_m;

ALTER TABLE konum.kapatma_aday
    ADD COLUMN kapat_oneri boolean,
    ADD COLUMN kalan_alternatif_id integer,
    ADD COLUMN kalan_alternatif_yeni_yuk_orani double precision;
PERFORM konum.kapatma_sec();

DROP TABLE IF EXISTS konum.genisletme_aday CASCADE;
CREATE TABLE konum.genisletme_aday AS
WITH aday AS (
    SELECT * FROM konum.market_yaya WHERE bolge_ici AND tur = 'mini' AND yuk = 'asiri'
),
super AS (
    SELECT * FROM konum.market_yaya WHERE tur = 'super'
),
mesafe AS (
    SELECT dc.start_vid, dc.end_vid, dc.agg_cost
    FROM pgr_dijkstraCost(
        'SELECT * FROM konum.yaya_kenar_m',
        (SELECT array_agg(DISTINCT dugum_yaya) FROM aday),
        (SELECT array_agg(DISTINCT dugum_yaya) FROM super),
        directed => false) dc
),
en_yakin AS (
    SELECT DISTINCT ON (a.market_id)
           a.market_id, s.market_id AS super_id, s.ad AS super_ad,
           a.dugum_yaya_m + coalesce(ms.agg_cost, 0) + s.dugum_yaya_m AS super_yuru_m
    FROM aday a
    JOIN super s ON true
    LEFT JOIN mesafe ms ON ms.start_vid = a.dugum_yaya AND ms.end_vid = s.dugum_yaya
    WHERE ms.agg_cost IS NOT NULL OR a.dugum_yaya = s.dugum_yaya
    ORDER BY a.market_id, a.dugum_yaya_m + coalesce(ms.agg_cost, 0) + s.dugum_yaya_m
)
SELECT a.market_id, a.ad, a.nufus, a.yuk_orani, ha.alan_km2,
       e.super_id AS en_yakin_super_id, e.super_ad AS en_yakin_super_ad,
       e.super_yuru_m AS en_yakin_super_yuru_m,
       e.super_yuru_m <= public.parametre_sayi('konum_super_yuru_m') AS super_erisimde,
       a.geom
FROM aday a
JOIN konum.hizmet_alani ha USING (market_id)
LEFT JOIN en_yakin e USING (market_id);

ALTER TABLE konum.genisletme_aday ADD PRIMARY KEY (market_id);
COMMENT ON TABLE konum.genisletme_aday IS
    'genişletme adayı mini market ve en yakın süper markete yürüme mesafesi';
END $yordam$;
COMMENT ON PROCEDURE konum.kapatma_genisletme_hesapla() IS 'Kapatma ve genişletme adayları';

CALL konum.kapatma_genisletme_hesapla();
