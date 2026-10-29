-- gerçek depo ve ideal depo (1-medyan)

CREATE SCHEMA IF NOT EXISTS tedarik;
COMMENT ON SCHEMA tedarik IS 'tedarik modülü tabloları';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('depo_secim',            'ideal',                            'Tedarikte kullanılacak depo: ideal | gercek'),
    ('depo_aday_yol_turleri', 'trunk,primary,secondary,tertiary', 'İdeal depo adayı düğümlerin bağlı olması gereken yol türleri')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE PROCEDURE tedarik.depo_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS tedarik.depo CASCADE;
CREATE TABLE tedarik.depo (
    id              serial PRIMARY KEY,
    tur             text NOT NULL UNIQUE CHECK (tur IN ('ideal', 'gercek')),
    ad              text NOT NULL,
    geom            geometry(Point, 4326) NOT NULL,
    dugum_arac      bigint NOT NULL,
    dugum_arac_m    double precision,
    sube_sayisi     int,
    toplam_sure_s   double precision,
    en_uzak_sure_s  double precision,
    aciklama        text
);
COMMENT ON TABLE tedarik.depo IS 'gerçek ve ideal depolar';

CREATE OR REPLACE VIEW tedarik.sube AS
SELECT m.id, m.ad, m.tur, m.dugum_arac, m.geom
FROM public.market m
WHERE m.bolge_ici AND m.tur <> 'haric'
  AND m.marka = public.parametre_metin('tsp_marka');
COMMENT ON VIEW tedarik.sube IS 'TSP markasının bölge içindeki şubeleri';

DROP TABLE IF EXISTS dugum_sube;
CREATE TEMP TABLE dugum_sube AS
SELECT d.start_vid AS sube_dugum, d.node AS dugum, d.agg_cost AS sure_s
FROM pgr_drivingDistance(
    'SELECT id, source, target, arac_sure_ters_s AS cost, arac_sure_s AS reverse_cost
     FROM ag.kenar WHERE arac_ileri OR arac_geri',
    (SELECT array_agg(DISTINCT dugum_arac) FROM tedarik.sube),
    1e9,
    directed => true) d;

INSERT INTO tedarik.depo (tur, ad, geom, dugum_arac, dugum_arac_m, sube_sayisi, toplam_sure_s, en_uzak_sure_s, aciklama)
WITH aday AS (
    SELECT DISTINCT d.id, d.geom
    FROM ag.dugum d
    JOIN ag.kenar k ON d.id IN (k.source, k.target)
    CROSS JOIN public.bolge b
    WHERE d.ana_arac
      AND ST_Within(d.geom, b.sinir)
      AND k.highway = ANY (string_to_array(public.parametre_metin('depo_aday_yol_turleri'), ','))
),
sube_sayisi AS (SELECT count(DISTINCT dugum_arac) AS n FROM tedarik.sube),
puan AS (
    SELECT a.id, a.geom, count(*) AS n, sum(ds.sure_s) AS toplam, max(ds.sure_s) AS en_uzak
    FROM aday a
    JOIN dugum_sube ds ON ds.dugum = a.id
    GROUP BY a.id, a.geom
    HAVING count(*) = (SELECT n FROM sube_sayisi)
)
SELECT 'ideal', 'İdeal depo (1-medyan, ' || public.parametre_metin('tsp_marka') || ' şubeleri)',
       geom, id, 0, n, toplam, en_uzak,
       'Aday yol türleri: ' || public.parametre_metin('depo_aday_yol_turleri')
FROM puan
ORDER BY toplam
LIMIT 1;

INSERT INTO tedarik.depo (tur, ad, geom, dugum_arac, dugum_arac_m, aciklama)
SELECT 'gercek', p.ad, p.geom, n.id, ST_Distance(p.geom::geography, n.geom::geography),
       'Konum yaklaşık (config/bolge.env); bölge dışında, ana yol koridoru ile grafa bağlı'
FROM (SELECT public.parametre_metin('gercek_depo_ad') AS ad,
             ST_SetSRID(ST_MakePoint(public.parametre_sayi('gercek_depo_lon'),
                                     public.parametre_sayi('gercek_depo_lat')), 4326) AS geom
      WHERE EXISTS (SELECT 1 FROM public.parametre WHERE anahtar = 'gercek_depo_lon')) p
CROSS JOIN LATERAL (SELECT id, geom FROM ag.dugum WHERE ana_arac ORDER BY geom <-> p.geom LIMIT 1) n;

UPDATE tedarik.depo g SET
    sube_sayisi    = s.n,
    toplam_sure_s  = s.toplam,
    en_uzak_sure_s = s.en_uzak
FROM (
    SELECT count(*) AS n, sum(agg_cost) AS toplam, max(agg_cost) AS en_uzak
    FROM pgr_dijkstraCost(
        'SELECT id, source, target, arac_sure_s AS cost, arac_sure_ters_s AS reverse_cost
         FROM ag.kenar WHERE arac_ileri OR arac_geri',
        (SELECT dugum_arac FROM tedarik.depo WHERE tur = 'gercek'),
        (SELECT array_agg(DISTINCT dugum_arac) FROM tedarik.sube))
) s
WHERE g.tur = 'gercek';

CREATE OR REPLACE VIEW tedarik.aktif_depo AS
SELECT * FROM tedarik.depo WHERE tur = public.parametre_metin('depo_secim');
COMMENT ON VIEW tedarik.aktif_depo IS 'aktif depo';
DROP TABLE dugum_sube;
END $yordam$;
COMMENT ON PROCEDURE tedarik.depo_hesapla() IS 'Gerçek ve ideal depo';

CALL tedarik.depo_hesapla();
