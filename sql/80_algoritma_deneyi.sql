-- en kısa yol algoritmaları karşılaştırması

CREATE SCHEMA IF NOT EXISTS deney;
COMMENT ON SCHEMA deney IS 'algoritma deneyi tabloları';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('deney_cift_sayisi',    '100',          'Algoritma deneyi: kip başına rastgele düğüm çifti'),
    ('deney_tohum',          '0.42',         'Algoritma deneyi: rastgele seçim tohumu (setseed)'),
    ('deney_alt_graf',       '250,500,1000', 'Algoritma deneyi: bütün çiftler için alt graf düğüm sayıları'),
    ('deney_matris_nokta',   '24',           'Algoritma deneyi: çoktan çoğa karşılaştırmasındaki nokta sayısı')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE FUNCTION deney.olc_sorgu(sorgu text, OUT satir bigint, OUT sure_ms double precision)
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
    t0 timestamptz := clock_timestamp();
BEGIN
    EXECUTE 'SELECT count(*) FROM ' || sorgu INTO satir;
    sure_ms := extract(epoch FROM clock_timestamp() - t0) * 1000;
END $$;

CREATE OR REPLACE FUNCTION deney.olc(sorgu text, kaynak bigint, hedef bigint,
    OUT maliyet double precision, OUT adim int, OUT sure_ms double precision)
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
    t0 timestamptz := clock_timestamp();
BEGIN
    EXECUTE format('SELECT max(agg_cost) FILTER (WHERE edge = -1), count(*) FILTER (WHERE edge <> -1) FROM %s',
                   format(sorgu, kaynak, hedef))
        INTO maliyet, adim;
    sure_ms := extract(epoch FROM clock_timestamp() - t0) * 1000;
END $$;

CREATE OR REPLACE PROCEDURE deney.algoritma_hesapla()
LANGUAGE plpgsql AS $yordam$
DECLARE
    srid int := public.parametre_sayi('bolge_srid')::int;
    vmax double precision := (SELECT max(hiz_kmh) FROM ag.yol_turu WHERE arac) / 3.6;
    a record;
    c record;
    r record;
    n int;
    t0 timestamptz;
    noktalar bigint[];
BEGIN
DROP TABLE IF EXISTS deney.kenar_xy;
CREATE TABLE deney.kenar_xy AS
SELECT k.id, k.source, k.target,
       k.arac_sure_s AS arac_cost, k.arac_sure_ters_s AS arac_rcost,
       CASE WHEN k.yaya_sure_s >= 0 THEN k.uzunluk_m ELSE -1 END AS yaya_cost,
       ST_X(ST_Transform(s.geom, srid)) AS x1, ST_Y(ST_Transform(s.geom, srid)) AS y1,
       ST_X(ST_Transform(t.geom, srid)) AS x2, ST_Y(ST_Transform(t.geom, srid)) AS y2
FROM ag.kenar k
JOIN ag.dugum s ON s.id = k.source
JOIN ag.dugum t ON t.id = k.target;
ALTER TABLE deney.kenar_xy ADD PRIMARY KEY (id);

DROP TABLE IF EXISTS deney.algoritma;
CREATE TABLE deney.algoritma (sira int PRIMARY KEY, kip text, ad text, sorgu text);
INSERT INTO deney.algoritma
SELECT row_number() OVER (), x.kip, x.ad, x.sorgu FROM (VALUES
    ('arac', 'dijkstra',
     'pgr_dijkstra(''SELECT id, source, target, arac_cost AS cost, arac_rcost AS reverse_cost FROM deney.kenar_xy'', %s, %s, directed => true)'),
    ('arac', 'bdDijkstra',
     'pgr_bdDijkstra(''SELECT id, source, target, arac_cost AS cost, arac_rcost AS reverse_cost FROM deney.kenar_xy'', %s, %s, directed => true)'),
    ('arac', 'aStar (öklid)',
     format('pgr_aStar(''SELECT id, source, target, arac_cost AS cost, arac_rcost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %%s, %%s, directed => true, heuristic => 4, factor => %s)', 1 / vmax)),
    ('arac', 'bdAstar (öklid)',
     format('pgr_bdAstar(''SELECT id, source, target, arac_cost AS cost, arac_rcost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %%s, %%s, directed => true, heuristic => 4, factor => %s)', 1 / vmax)),
    ('arac', 'aStar (varsayılan h=5)',
     format('pgr_aStar(''SELECT id, source, target, arac_cost AS cost, arac_rcost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %%s, %%s, directed => true, factor => %s)', 1 / vmax)),
    ('yaya', 'dijkstra',
     'pgr_dijkstra(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost FROM deney.kenar_xy'', %s, %s, directed => false)'),
    ('yaya', 'bdDijkstra',
     'pgr_bdDijkstra(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost FROM deney.kenar_xy'', %s, %s, directed => false)'),
    ('yaya', 'aStar (öklid)',
     'pgr_aStar(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %s, %s, directed => false, heuristic => 4, factor => 0.999)'),
    ('yaya', 'bdAstar (öklid)',
     'pgr_bdAstar(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %s, %s, directed => false, heuristic => 4, factor => 0.999)'),
    ('yaya', 'aStar (varsayılan h=5)',
     'pgr_aStar(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost, x1, y1, x2, y2 FROM deney.kenar_xy'', %s, %s, directed => false)')
) AS x(kip, ad, sorgu);

