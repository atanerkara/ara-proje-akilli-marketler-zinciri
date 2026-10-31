-- graf kontrolleri ve örnek rota

\pset footer off

\echo '1. Boyut'
SELECT (SELECT count(*) FROM ag.kenar) AS kenar,
       (SELECT count(*) FROM ag.dugum) AS dugum;

\echo '2. Bölme uzunluğu korudu mu? (iki değer eşit olmalı, km)'
SELECT round((sum(ST_Length(y.geom::geography)) / 1000)::numeric, 3) AS yol_km,
       (SELECT round((sum(uzunluk_m) / 1000)::numeric, 3) FROM ag.kenar) AS kenar_km
FROM osm.yol y JOIN ag.yol_turu USING (highway);

\echo '3. Grafa girmeyen yol türleri (ag.yol_turu tablosunda yok)'
SELECT highway, count(*) FROM osm.yol LEFT JOIN ag.yol_turu t USING (highway)
WHERE t.highway IS NULL GROUP BY 1 ORDER BY 2 DESC;

\echo '4. Kenar uçları düğüm konumlarıyla aynı mı? (0 olmalı)'
SELECT count(*) AS hatali
FROM ag.kenar k
JOIN ag.dugum s ON s.id = k.source
JOIN ag.dugum t ON t.id = k.target
WHERE NOT ST_Equals(ST_StartPoint(k.geom), s.geom) OR NOT ST_Equals(ST_EndPoint(k.geom), t.geom);

\echo '5. Erişim ve yön'
SELECT count(*) FILTER (WHERE arac_ileri AND arac_geri)         AS arac_iki_yon,
       count(*) FILTER (WHERE arac_ileri <> arac_geri)          AS arac_tek_yon,
       count(*) FILTER (WHERE NOT arac_ileri AND NOT arac_geri) AS arac_kapali,
       count(*) FILTER (WHERE yaya)                             AS yaya_acik,
       count(*) FILTER (WHERE NOT yaya)                         AS yaya_kapali
FROM ag.kenar;

\echo '6. Bölge içindeki düğümlerin ana bileşende olma oranı (%)'
SELECT count(*) AS dugum,
       round(100.0 * count(*) FILTER (WHERE ana_yaya) / count(*), 1) AS ana_yaya,
       round(100.0 * count(*) FILTER (WHERE ana_arac) / nullif(count(bilesen_arac), 0), 1) AS ana_arac
FROM ag.dugum d, public.bolge b
WHERE ST_Within(d.geom, b.sinir);

\echo '7. Köprü/tünel: geometrisi kesişen ama ortak düğümü olmayan kenar çiftleri'
\echo '   (hepsi köprü/tünel/katman etiketli olmalı; değilse OSM verisinde bağlantı hatası var)'
SELECT count(*) AS kesisen_cift,
       count(*) FILTER (WHERE a.tags ?| array['bridge', 'tunnel', 'layer']
                           OR b.tags ?| array['bridge', 'tunnel', 'layer']) AS kopru_tunel_katman
FROM ag.kenar a
JOIN ag.kenar b ON a.id < b.id AND ST_Crosses(a.geom, b.geom)
WHERE a.source NOT IN (b.source, b.target) AND a.target NOT IN (b.source, b.target);

\echo '8. Örnek rota: bölgedeki birbirine en uzak iki market (ag.ornek_rota, QGIS''te bakılabilir)'
DROP TABLE IF EXISTS ag.ornek_rota;
CREATE TEMP TABLE uc AS
WITH m AS (
    SELECT m.osm_id, coalesce(m.brand, m.name) AS ad, m.geom
    FROM osm.market m, public.bolge b
    WHERE ST_Within(m.geom, b.sinir)
)
SELECT a.ad AS a_ad, b.ad AS b_ad,
       ST_Distance(a.geom::geography, b.geom::geography) AS kus_m,
       (SELECT id FROM ag.dugum WHERE ana_arac ORDER BY geom <-> a.geom LIMIT 1) AS a_arac,
       (SELECT id FROM ag.dugum WHERE ana_arac ORDER BY geom <-> b.geom LIMIT 1) AS b_arac,
       (SELECT id FROM ag.dugum WHERE ana_yaya ORDER BY geom <-> a.geom LIMIT 1) AS a_yaya,
       (SELECT id FROM ag.dugum WHERE ana_yaya ORDER BY geom <-> b.geom LIMIT 1) AS b_yaya
FROM m a, m b
WHERE a.osm_id < b.osm_id
ORDER BY kus_m DESC
LIMIT 1;

CREATE TABLE ag.ornek_rota AS
SELECT 'arac'::text AS tur, r.seq, k.id AS kenar_id, k.name, k.highway, k.uzunluk_m, r.cost AS sure_s, k.geom
FROM uc, pgr_dijkstra(
    'SELECT id, source, target, arac_sure_s AS cost, arac_sure_ters_s AS reverse_cost
     FROM ag.kenar WHERE arac_ileri OR arac_geri',
    uc.a_arac, uc.b_arac) r
JOIN ag.kenar k ON k.id = r.edge
UNION ALL
SELECT 'yaya', r.seq, k.id, k.name, k.highway, k.uzunluk_m, r.cost, k.geom
FROM uc, pgr_dijkstra(
    'SELECT id, source, target, yaya_sure_s AS cost, yaya_sure_s AS reverse_cost
     FROM ag.kenar WHERE yaya',
    uc.a_yaya, uc.b_yaya, directed => false) r
JOIN ag.kenar k ON k.id = r.edge;

SELECT a_ad, b_ad, round(kus_m) AS kus_ucusu_m FROM uc;

SELECT tur,
       count(*)                                        AS kenar,
       round((sum(uzunluk_m) / 1000)::numeric, 2)      AS km,
       round((sum(sure_s) / 60)::numeric, 1)           AS dakika,
       round((sum(uzunluk_m) / (SELECT kus_m FROM uc))::numeric, 2) AS dolanma_orani
FROM ag.ornek_rota
GROUP BY tur;
