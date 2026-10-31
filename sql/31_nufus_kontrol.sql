-- nüfus kontrolleri

\pset footer off

\echo '1. TÜİK dosyası'
SELECT count(*) AS mahalle, count(DISTINCT ilce) AS ilce, sum(nufus) AS toplam_nufus, max(yil) AS yil
FROM nufus.tuik_mahalle;

\echo '2. Bölge: TÜİK ilçe toplamı = eşleşen mahallelerin toplamı olmalı'
SELECT (SELECT sum(nufus) FROM nufus.tuik_mahalle
        WHERE nufus.ad_anahtar(ilce) = nufus.ad_anahtar(public.parametre_metin('bolge_adi'))) AS tuik_ilce,
       (SELECT count(*) FROM nufus.tuik_mahalle
        WHERE nufus.ad_anahtar(ilce) = nufus.ad_anahtar(public.parametre_metin('bolge_adi'))) AS tuik_mahalle,
       (SELECT sum(nufus) FROM nufus.mahalle WHERE bolge_ici) AS eslesen_nufus,
       (SELECT count(*) FROM nufus.mahalle WHERE bolge_ici) AS osm_mahalle;

\echo '3. Eşleşme durumu (ilçe içi ve tampon)'
SELECT CASE WHEN bolge_ici THEN 'ilçe içi' ELSE 'tampon' END AS yer,
       count(*) AS mahalle,
       count(*) FILTER (WHERE eslesme = 'ad')   AS ad_ile,
       count(*) FILTER (WHERE eslesme = 'elle') AS elle,
       count(*) FILTER (WHERE eslesme IS NULL)  AS eslesmeyen,
       sum(nufus) AS nufus
FROM nufus.mahalle GROUP BY bolge_ici ORDER BY bolge_ici DESC;

\echo '4. Eşleşmeyen OSM mahalleleri (varsa config/nufus_eslesme_elle.csv dosyasına eklenmeli)'
SELECT ilce, ad, relation_id FROM nufus.mahalle WHERE tuik_kod IS NULL ORDER BY ilce, ad;

\echo '5. Birden fazla OSM mahallesine bağlanmış TÜİK kodu (0 satır olmalı)'
SELECT tuik_kod, count(*) FROM nufus.mahalle WHERE tuik_kod IS NOT NULL GROUP BY 1 HAVING count(*) > 1;

\echo '6. Bölgede en yoğun ve en seyrek 5 mahalle (kişi/km²)'
(SELECT 'en yoğun' AS sira, ad, nufus, round(alan_km2::numeric, 2) AS km2, round(yogunluk_km2::numeric) AS kisi_km2
 FROM nufus.mahalle WHERE bolge_ici ORDER BY yogunluk_km2 DESC LIMIT 5)
UNION ALL
(SELECT 'en seyrek', ad, nufus, round(alan_km2::numeric, 2), round(yogunluk_km2::numeric)
 FROM nufus.mahalle WHERE bolge_ici ORDER BY yogunluk_km2 ASC LIMIT 5);