PERFORM setseed(public.parametre_sayi('deney_tohum'));
DROP TABLE IF EXISTS deney.cift;
CREATE TABLE deney.cift AS
WITH aday AS (
    SELECT k.kip, d.id, d.geom, row_number() OVER (PARTITION BY k.kip ORDER BY random()) AS sira
    FROM (VALUES ('arac'), ('yaya')) k(kip)
    JOIN ag.dugum d ON CASE k.kip WHEN 'arac' THEN d.ana_arac ELSE d.ana_yaya END
    JOIN public.bolge b ON ST_Within(d.geom, b.sinir)
)
SELECT s.kip, (s.sira + 1) / 2 AS cift_id, s.id AS kaynak, t.id AS hedef,
       ST_Distance(s.geom::geography, t.geom::geography) AS kus_m
FROM aday s JOIN aday t ON t.kip = s.kip AND t.sira = s.sira + 1
WHERE s.sira % 2 = 1 AND s.sira <= 2 * public.parametre_sayi('deney_cift_sayisi');
ALTER TABLE deney.cift ADD PRIMARY KEY (kip, cift_id);

DROP TABLE IF EXISTS deney.yol_sonuc;
CREATE TABLE deney.yol_sonuc (kip text, algoritma text, cift_id int, maliyet double precision,
                              adim int, sure_ms double precision);
FOR a IN SELECT * FROM deney.algoritma ORDER BY sira LOOP
    SELECT * INTO c FROM deney.cift WHERE kip = a.kip ORDER BY cift_id LIMIT 1;
    PERFORM deney.olc(a.sorgu, c.kaynak, c.hedef);
    FOR c IN SELECT * FROM deney.cift WHERE kip = a.kip ORDER BY cift_id LOOP
        SELECT * INTO r FROM deney.olc(a.sorgu, c.kaynak, c.hedef);
        INSERT INTO deney.yol_sonuc VALUES (a.kip, a.ad, c.cift_id, r.maliyet, r.adim, r.sure_ms);
    END LOOP;
END LOOP;

DROP TABLE IF EXISTS deney.taban;
CREATE TABLE deney.taban AS
SELECT k.kip, (deney.olc(al.sorgu, k.source, k.target)).sure_ms
FROM (SELECT 'yaya' AS kip, source, target FROM deney.kenar_xy WHERE yaya_cost > 0 AND source <> target
      ORDER BY id LIMIT 100) k
JOIN deney.algoritma al ON al.kip = k.kip AND al.ad = 'dijkstra';

DROP TABLE IF EXISTS deney.tum_cift;
CREATE TABLE deney.tum_cift (dugum int, kenar bigint, algoritma text, satir bigint, sure_ms double precision);
FOR n IN SELECT unnest(string_to_array(public.parametre_metin('deney_alt_graf'), ','))::int LOOP
    DROP TABLE IF EXISTS deney.alt_kenar;
    CREATE TABLE deney.alt_kenar AS
    WITH m AS (SELECT ST_Centroid(ST_Collect(geom)) AS g FROM public.market WHERE bolge_ici),
    d AS (SELECT dd.id FROM ag.dugum dd, m WHERE dd.ana_yaya ORDER BY dd.geom <-> m.g LIMIT n)
    SELECT k.id, k.source, k.target, k.yaya_cost AS cost, k.yaya_cost AS reverse_cost
    FROM deney.kenar_xy k
    WHERE k.yaya_cost >= 0 AND k.source IN (SELECT id FROM d) AND k.target IN (SELECT id FROM d);

    noktalar := ARRAY(SELECT source FROM deney.alt_kenar GROUP BY source
                      ORDER BY source LIMIT public.parametre_sayi('deney_matris_nokta')::int);
    INSERT INTO deney.tum_cift
    SELECT n, (SELECT count(*) FROM deney.alt_kenar), x.ad, o.satir, o.sure_ms
    FROM (VALUES
        ('floydWarshall', 'pgr_floydWarshall(''SELECT * FROM deney.alt_kenar'', directed => false)'),
        ('johnson',       'pgr_johnson(''SELECT * FROM deney.alt_kenar'', directed => false)'),
        ('dijkstra K×K',  format('pgr_dijkstraCostMatrix(''SELECT * FROM deney.alt_kenar'', %L::bigint[], directed => false)', noktalar))
    ) x(ad, sorgu)
    CROSS JOIN LATERAL deney.olc_sorgu(x.sorgu) o;
END LOOP;

noktalar := ARRAY(SELECT kaynak FROM deney.cift WHERE kip = 'yaya' ORDER BY cift_id
                  LIMIT public.parametre_sayi('deney_matris_nokta')::int);
INSERT INTO deney.tum_cift
SELECT (SELECT count(*) FROM ag.dugum), (SELECT count(*) FROM deney.kenar_xy WHERE yaya_cost >= 0),
       'dijkstra K×K (bütün ağ)', o.satir, o.sure_ms
FROM deney.olc_sorgu(format(
    'pgr_dijkstraCostMatrix(''SELECT id, source, target, yaya_cost AS cost, yaya_cost AS reverse_cost FROM deney.kenar_xy'', %L::bigint[], directed => false)',
    noktalar)) o;
DROP TABLE deney.alt_kenar;
END $yordam$;
COMMENT ON PROCEDURE deney.algoritma_hesapla() IS 'algoritma deneyi';

CALL deney.algoritma_hesapla();
