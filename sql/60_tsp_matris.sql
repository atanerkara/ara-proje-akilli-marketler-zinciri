-- TSP için noktalar ve maliyet matrisi

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('tsp_maliyet',       'sure', 'TSP neyi en küçük yapsın: sure (araç süresi) | mesafe (yol uzunluğu)'),
    ('tsp_rastgele_sayi', '1000', 'Karşılaştırma için üretilecek rastgele ziyaret sırası sayısı'),
    ('tsp_tohum',         '0.42', 'Rastgele sıralar için tohum (setseed, -1..1): sonuç tekrarlanabilir olsun')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE PROCEDURE tedarik.tsp_matris_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS tedarik.tsp_nokta CASCADE;
CREATE TABLE tedarik.tsp_nokta (
    nokta_id   int PRIMARY KEY,
    tur        text NOT NULL CHECK (tur IN ('depo', 'sube')),
    depo_tur   text,
    market_id  int,
    ad         text,
    dugum      bigint NOT NULL,
    geom       geometry(Point, 4326) NOT NULL
);
INSERT INTO tedarik.tsp_nokta
SELECT row_number() OVER (ORDER BY d.id), 'depo', d.tur, NULL, d.ad, d.dugum_arac, d.geom
FROM tedarik.depo d;
INSERT INTO tedarik.tsp_nokta
SELECT (SELECT max(nokta_id) FROM tedarik.tsp_nokta) + row_number() OVER (ORDER BY s.id),
       'sube', NULL, s.id, s.ad, s.dugum_arac, s.geom
FROM tedarik.sube s;
COMMENT ON TABLE tedarik.tsp_nokta IS 'TSP noktaları: depo ve şubeler';

CREATE OR REPLACE VIEW tedarik.arac_kenar AS
SELECT id, source, target, uzunluk_m, arac_sure_s, arac_sure_ters_s,
       CASE WHEN public.parametre_metin('tsp_maliyet') = 'mesafe'
            THEN CASE WHEN arac_sure_s >= 0 THEN uzunluk_m ELSE -1 END
            ELSE arac_sure_s END AS cost,
       CASE WHEN public.parametre_metin('tsp_maliyet') = 'mesafe'
            THEN CASE WHEN arac_sure_ters_s >= 0 THEN uzunluk_m ELSE -1 END
            ELSE arac_sure_ters_s END AS reverse_cost
FROM ag.kenar;
COMMENT ON VIEW tedarik.arac_kenar IS 'araç ağı; maliyet süre ya da mesafe';

DROP TABLE IF EXISTS tedarik.matris CASCADE;
CREATE TABLE tedarik.matris AS
WITH dugumler AS (SELECT array_agg(DISTINCT dugum) AS a FROM tedarik.tsp_nokta),
yol AS (
    SELECT p.start_vid, p.end_vid, p.edge, p.node, k.source, k.uzunluk_m,
           CASE WHEN p.node = k.source THEN k.arac_sure_s ELSE k.arac_sure_ters_s END AS sure_s,
           p.cost
    FROM dugumler,
         pgr_dijkstra('SELECT id, source, target, cost, reverse_cost FROM tedarik.arac_kenar',
                      dugumler.a, dugumler.a, directed => true) p
    JOIN ag.kenar k ON k.id = p.edge
),
dugum_matris AS (
    SELECT start_vid, end_vid, sum(cost) AS maliyet, sum(sure_s) AS sure_s, sum(uzunluk_m) AS mesafe_m
    FROM yol GROUP BY start_vid, end_vid
)
SELECT a.nokta_id AS kaynak, b.nokta_id AS hedef,
       coalesce(dm.maliyet, 0) AS maliyet,
       coalesce(dm.sure_s, 0) AS sure_s,
       coalesce(dm.mesafe_m, 0) AS mesafe_m
FROM tedarik.tsp_nokta a
JOIN tedarik.tsp_nokta b ON a.nokta_id <> b.nokta_id
LEFT JOIN dugum_matris dm ON dm.start_vid = a.dugum AND dm.end_vid = b.dugum
WHERE dm.start_vid IS NOT NULL OR a.dugum = b.dugum;

ALTER TABLE tedarik.matris ADD PRIMARY KEY (kaynak, hedef);
COMMENT ON TABLE tedarik.matris IS
    'noktalar arası maliyet, süre ve mesafe';
END $yordam$;
COMMENT ON PROCEDURE tedarik.tsp_matris_hesapla() IS 'TSP noktaları ve maliyet matrisi';

CALL tedarik.tsp_matris_hesapla();
