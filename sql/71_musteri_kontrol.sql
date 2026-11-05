-- müşteri kontrolleri

\pset footer off

DROP TABLE IF EXISTS pg_temp.ornek;
CREATE TEMP TABLE ornek AS
WITH p AS (
    (SELECT 'kalabalık' AS grup, ST_Transform(ST_Centroid(geom_m), 4326) AS g
     FROM konum.erisim_parca WHERE nufus > 0 ORDER BY nufus DESC LIMIT 5)
    UNION ALL
    (SELECT 'seyrek', ST_Transform(ST_Centroid(geom_m), 4326)
     FROM konum.erisim_parca WHERE nufus > 0 AND seyrek ORDER BY yogunluk_km2, parca_id LIMIT 5)
)
SELECT row_number() OVER ()::int AS no, grup, ST_X(g) AS lon, ST_Y(g) AS lat, g FROM p;

DROP TABLE IF EXISTS pg_temp.sonuc;
CREATE TEMP TABLE sonuc AS
SELECT o.no, o.grup, k.kip, t.tur AS istenen, e.*, o.g
FROM ornek o
CROSS JOIN (VALUES ('yaya'), ('arac')) k(kip)
CROSS JOIN (VALUES ('mini'), ('super')) t(tur)
CROSS JOIN LATERAL musteri.en_yakin_market(o.lon, o.lat, k.kip, t.tur, 1) e;

\echo '1. Marketler: yürüyerek gidilemeyen (karşı kıyı) sayısı'
SELECT count(*) AS market, count(*) FILTER (WHERE dugum_yaya IS NULL) AS yuruyerek_gidilemez FROM musteri.market;

\echo '2. Örnek noktalar için en yakın mini / süper market (yaya ve araç)'
SELECT no, grup, kip, istenen, coalesce(ad, '(isimsiz)') AS market, round(mesafe_m) AS m,
       round((sure_s / 60)::numeric, 1) AS dk, round(kus_ucusu_m) AS kus_m
FROM sonuc ORDER BY no, kip DESC, istenen;

\echo '3. Tutarlılık (hepsi 0 beklenir)'
SELECT count(*) FILTER (WHERE mesafe_m < kus_ucusu_m - 1) AS kus_ucusundan_kisa,
       count(*) FILTER (WHERE abs(ST_Length(rota_geom::geography) - mesafe_m) > 1) AS geometri_uzunlugu_farkli,
       count(*) FILTER (WHERE NOT ST_DWithin(ST_StartPoint(rota_geom)::geography, g::geography, 0.01)) AS baslangic_yanlis,
       count(*) FILTER (WHERE NOT ST_DWithin(ST_EndPoint(rota_geom)::geography, market_geom::geography, 0.01)) AS bitis_yanlis,
       count(*) FILTER (WHERE istenen = 'super' AND market_tur <> 'super') AS tur_yanlis,
       count(*) FILTER (WHERE istenen = 'mini' AND mesafe_m > (SELECT s2.mesafe_m FROM sonuc s2 WHERE s2.no = sonuc.no AND s2.kip = sonuc.kip AND s2.istenen = 'super') + 1e-6) AS mini_superden_uzak,
       count(*) FILTER (WHERE kip = 'yaya' AND market_id IN (SELECT market_id FROM musteri.market WHERE dugum_yaya IS NULL)) AS karsi_kiyiya_yurume
FROM sonuc;

\echo '4. Sıralama: adet = 5 ile ilk 5 market, mesafeye (yaya) göre artan olmalı (0 beklenir)'
SELECT count(*) AS sira_hatasi FROM (
    SELECT o.no, e.mesafe_m, lag(e.mesafe_m) OVER (PARTITION BY o.no ORDER BY e.sira) AS onceki
    FROM ornek o CROSS JOIN LATERAL musteri.en_yakin_market(o.lon, o.lat, 'yaya', NULL, 5) e
) x WHERE mesafe_m < onceki - 1e-6;

\echo '5. Yol ağından uzak nokta hata vermeli'
DO $$
BEGIN
    PERFORM * FROM musteri.en_yakin_market(0, 0, 'yaya');
    RAISE WARNING 'HATA: uzak nokta kabul edildi';
EXCEPTION WHEN SQLSTATE 'AM001' THEN
    RAISE WARNING 'tamam (beklenen hata): %', SQLERRM;
END $$;

\echo '6. Örnek rota adımları (1. nokta, araçla en yakın süper market)'
SELECT r.adim, r.yol_adi, round(r.mesafe_m) AS m, round(r.sure_s) AS sn
FROM sonuc s CROSS JOIN LATERAL musteri.rota_adim(ST_X(s.g), ST_Y(s.g), s.market_id, 'arac') r
WHERE s.no = 1 AND s.kip = 'arac' AND s.istenen = 'super'
ORDER BY r.adim;
