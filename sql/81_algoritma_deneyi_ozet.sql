-- algoritma deneyi özeti

\echo '1. Çiftler: kuş uçuşu mesafe (m)'
SELECT kip, count(*) AS cift, round(min(kus_m)) AS en_az, round(percentile_cont(0.5) WITHIN GROUP (ORDER BY kus_m)) AS medyan,
       round(max(kus_m)) AS en_cok
FROM deney.cift GROUP BY kip ORDER BY kip;

\echo '2. Tek kaynak - tek hedef: Dijkstra ile aynı maliyeti mi buluyor, ne kadar sürüyor'
\echo '   farkli: Dijkstra''dan farklı maliyet bulduğu çift sayısı (en kısa yol tektir: farklı = en kısa değil)'
WITH d AS (SELECT kip, cift_id, maliyet FROM deney.yol_sonuc WHERE algoritma = 'dijkstra')
SELECT s.kip, s.algoritma, count(*) AS cift,
       count(*) FILTER (WHERE abs(s.maliyet - d.maliyet) > 1e-6) AS farkli,
       round(max((s.maliyet - d.maliyet) / d.maliyet * 100)::numeric, 2) AS en_cok_fark_yuzde,
       round(percentile_cont(0.5) WITHIN GROUP (ORDER BY s.sure_ms)::numeric, 1) AS medyan_ms,
       round(avg(s.sure_ms)::numeric, 1) AS ortalama_ms
FROM deney.yol_sonuc s JOIN d USING (kip, cift_id)
GROUP BY s.kip, s.algoritma ORDER BY s.kip, s.algoritma;

\echo '3. Taban: komşu iki düğüm (arama yok, sadece grafı okuma ve kurma)'
SELECT kip, count(*) AS olcum, round(percentile_cont(0.5) WITHIN GROUP (ORDER BY sure_ms)::numeric, 1) AS medyan_ms
FROM deney.taban GROUP BY kip;

\echo '4. Bütün çiftler (Floyd-Warshall, Johnson) ve K noktalı çoktan çoğa Dijkstra'
SELECT dugum, kenar, algoritma, satir, round(sure_ms::numeric, 1) AS ms
FROM deney.tum_cift ORDER BY dugum, algoritma;
