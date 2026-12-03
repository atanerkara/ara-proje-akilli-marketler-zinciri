-- market kontrolleri

\pset footer off

CREATE TEMP VIEW market_hepsi AS
SELECT tur, kural_sira, ad, bolge_ici FROM public.market
UNION ALL SELECT tur, kural_sira, ad, bolge_ici FROM public.market_haric;

\echo '1. İlçe içi ve tampondaki marketler, türe göre'
SELECT tur,
       count(*) FILTER (WHERE bolge_ici)     AS ilce_ici,
       count(*) FILTER (WHERE NOT bolge_ici) AS tampon
FROM market_hepsi GROUP BY tur ORDER BY tur;

\echo '2. İlçe içi: hangi kural hangi marketleri yakaladı (kural boşsa: shop etiketinden)'
SELECT tur, coalesce(kural_sira::text, 'shop') AS kural, count(*) AS adet,
       string_agg(DISTINCT coalesce(ad, '(isimsiz)'), ', ' ORDER BY coalesce(ad, '(isimsiz)')) AS adlar
FROM market_hepsi WHERE bolge_ici
GROUP BY tur, kural_sira ORDER BY tur, kural_sira NULLS LAST;

\echo '3. Yol ağına bağlantı: markete en yakın ana bileşen düğümüne mesafe (m)'
SELECT round(percentile_cont(0.5) WITHIN GROUP (ORDER BY dugum_arac_m)::numeric) AS medyan_arac,
       round(max(dugum_arac_m)::numeric) AS max_arac,
       round(max(dugum_yaya_m)::numeric) AS max_yaya,
       count(*) FILTER (WHERE dugum_arac_m > 300 OR dugum_yaya_m > 300) AS uzak_300m
FROM public.market WHERE bolge_ici AND tur <> 'haric';

\echo '4. TSP markası (parametre tsp_marka) ilçe içinde kaç şube'
SELECT public.parametre_metin('tsp_marka') AS marka, count(*) AS sube
FROM public.market
WHERE bolge_ici AND tur <> 'haric' AND marka = public.parametre_metin('tsp_marka');
