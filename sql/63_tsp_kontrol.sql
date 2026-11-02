-- TSP kontrolleri

\pset footer off

\echo '1. Matris: nokta sayısı × (nokta sayısı - 1) satır olmalı; aynı düğümdeki çiftler 0'
SELECT (SELECT count(*) FROM tedarik.tsp_nokta) AS nokta, count(*) AS satir,
       count(*) FILTER (WHERE maliyet = 0) AS sifir_maliyet
FROM tedarik.matris;

\echo '2. Asimetri: aynı çiftin iki yönü arasındaki süre farkı (tek yönlü yollar)'
SELECT round(avg(abs(a.sure_s - b.sure_s))) AS ortalama_fark_s, round(max(abs(a.sure_s - b.sure_s))) AS en_buyuk_fark_s
FROM tedarik.matris a JOIN tedarik.matris b ON a.kaynak = b.hedef AND a.hedef = b.kaynak AND a.kaynak < a.hedef;

\echo '3. Her tur bütün şubeleri bir kez ziyaret ediyor mu? (hatalı = 0 beklenir)'
SELECT count(*) FILTER (WHERE s.tur IS NOT NULL AND (
           cardinality(s.tur) <> (SELECT count(*) FROM tedarik.tsp_nokta WHERE tur = 'sube') + 1
        OR (SELECT count(DISTINCT x) FROM unnest(s.tur) x) <> cardinality(s.tur)
        OR s.tur[1] <> (SELECT nokta_id FROM tedarik.tsp_nokta WHERE depo_tur = s.depo_tur))) AS hatali
FROM tedarik.tsp_sonuc s;

\echo '4. Yöntemler (iyileşme: rastgele sıraların ortalamasına göre)'
SELECT depo_tur, yontem, round(maliyet / 60) AS maliyet_dk, round(sure_s / 60) AS sure_dk,
       round((mesafe_m / 1000)::numeric, 1) AS km, round(iyilesme_yuzde::numeric, 1) AS iyilesme_yuzde
FROM tedarik.tsp_sonuc
ORDER BY depo_tur DESC, maliyet DESC;

\echo '5. Gerçek ve ideal depo: önerilen turun depo bağlantısı (ilk + son adım) ve şubeler arası kısmı'
SELECT depo_tur,
       round(sum(adim_sure_s) / 60) AS toplam_dk,
       round(sum(adim_sure_s) FILTER (WHERE sira IN (2, (SELECT max(sira) FROM tedarik.tsp_durak x WHERE x.depo_tur = d.depo_tur))) / 60) AS depo_baglanti_dk,
       round(sum(adim_sure_s) FILTER (WHERE sira NOT IN (2, (SELECT max(sira) FROM tedarik.tsp_durak x WHERE x.depo_tur = d.depo_tur))) / 60) AS subeler_arasi_dk,
       round((sum(adim_mesafe_m) / 1000)::numeric, 1) AS toplam_km
FROM tedarik.tsp_durak d GROUP BY depo_tur ORDER BY depo_tur DESC;

\echo '6. Rota geometrisi uzunluğu = matristeki tur uzunluğu olmalı'
SELECT s.depo_tur, round((s.mesafe_m / 1000)::numeric, 2) AS matris_km,
       round((sum(ST_Length(r.geom::geography)) / 1000)::numeric, 2) AS geometri_km
FROM tedarik.tsp_sonuc s JOIN tedarik.tsp_rota r USING (depo_tur)
WHERE s.yontem = 'pgr_tsp_iyilestirme'
GROUP BY s.depo_tur, s.mesafe_m ORDER BY s.depo_tur DESC;

\echo '7. Önerilen tur (aktif depo: parametre depo_secim)'
SELECT d.sira, coalesce(d.ad, '(isimsiz)') AS durak, d.tur, coalesce(d.mahalle, '') AS mahalle,
       round((d.adim_sure_s / 60)::numeric, 1) AS adim_dk, round((d.adim_mesafe_m / 1000)::numeric, 2) AS adim_km
FROM tedarik.tsp_durak d
WHERE d.depo_tur = public.parametre_metin('depo_secim')
ORDER BY d.sira;
