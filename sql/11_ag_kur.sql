-- OSM yollarını kavşaklarda bölüp yönlendirme grafını kurar

DROP TABLE IF EXISTS ag.kenar CASCADE;
DROP TABLE IF EXISTS ag.dugum CASCADE;

CREATE TABLE ag.kenar AS
-- yolları birden fazla yolun paylaştığı düğümlerden bölüyoruz
WITH yol_dugum AS (
    SELECT y.way_id, d.node_id, d.idx, cardinality(y.nodes) AS n
    FROM osm.yol y
    JOIN ag.yol_turu t USING (highway)
    CROSS JOIN LATERAL unnest(y.nodes) WITH ORDINALITY AS d(node_id, idx)
),
paylasilan AS (
    SELECT node_id FROM yol_dugum GROUP BY node_id HAVING count(*) > 1
),
bolme AS (
    SELECT yd.way_id, yd.idx, yd.node_id
    FROM yol_dugum yd
    WHERE yd.idx = 1 OR yd.idx = yd.n
       OR yd.node_id IN (SELECT node_id FROM paylasilan)
),
parca AS (
    SELECT way_id,
           idx                         AS i1,
           lead(idx)     OVER w        AS i2,
           node_id                     AS source,
           lead(node_id) OVER w        AS target,
           row_number()  OVER w        AS sira
    FROM bolme
    WINDOW w AS (PARTITION BY way_id ORDER BY idx)
)
SELECT
    row_number() OVER (ORDER BY p.way_id, p.sira)::bigint     AS id,
    p.way_id,
    p.sira,
    p.source,
    p.target,
    y.highway,
    y.name,
    y.tags,
    ST_MakeLine(ARRAY(SELECT ST_PointN(y.geom, k::int)
                      FROM generate_series(p.i1, p.i2) AS k))  AS geom
FROM parca p
JOIN osm.yol y USING (way_id)
WHERE p.i2 IS NOT NULL;

DELETE FROM ag.kenar WHERE source = target AND ST_Length(geom) = 0;

ALTER TABLE ag.kenar
    ADD COLUMN uzunluk_m    double precision,
    ADD COLUMN yon          smallint,
    ADD COLUMN arac_erisim  text,
    ADD COLUMN arac_ileri   boolean,
    ADD COLUMN arac_geri    boolean,
    ADD COLUMN yaya         boolean,
    ADD COLUMN arac_hiz_kmh real;

UPDATE ag.kenar SET
    uzunluk_m = ST_Length(geom::geography),
    yon = CASE
        WHEN tags->>'oneway' IN ('yes', 'true', '1')   THEN  1
        WHEN tags->>'oneway' IN ('-1', 'reverse')      THEN -1
        WHEN tags->>'oneway' = 'no'                    THEN  0
        WHEN tags->>'junction' IN ('roundabout', 'circular')
          OR highway = 'motorway'                      THEN  1
        ELSE 0
    END,
    arac_erisim = coalesce(tags->>'motorcar', tags->>'motor_vehicle',
                           tags->>'vehicle', tags->>'access', 'yes');

UPDATE ag.kenar k SET
    arac_hiz_kmh = t.hiz_kmh,
    arac_ileri = t.arac AND k.arac_erisim NOT IN ('no', 'private', 'agricultural', 'forestry') AND k.yon >= 0,
    arac_geri  = t.arac AND k.arac_erisim NOT IN ('no', 'private', 'agricultural', 'forestry') AND k.yon <= 0,
    yaya = t.yaya
        AND coalesce(k.tags->>'foot', k.tags->>'access', 'yes') NOT IN ('no', 'private')
FROM ag.yol_turu t
WHERE t.highway = k.highway;

ALTER TABLE ag.kenar
    ADD COLUMN arac_sure_s      double precision GENERATED ALWAYS AS (
        CASE WHEN arac_ileri THEN uzunluk_m / (arac_hiz_kmh / 3.6) ELSE -1 END) STORED,
    ADD COLUMN arac_sure_ters_s double precision GENERATED ALWAYS AS (
        CASE WHEN arac_geri  THEN uzunluk_m / (arac_hiz_kmh / 3.6) ELSE -1 END) STORED;

ALTER TABLE ag.kenar ADD COLUMN yaya_sure_s double precision;
UPDATE ag.kenar SET yaya_sure_s =
    CASE WHEN yaya THEN uzunluk_m / (public.parametre_sayi('yaya_hiz_kmh') / 3.6) ELSE -1 END;

ALTER TABLE ag.kenar ADD PRIMARY KEY (id);
CREATE INDEX ON ag.kenar (source);
CREATE INDEX ON ag.kenar (target);
CREATE INDEX ON ag.kenar USING gist (geom);

-- bağlı bileşenlerden en büyüğü ana bileşen kabul edilir
CREATE TABLE ag.dugum AS
SELECT DISTINCT ON (id) id, geom
FROM (
    SELECT source AS id, ST_StartPoint(geom) AS geom FROM ag.kenar
    UNION ALL
    SELECT target,       ST_EndPoint(geom)           FROM ag.kenar
) uclar
ORDER BY id;

ALTER TABLE ag.dugum ADD PRIMARY KEY (id);
CREATE INDEX ON ag.dugum USING gist (geom);

ALTER TABLE ag.dugum ADD COLUMN bilesen_yaya bigint, ADD COLUMN bilesen_arac bigint;

UPDATE ag.dugum d SET bilesen_yaya = c.component
FROM pgr_connectedComponents(
    'SELECT id, source, target, yaya_sure_s AS cost, yaya_sure_s AS reverse_cost
     FROM ag.kenar WHERE yaya') c
WHERE d.id = c.node;

UPDATE ag.dugum d SET bilesen_arac = c.component
FROM pgr_strongComponents(
    'SELECT id, source, target, arac_sure_s AS cost, arac_sure_ters_s AS reverse_cost
     FROM ag.kenar WHERE arac_ileri OR arac_geri') c
WHERE d.id = c.node;

ALTER TABLE ag.dugum ADD COLUMN ana_yaya boolean, ADD COLUMN ana_arac boolean;

UPDATE ag.dugum SET
    ana_yaya = bilesen_yaya = (SELECT bilesen_yaya FROM ag.dugum WHERE bilesen_yaya IS NOT NULL
                               GROUP BY 1 ORDER BY count(*) DESC LIMIT 1),
    ana_arac = bilesen_arac = (SELECT bilesen_arac FROM ag.dugum WHERE bilesen_arac IS NOT NULL
                               GROUP BY 1 ORDER BY count(*) DESC LIMIT 1);
UPDATE ag.dugum SET ana_yaya = coalesce(ana_yaya, false), ana_arac = coalesce(ana_arac, false);

COMMENT ON TABLE ag.kenar IS 'Kavşaklarda bölünmüş yol parçaları; maliyetler saniye, -1 = geçilemez';
COMMENT ON TABLE ag.dugum IS 'Kavşaklar ve yol uçları (id = OSM düğüm kimliği)';

ANALYZE ag.kenar;
ANALYZE ag.dugum;
