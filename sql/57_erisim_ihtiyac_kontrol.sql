-- erişim ve ihtiyaç kontrolleri

\pset footer off

\echo '1. Nüfus korunuyor mu? Parçalara dağıtılan = ilçe nüfusu olmalı'
SELECT (SELECT sum(nufus) FROM nufus.mahalle WHERE bolge_ici) AS ilce_nufus,
       round(sum(nufus)) AS dagitilan, count(*) AS parca, count(*) FILTER (WHERE nufus > 0) AS nufuslu_parca
FROM konum.erisim_parca;

\echo '2. Erişimi hesaplanamayan parça (0 beklenir)'
SELECT count(*) AS hesaplanamayan FROM konum.erisim_parca WHERE market_mesafe IS NULL OR super_mesafe IS NULL;

\echo '3. Nüfusun erişim oranı (yoğun: yürüme, seyrek: araç)'
SELECT CASE WHEN seyrek THEN 'seyrek (araç)' WHEN NOT seyrek THEN 'yoğun (yürüme)' ELSE 'toplam' END AS bolge,
       round(sum(nufus)) AS nufus,
       round((100 * sum(nufus) FILTER (WHERE mini_erisim) / sum(nufus))::numeric, 1) AS market_erisim_yuzde,
       round((100 * sum(nufus) FILTER (WHERE super_erisim) / sum(nufus))::numeric, 1) AS super_erisim_yuzde
FROM konum.erisim_parca GROUP BY ROLLUP (seyrek) ORDER BY seyrek NULLS LAST;

\echo '4. Tutarlılık: süper markete yakın olan her yer markete de yakın olmalı (0 beklenir)'
SELECT count(*) AS hatali FROM konum.dugum_erisim
WHERE yaya_market_m > yaya_super_m + 1e-6 OR arac_market_s > arac_super_s + 1e-6;

\echo '5. İhtiyaç bölgeleri'
SELECT tur, count(*) AS bolge, count(*) FILTER (WHERE gereken_market > 0) AS ihtiyacli_bolge,
       sum(gereken_market) AS onerilen_market, round(sum(nufus) FILTER (WHERE gereken_market > 0)) AS nufus
FROM konum.ihtiyac_bolge GROUP BY tur ORDER BY tur DESC;

\echo '6. İhtiyaç bölgeleri (ayrıntı)'
SELECT bolge_id, tur, gereken_market, round(nufus) AS nufus, round(alan_km2::numeric, 2) AS km2,
       left(mahalleler, 70) AS mahalleler
FROM konum.ihtiyac_bolge WHERE gereken_market > 0 ORDER BY bolge_id;

\echo '7. Öneri sayısı = gereken market toplamı olmalı'
SELECT (SELECT sum(gereken_market) FROM konum.ihtiyac_bolge) AS gereken, count(*) AS oneri
FROM konum.ihtiyac_oneri;
