-- TSP sonuç tabloları (tur, durak, rota)

CREATE OR REPLACE PROCEDURE tedarik.tsp_sonuc_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS tedarik.tsp_sonuc CASCADE;
CREATE TABLE tedarik.tsp_sonuc AS
SELECT d.tur AS depo_tur, x.yontem, x.tur, x.maliyet, x.sure_s, x.mesafe_m, x.iyilesme_yuzde
FROM tedarik.depo d, LATERAL tedarik.tsp_coz(d.tur) x;
ALTER TABLE tedarik.tsp_sonuc ADD PRIMARY KEY (depo_tur, yontem);
COMMENT ON TABLE tedarik.tsp_sonuc IS
    'TSP: depo × yöntem; iyilesme_yuzde = rastgele sıraların ortalamasına göre maliyet azalışı';

DROP TABLE IF EXISTS tedarik.tsp_durak CASCADE;
CREATE TABLE tedarik.tsp_durak AS
WITH t AS (
    SELECT depo_tur, tur FROM tedarik.tsp_sonuc WHERE yontem = 'pgr_tsp_iyilestirme'
),
adim AS (
    SELECT t.depo_tur, i AS sira,
           t.tur[CASE WHEN i = 1 THEN cardinality(t.tur) ELSE i - 1 END] AS onceki,
           t.tur[CASE WHEN i > cardinality(t.tur) THEN 1 ELSE i END] AS nokta
    FROM t, generate_series(1, cardinality(t.tur) + 1) i
)
SELECT a.depo_tur, a.sira, a.nokta AS nokta_id, n.tur, n.ad,
       CASE WHEN a.sira = 1 THEN 0 ELSE m.sure_s END AS adim_sure_s,
       CASE WHEN a.sira = 1 THEN 0 ELSE m.mesafe_m END AS adim_mesafe_m,
       n.geom
FROM adim a
JOIN tedarik.tsp_nokta n ON n.nokta_id = a.nokta
LEFT JOIN tedarik.matris m ON m.kaynak = a.onceki AND m.hedef = a.nokta;
ALTER TABLE tedarik.tsp_durak ADD PRIMARY KEY (depo_tur, sira);
ALTER TABLE tedarik.tsp_durak ADD COLUMN mahalle text;
UPDATE tedarik.tsp_durak d SET mahalle = (
    SELECT h.ad FROM nufus.mahalle h WHERE ST_Contains(h.geom, d.geom) LIMIT 1);
COMMENT ON TABLE tedarik.tsp_durak IS 'TSP turunun durakları';

DROP TABLE IF EXISTS tedarik.tsp_rota_cift;
CREATE TABLE tedarik.tsp_rota_cift AS
SELECT d.depo_tur, d.sira, o.dugum AS kaynak, n.dugum AS hedef
FROM tedarik.tsp_durak d
JOIN tedarik.tsp_durak od ON od.depo_tur = d.depo_tur AND od.sira = d.sira - 1
JOIN tedarik.tsp_nokta o ON o.nokta_id = od.nokta_id
JOIN tedarik.tsp_nokta n ON n.nokta_id = d.nokta_id
WHERE o.dugum <> n.dugum;

DROP TABLE IF EXISTS tedarik.tsp_rota CASCADE;
CREATE TABLE tedarik.tsp_rota AS
WITH yol AS (
    SELECT p.start_vid, p.end_vid, p.edge
    FROM pgr_dijkstra('SELECT id, source, target, cost, reverse_cost FROM tedarik.arac_kenar',
                      'SELECT DISTINCT kaynak AS source, hedef AS target FROM tedarik.tsp_rota_cift',
                      directed => true) p
    WHERE p.edge > 0
)
SELECT c.depo_tur, c.sira, ST_Multi(ST_LineMerge(ST_Collect(k.geom)))::geometry(MultiLineString, 4326) AS geom
FROM tedarik.tsp_rota_cift c
JOIN yol y ON y.start_vid = c.kaynak AND y.end_vid = c.hedef
JOIN ag.kenar k ON k.id = y.edge
GROUP BY c.depo_tur, c.sira;
ALTER TABLE tedarik.tsp_rota ADD PRIMARY KEY (depo_tur, sira);
DROP TABLE tedarik.tsp_rota_cift;
COMMENT ON TABLE tedarik.tsp_rota IS 'TSP turunun yol geometrisi';
END $yordam$;
COMMENT ON PROCEDURE tedarik.tsp_sonuc_hesapla() IS 'TSP turları, duraklar ve rota';

CALL tedarik.tsp_sonuc_hesapla();
