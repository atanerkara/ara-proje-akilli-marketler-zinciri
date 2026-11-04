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
    (20, '\m(bufe|tekel|kuruyemis|sarkuteri|kahvalti)',    'haric', 'Büfe, tekel, kuruyemiş, şarküteri: temel gıda marketi değil'),
    (30, '\m(express|jet)\M',                              'mini',  'Zincirlerin küçük formatları (Carrefour Express, Hakmar Express, Migros Jet)'),
    (40, '^(a101|bim|sok)\M',                              'super', 'İndirim marketleri: birçok ürün kategorisi (ekip kararı)'),
    (50, '^(migros|macrocenter|carrefour|carrefoursa|hakmar|mopas|file|onur|ozhan|happy center|metro)\M',
                                                           'super', 'Süpermarket zincirleri'),
    (60, 'hiper|hyper',                                    'super', 'Adında hipermarket geçenler'),
    (70, '\mbakkal',                                       'mini',  'Bakkallar')
ON CONFLICT (sira) DO NOTHING;

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('tsp_marka', 'A101', 'Tedarik (TSP) senaryosunda şubeleri kullanılacak marka (market.marka ile eşleşir)')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE FUNCTION public.market_kurali(ad text, OUT tur text, OUT sira int)
LANGUAGE sql STABLE AS $$
    SELECT kr.tur, kr.sira
    FROM public.market_kural kr
    WHERE public.ad_normal(coalesce(ad, '')) ~ kr.desen
    ORDER BY kr.sira
    LIMIT 1
$$;

CREATE OR REPLACE PROCEDURE public.market_hesapla()
LANGUAGE plpgsql AS $yordam$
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
    ADD COLUMN kaynak text NOT NULL DEFAULT 'osm';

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
    'Tampon içindeki marketler: tür (mini/super/haric), ilçe içi mi, en yakın araç/yaya düğümü';
END $yordam$;
COMMENT ON PROCEDURE public.market_hesapla() IS 'Market tablosu: OSM, sınıflandırma, yol ağına bağlama';

CALL public.market_hesapla();
