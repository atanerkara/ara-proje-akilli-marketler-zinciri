-- hizmet alanı kontrolleri

\pset footer off

\echo '1. Voronoi üreteçleri (karşı kıyı = bölgeden yürüyerek ulaşılamayan, Voronoi dışı)'
SELECT count(*) AS aday, count(*) FILTER (WHERE ayni_yaka) AS voronoi,
       count(*) FILTER (WHERE NOT ayni_yaka) AS karsi_kiyi
FROM konum.voronoi_market;

\echo '2. Nüfus korunuyor mu? İlçe nüfusu = hücrelere dağıtılan ilçe nüfusu olmalı'
SELECT (SELECT sum(nufus) FROM nufus.mahalle WHERE bolge_ici) AS ilce_nufus,
       round(sum(nufus_ilce_ici)) AS dagitilan
FROM konum.hizmet_alani;

\echo '3. Bölge içi marketlerin hizmet alanı nüfusu: dağılım'
SELECT count(*) AS market,
       round(percentile_cont(0.25) WITHIN GROUP (ORDER BY nufus)) AS p25,
       round(percentile_cont(0.5)  WITHIN GROUP (ORDER BY nufus)) AS medyan,
       round(percentile_cont(0.75) WITHIN GROUP (ORDER BY nufus)) AS p75,
       round(avg(nufus)) AS ortalama
FROM konum.hizmet_alani WHERE bolge_ici;

\echo '4. Yük durumu (aşırı > medyan × konum_asiri_yuk_kat, düşük < medyan × konum_dusuk_yuk_kat)'
SELECT tur, count(*) FILTER (WHERE yuk = 'asiri') AS asiri, count(*) FILTER (WHERE yuk = 'normal') AS normal,
       count(*) FILTER (WHERE yuk = 'dusuk') AS dusuk
FROM konum.hizmet_alani WHERE bolge_ici GROUP BY tur ORDER BY tur;

\echo '5. En yüklü 10 market'
SELECT coalesce(ad, '(isimsiz)') AS ad, tur, round(nufus) AS nufus, round(alan_km2::numeric, 2) AS km2,
       round(yuk_orani::numeric, 1) AS yuk_orani
FROM konum.hizmet_alani WHERE bolge_ici ORDER BY nufus DESC LIMIT 10;

\echo '6. Veri kalitesi: birbirine 10 m''den yakın market çiftleri (aynı dükkân iki kez işlenmiş olabilir)'
SELECT a.ad AS a, b.ad AS b, round(ST_Distance(a.geom::geography, b.geom::geography)) AS m
FROM konum.voronoi_market a
JOIN konum.voronoi_market b ON a.market_id < b.market_id
 AND ST_DWithin(a.geom::geography, b.geom::geography, 10)
WHERE a.ayni_yaka AND b.ayni_yaka;
