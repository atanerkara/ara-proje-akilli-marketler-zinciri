-- Overture marketleri (isteğe bağlı)

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('overture_kategoriler',
     'supermarket,grocery_store,convenience_store,organic_grocery_store,superstore,warehouse_club_store',
     'Market sayılacak Overture kategorileri (taxonomy.primary); superstore ve warehouse_club_store'
     ' büyük marketler için (Mopaş, ... Süpermarketleri)'),
    ('overture_min_guven',   '0.5', 'Overture yerinin en düşük güven puanı (confidence, 0..1)'),
    ('overture_ayni_ad_m',   '100', 'Adının ilk kelimesi aynı OSM marketi bu kadar yakınsa aynı market (m)'),
    ('overture_yakin_m',     '25',  'Adı farklı da olsa bir OSM marketi bu kadar yakınsa aynı market (m)'),
    ('overture_ad_deseni',   '\m(market|gida|bakkal|bakkaliye|hipermarket|supermarket)',
     'Kurala uymayan Overture yerleri bu desene uyan adla alınır (ad_normal, düzenli ifade)')
ON CONFLICT (anahtar) DO NOTHING;

-- Overture kayıtlarını OSM marketleriyle eşleştiriyoruz
CREATE OR REPLACE PROCEDURE overture.market_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS overture.market CASCADE;
CREATE TABLE overture.market AS
SELECT y.fid, y.id AS overture_id,
       coalesce(y."brand.names.primary", y."names.primary") AS ad,
       y."brand.names.primary" AS marka,
       y."names.primary"       AS yer_adi,
       y."taxonomy.primary"    AS kategori,
       y.confidence            AS guven,
       ST_Within(y.geom, b.sinir) AS bolge_ici,
       public.ad_anahtari(coalesce(y."brand.names.primary", y."names.primary")) AS anahtar,
       k.tur AS kural_tur,
       y.geom
FROM overture.yer y
CROSS JOIN public.bolge b
LEFT JOIN LATERAL public.market_kurali(coalesce(y."brand.names.primary", y."names.primary")) k ON true
WHERE ST_Within(y.geom, b.tampon)
  AND y."taxonomy.primary" = ANY (string_to_array(public.parametre_metin('overture_kategoriler'), ','))
  AND y.confidence >= public.parametre_sayi('overture_min_guven')
  AND coalesce(y.operating_status, 'open') = 'open'
  AND (k.tur IN ('mini', 'super')
       OR (k.tur IS NULL AND public.ad_normal(y."names.primary") ~ public.parametre_metin('overture_ad_deseni')));
ALTER TABLE overture.market ADD PRIMARY KEY (fid);
CREATE INDEX ON overture.market USING gist (geom);
ALTER TABLE overture.market
    ADD COLUMN eslesme text,
    ADD COLUMN osm_market_id integer,
    ADD COLUMN kopya_fid integer,
    ADD COLUMN eslesme_m double precision;

UPDATE overture.market o SET (osm_market_id, eslesme_m, eslesme) = (
    SELECT m.id, ST_Distance(m.geom::geography, o.geom::geography),
           CASE WHEN public.ad_anahtari(m.ad) = o.anahtar THEN 'osm_ayni_ad' ELSE 'osm_yakin' END
    FROM (SELECT id, ad, kaynak, kural_sira, geom FROM public.market
          UNION ALL SELECT id, ad, kaynak, kural_sira, geom FROM public.market_haric) m
    WHERE m.kaynak = 'osm'
      AND ST_DWithin(m.geom::geography, o.geom::geography, public.parametre_sayi('overture_ayni_ad_m'))
      AND (public.ad_anahtari(m.ad) = o.anahtar
           OR (ST_DWithin(m.geom::geography, o.geom::geography, public.parametre_sayi('overture_yakin_m'))
               AND NOT (o.kural_tur IS NOT NULL AND m.kural_sira IS NOT NULL)))
    ORDER BY ST_Distance(m.geom::geography, o.geom::geography)
    LIMIT 1);

UPDATE overture.market o SET eslesme = 'overture_kopya', kopya_fid = k.fid, eslesme_m = k.d
FROM (
    SELECT a.fid AS kopya, b.fid, ST_Distance(a.geom::geography, b.geom::geography) AS d,
           row_number() OVER (PARTITION BY a.fid ORDER BY b.eslesme IS NULL, b.guven DESC, b.fid) AS sira
    FROM overture.market a
    JOIN overture.market b
      ON b.fid <> a.fid AND b.anahtar = a.anahtar
     AND (b.eslesme IS NOT NULL OR b.guven > a.guven OR (b.guven = a.guven AND b.fid < a.fid))
     AND ST_DWithin(a.geom::geography, b.geom::geography, public.parametre_sayi('overture_ayni_ad_m'))
    WHERE a.eslesme IS NULL
) k
WHERE k.kopya = o.fid AND k.sira = 1;
END $yordam$;
COMMENT ON PROCEDURE overture.market_hesapla() IS 'Overture marketleri ve OSM eşleştirmesi';
COMMENT ON TABLE overture.yer IS 'Overture Maps places, bölge kutusu; CDLA-Permissive-2.0';

CALL overture.market_hesapla();
