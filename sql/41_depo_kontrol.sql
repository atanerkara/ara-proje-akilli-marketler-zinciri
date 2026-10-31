-- depo kontrolleri

\pset footer off

\echo '1. Depolar'
SELECT tur, ad,
       round(ST_X(geom)::numeric, 5) AS boylam, round(ST_Y(geom)::numeric, 5) AS enlem,
       round(dugum_arac_m::numeric) AS dugume_m,
       sube_sayisi,
       round((toplam_sure_s / 60)::numeric, 1)                     AS toplam_dk,
       round((toplam_sure_s / nullif(sube_sayisi, 0) / 60)::numeric, 1) AS ortalama_dk,
       round((en_uzak_sure_s / 60)::numeric, 1)                    AS en_uzak_dk
FROM tedarik.depo ORDER BY tur;

\echo '2. Aktif depo (parametre depo_secim)'
SELECT public.parametre_metin('depo_secim') AS depo_secim, tur, ad FROM tedarik.aktif_depo;

\echo '3. İdeal depo hangi mahallede, hangi yolun kenarında'
SELECT m.ad AS mahalle,
       (SELECT string_agg(DISTINCT coalesce(k.name, '(adsız)') || ' [' || k.highway || ']', ', ')
        FROM ag.kenar k WHERE d.dugum_arac IN (k.source, k.target)) AS yollar
FROM tedarik.depo d
LEFT JOIN nufus.mahalle m ON ST_Within(d.geom, m.geom)
WHERE d.tur = 'ideal';

\echo '4. Gerçek ve ideal depo farkı (bütün şubelere tek tek gidiş toplamı)'
\echo '   DİKKAT: 1-medyan amacıdır, tur (TSP) karşılaştırması değildir; gerçek depo başka ilçelere de hizmet verir.'
SELECT round(((g.toplam_sure_s - i.toplam_sure_s) / 60)::numeric, 1) AS fark_dk,
       round((100 * (g.toplam_sure_s - i.toplam_sure_s) / g.toplam_sure_s)::numeric, 1) AS ideal_kazanc_yuzde
FROM tedarik.depo g, tedarik.depo i
WHERE g.tur = 'gercek' AND i.tur = 'ideal';
