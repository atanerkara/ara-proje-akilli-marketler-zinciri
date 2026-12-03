-- market sınıflandırması (mini/süper/hariç) ve grafa bağlama

CREATE OR REPLACE FUNCTION public.ad_normal(p text)
RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT lower(translate(p, 'İIıŞşĞğÜüÖöÇçÂâÎîÛû', 'iiissgguuooccaaiiuu'));
$$;

CREATE OR REPLACE FUNCTION public.ad_anahtari(ad text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT split_part(public.ad_normal(coalesce(ad, '')), ' ', 1)
$$;

CREATE TABLE IF NOT EXISTS public.market_kural (
    sira     int PRIMARY KEY,
    desen    text NOT NULL,
    tur      text NOT NULL CHECK (tur IN ('mini', 'super', 'haric')),
    aciklama text
);
COMMENT ON TABLE public.market_kural IS
    'market adı kuralları; ilk eşleşen kullanılır';

INSERT INTO public.market_kural (sira, desen, tur, aciklama) VALUES
    (10, 'koctas',                                         'haric', 'Yapı market; OSM''de yanlışlıkla supermarket'),
    (15, 'western union|fabrika satis|^real hipermarket',  'haric', 'Para transferi, fabrika satış mağazası, kapanmış zincir (Real)'),
    (20, '\m(bufe|tekel|kuruyemis|sarkuteri|kahvalti)',    'haric', 'Büfe, tekel, kuruyemiş, şarküteri: temel gıda marketi değil'),
    (30, '\m(express|jet)\M|^macrokiosk\M',               'mini',  'Zincirlerin küçük formatları (Carrefour Express, Hakmar Express, Migros Jet, Macrokiosk)'),
    (40, '^(a101|bim|sok)\M',                              'super', 'İndirim marketleri: birçok ürün kategorisi (ekip kararı)'),
    (50, '^(migros|macrocenter|carrefour|carrefoursa|hakmar|mopas|file|onur|ozhan|happy center|metro)\M',
                                                           'super', 'Süpermarket zincirleri'),
    (60, 'hiper|hyper',                                    'super', 'Adında hipermarket geçenler'),
    (70, '\mbakkal',                                       'mini',  'Bakkallar')
ON CONFLICT (sira) DO NOTHING;

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('tsp_marka', 'A101', 'Tedarik (TSP) senaryosunda şubeleri kullanılacak marka (market.marka ile eşleşir)'),
    ('market_kaynak', 'osm', 'Market verisi: osm, + ile ek kaynaklar: zincir, overture; ör. osm+zincir+overture')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE FUNCTION public.market_kurali(ad text, OUT tur text, OUT sira int)
LANGUAGE sql STABLE AS $$
    SELECT kr.tur, kr.sira
    FROM public.market_kural kr
    WHERE public.ad_normal(coalesce(ad, '')) ~ kr.desen
    ORDER BY kr.sira
    LIMIT 1
$$;

DROP PROCEDURE IF EXISTS public.market_hesapla();

CREATE OR REPLACE PROCEDURE public.market_hesapla(p_kaynak text DEFAULT NULL)
LANGUAGE plpgsql AS $yordam$
DECLARE
    kaynaklar text[];
BEGIN
DROP TABLE IF EXISTS public.market CASCADE;

CREATE TABLE public.market AS
SELECT
    m.osm_type,
    m.osm_id,
    coalesce(m.brand, m.name)                         AS ad,
    m.brand                                           AS marka,
    m.shop,
    coalesce(k.tur, CASE m.shop WHEN 'supermarket' THEN 'super' ELSE 'mini' END) AS tur,
    k.sira                                            AS kural_sira,
    ST_Within(m.geom, b.sinir)                        AS bolge_ici,
    m.geom
FROM osm.market m
CROSS JOIN public.bolge b
LEFT JOIN LATERAL public.market_kurali(coalesce(m.brand, m.name)) k ON true
WHERE ST_Within(m.geom, b.tampon);

ALTER TABLE public.market ADD COLUMN id serial PRIMARY KEY;
ALTER TABLE public.market
    ADD COLUMN kaynak text NOT NULL DEFAULT 'osm',
    ADD COLUMN overture_id text,
    ADD COLUMN zincir_sira integer;

kaynaklar := string_to_array(coalesce(p_kaynak, public.parametre_metin('market_kaynak')), '+');
IF NOT kaynaklar @> ARRAY['osm'] OR NOT kaynaklar <@ ARRAY['osm', 'zincir', 'overture'] THEN
    RAISE EXCEPTION 'market_kaynak = %: osm ve + ile zincir, overture olmalı', coalesce(p_kaynak, public.parametre_metin('market_kaynak'));
END IF;

IF kaynaklar @> ARRAY['zincir'] THEN
    IF to_regclass('zincir.market') IS NULL THEN
        RAISE EXCEPTION 'market_kaynak zincir içeriyor ama zincir.market yok: önce scripts/14_zincir.sh';
    END IF;
    INSERT INTO public.market (ad, marka, shop, tur, kural_sira, bolge_ici, geom, kaynak, zincir_sira)
    SELECT z.zincir, z.zincir, NULL,
           coalesce(k.tur, 'super'), k.sira, z.bolge_ici, z.geom, 'zincir', z.sira
    FROM zincir.market z
    LEFT JOIN LATERAL public.market_kurali(z.zincir) k ON true
    WHERE z.geom IS NOT NULL AND z.osm_market_id IS NULL
    ORDER BY z.sira;
END IF;

IF kaynaklar @> ARRAY['overture'] THEN
    IF to_regclass('overture.market') IS NULL THEN
        RAISE EXCEPTION 'market_kaynak overture içeriyor ama overture.market yok: önce scripts/11_overture.sh';
    END IF;
    INSERT INTO public.market (ad, marka, tur, kural_sira, bolge_ici, geom, kaynak, overture_id)
    SELECT o.ad, o.marka,
           coalesce(k.tur, CASE WHEN o.kategori IN ('supermarket', 'superstore', 'warehouse_club_store')
                                THEN 'super' ELSE 'mini' END),
           k.sira, o.bolge_ici, o.geom, 'overture', o.overture_id
    FROM overture.market o
    LEFT JOIN LATERAL public.market_kurali(o.ad) k ON true
    WHERE o.eslesme IS NULL
      AND (NOT kaynaklar @> ARRAY['zincir'] OR NOT EXISTS (SELECT 1 FROM public.market z
                      WHERE z.kaynak = 'zincir' AND public.ad_anahtari(z.ad) = o.anahtar
                        AND ST_DWithin(z.geom::geography, o.geom::geography,
                                       public.parametre_sayi('zincir_ayni_m'))))
    ORDER BY o.fid;
END IF;

DROP TABLE IF EXISTS public.market_haric;
CREATE TABLE public.market_haric AS SELECT * FROM public.market WHERE tur = 'haric';
ALTER TABLE public.market_haric ADD PRIMARY KEY (id);
COMMENT ON TABLE public.market_haric IS
    'Market sayılmayan kayıtlar (büfe, tekel, yapı market ...); yalnızca eşleştirme ve kontrol için';
DELETE FROM public.market WHERE tur = 'haric';

ALTER TABLE public.market
    ADD COLUMN dugum_arac bigint, ADD COLUMN dugum_arac_m double precision,
    ADD COLUMN dugum_yaya bigint, ADD COLUMN dugum_yaya_m double precision;

UPDATE public.market m SET
    dugum_arac = (SELECT id FROM ag.dugum WHERE ana_arac ORDER BY geom <-> m.geom LIMIT 1),
    dugum_yaya = (SELECT id FROM ag.dugum WHERE ana_yaya ORDER BY geom <-> m.geom LIMIT 1);

UPDATE public.market m SET
    dugum_arac_m = ST_Distance(m.geom::geography, a.geom::geography),
    dugum_yaya_m = ST_Distance(m.geom::geography, y.geom::geography)
FROM ag.dugum a, ag.dugum y
WHERE a.id = m.dugum_arac AND y.id = m.dugum_yaya;

CREATE INDEX ON public.market USING gist (geom);
CREATE INDEX ON public.market (tur);

COMMENT ON TABLE public.market IS
    'Tampon içindeki marketler: tür (mini/super), ilçe içi mi, en yakın araç/yaya düğümü';
END $yordam$;
COMMENT ON PROCEDURE public.market_hesapla(text) IS 'Market tablosu: OSM (+ market_kaynak: zincir, Overture), sınıflandırma, yol ağına bağlama';

CALL public.market_hesapla();
