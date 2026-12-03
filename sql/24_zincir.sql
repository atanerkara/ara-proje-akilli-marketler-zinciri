-- zincir şubeleri (isteğe bağlı)

CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE SCHEMA IF NOT EXISTS zincir;
COMMENT ON SCHEMA zincir IS 'zincir şubeleri';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('zincir_ayni_m',         '150', 'Zincir şubesi bu mesafede aynı zincirden bir OSM marketiyle aynı (m)'),
    ('zincir_konumlu_max_m',  '500', 'Adresten konumlanan şubede eşleştirme mesafesi en fazla (m)'),
    ('zincir_sokak_benzerlik', '0.6', 'Adresteki sokak adı ile OSM yol adının en düşük benzerliği (pg_trgm, 0..1)'),
    ('zincir_mahalle_pay_m',  '300', 'Adresteki sokak, adresteki mahallenin bu kadar yakınından geçmeli (m)'),
    ('zincir_max_belirsizlik_m', '1000', 'Adresten konumda noktadan sokak parçasının ucuna en fazla (m); fazlası konumlanmaz')
ON CONFLICT (anahtar) DO NOTHING;

DROP TABLE IF EXISTS zincir.ham CASCADE;
CREATE TABLE zincir.ham (
    zincir text NOT NULL, sube text, adres text, lat double precision, lon double precision,
    kaynak text, tarih date
);
COPY zincir.ham FROM :'dosya' WITH (FORMAT csv, HEADER);
ALTER TABLE zincir.ham ADD COLUMN sira serial PRIMARY KEY;

CREATE OR REPLACE FUNCTION zincir.adres_normal(p text)
RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT trim(regexp_replace(regexp_replace(regexp_replace(regexp_replace(regexp_replace(
        ' ' || regexp_replace(public.ad_normal(coalesce(p, '')), '[^a-z0-9]+', ' ', 'g') || ' ',
        ' (cd|cad|cadd|caddesi|cadesi) ', ' caddesi ', 'g'),
        ' (sk|sok|sokak|sokagi) ',        ' sokak ', 'g'),
        ' (mh|mah|mahallesi|mahalle) ',   ' mahallesi ', 'g'),
        ' (blv|bulvar|bulvari) ',         ' bulvari ', 'g'),
        '\s+', ' ', 'g'))
$$;

CREATE OR REPLACE FUNCTION zincir.adres_parca(adres text, OUT mahalle text, OUT sokak text, OUT sokak_tur text)
LANGUAGE sql IMMUTABLE AS $$
    WITH a AS (SELECT zincir.adres_normal(adres) AS n),
    m AS (SELECT (regexp_match(n, '^(.*?) (mahallesi|koyu)( |$)'))[1] AS mh,
                 coalesce((regexp_match(n, ' (mahallesi|koyu) (.*)$'))[2], n) AS kalan
          FROM a),
    s AS (SELECT mh, regexp_match(kalan, '^(.*?) ?(caddesi|sokak|yolu|bulvari)( |$)') AS r FROM m)
    SELECT s.mh,
           nullif(array_to_string((string_to_array(s.r[1], ' '))[greatest(1, cardinality(string_to_array(s.r[1], ' ')) - 2):], ' '), ''),
           s.r[2]
    FROM s
$$;

CREATE OR REPLACE FUNCTION zincir.yol_parca(ad text, OUT sokak text, OUT sokak_tur text)
LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(r[1], n), r[2]
    FROM (SELECT zincir.adres_normal(ad) AS n) a,
         LATERAL (SELECT regexp_match(a.n, '^(.*) (caddesi|sokak|yolu|bulvari)$') AS r) x
$$;

CREATE OR REPLACE PROCEDURE zincir.market_hesapla()
LANGUAGE plpgsql AS $yordam$
DECLARE
    srid int := public.parametre_sayi('bolge_srid')::int;
    r record;
BEGIN
DROP TABLE IF EXISTS zincir.market CASCADE;
CREATE TABLE zincir.market AS
SELECT h.sira, h.zincir, h.sube, h.adres, h.kaynak, h.tarih,
       public.ad_anahtari(h.zincir) AS anahtar, p.mahalle AS adres_mahalle, p.sokak AS adres_sokak,
       p.sokak_tur AS adres_sokak_tur,
       CASE WHEN h.lat IS NOT NULL THEN 'site' END AS konum,
       NULL::double precision AS belirsizlik_m,
       NULL::text AS mahalle,
       NULL::text AS osm_yol,
       NULL::geometry AS yol_geom,
       (regexp_match(zincir.adres_normal(h.adres), ' no ?([0-9]+)'))[1]::int AS kapi_no,
       CASE WHEN h.lat IS NOT NULL THEN ST_SetSRID(ST_MakePoint(h.lon, h.lat), 4326) END
           ::geometry(Point, 4326) AS geom
FROM zincir.ham h
CROSS JOIN LATERAL zincir.adres_parca(h.adres) p;
ALTER TABLE zincir.market ADD PRIMARY KEY (sira);

FOR r IN SELECT * FROM zincir.market WHERE geom IS NULL AND adres_sokak IS NOT NULL LOOP
    WITH mh AS (
        SELECT ST_Transform(n.geom, srid) AS g FROM nufus.mahalle n
        WHERE r.adres_mahalle IS NOT NULL
          AND (replace(public.ad_normal(regexp_replace(n.ad, ' Mahallesi$', '')), ' ', '')
                   LIKE replace(r.adres_mahalle, ' ', '') || '%'
               OR replace(public.ad_normal(regexp_replace(n.ad, ' Mahallesi$', '')), ' ', '')
                   LIKE '%' || replace(r.adres_mahalle, ' ', ''))
        ORDER BY n.bolge_ici DESC LIMIT 1
    ),
    aday AS (
        SELECT y.name, ST_Transform(y.geom, srid) AS g,
               CASE WHEN yp.sokak = r.adres_sokak
                      OR r.adres_sokak LIKE '% ' || yp.sokak OR yp.sokak LIKE '% ' || r.adres_sokak THEN 1.0
                    ELSE similarity(yp.sokak, r.adres_sokak) END
               + CASE WHEN yp.sokak_tur IS NOT DISTINCT FROM r.adres_sokak_tur THEN 0.1 ELSE 0 END AS puan
        FROM osm.yol y
        CROSS JOIN public.bolge b
        CROSS JOIN LATERAL zincir.yol_parca(y.name) yp
        WHERE y.name IS NOT NULL AND ST_Intersects(y.geom, b.tampon)
          AND CASE WHEN r.adres_mahalle IS NULL
                   THEN yp.sokak = r.adres_sokak AND ST_Intersects(y.geom, b.sinir)
                   ELSE (yp.sokak = r.adres_sokak
                         OR r.adres_sokak LIKE '% ' || yp.sokak OR yp.sokak LIKE '% ' || r.adres_sokak
                         OR similarity(yp.sokak, r.adres_sokak) >= public.parametre_sayi('zincir_sokak_benzerlik'))
                        AND EXISTS (SELECT 1 FROM mh WHERE ST_DWithin(ST_Transform(y.geom, srid), mh.g,
                                        public.parametre_sayi('zincir_mahalle_pay_m')))
              END
    ),
    en AS (SELECT name FROM aday ORDER BY puan DESC, name LIMIT 1),
    parca AS (
        SELECT coalesce(
                   (SELECT nullif(ST_Union(ST_Intersection(a.g, m.g)), 'GEOMETRYCOLLECTION EMPTY'::geometry)
                    FROM aday a, mh m WHERE a.name = (SELECT name FROM en) AND ST_Intersects(a.g, m.g)),
                   (SELECT ST_Union(a.g) FROM aday a WHERE a.name = (SELECT name FROM en))
               ) AS g
    ),
    uzun AS (
        SELECT p.g AS hepsi, d.geom AS g
        FROM parca p
        CROSS JOIN LATERAL ST_Dump(ST_LineMerge(ST_CollectionExtract(p.g, 2))) d
        WHERE p.g IS NOT NULL
        ORDER BY ST_Length(d.geom) DESC LIMIT 1
    ),
    nokta AS (SELECT hepsi, g, ST_LineInterpolatePoint(g, 0.5) AS p FROM uzun)
    UPDATE zincir.market z SET
        geom = ST_Transform(n.p, 4326), konum = 'sokak', yol_geom = n.g,
        belirsizlik_m = ST_MaxDistance(n.p, n.hepsi), osm_yol = (SELECT name FROM en)
    FROM nokta n
    WHERE z.sira = r.sira;
END LOOP;
UPDATE zincir.market SET konum = 'belirsiz', geom = NULL
WHERE konum = 'sokak' AND belirsizlik_m > public.parametre_sayi('zincir_max_belirsizlik_m');
UPDATE zincir.market SET konum = 'yok' WHERE geom IS NULL AND konum IS NULL;

WITH g AS (
    SELECT sira, row_number() OVER w AS i, count(*) OVER (PARTITION BY yol_geom) AS n
    FROM zincir.market WHERE konum = 'sokak'
    WINDOW w AS (PARTITION BY yol_geom ORDER BY kapi_no NULLS LAST, sira)
)
UPDATE zincir.market z SET geom = ST_Transform(ST_LineInterpolatePoint(z.yol_geom, g.i::float / (g.n + 1)), 4326)
FROM g WHERE g.sira = z.sira AND g.n > 1;

UPDATE zincir.market z SET mahalle = n.ad
FROM nufus.mahalle n WHERE z.geom IS NOT NULL AND ST_Intersects(n.geom, z.geom);

ALTER TABLE zincir.market
    ADD COLUMN bolge_ici boolean,
    ADD COLUMN osm_market_id integer,
    ADD COLUMN eslesme_m double precision;
UPDATE zincir.market z SET bolge_ici = ST_Within(z.geom, b.sinir) FROM public.bolge b WHERE z.geom IS NOT NULL;
CREATE INDEX ON zincir.market USING gist (geom);

FOR r IN
    SELECT z.sira, m.id, ST_Distance(z.geom::geography, m.geom::geography) AS d
    FROM zincir.market z
    JOIN (SELECT id, ad, kaynak, kural_sira, geom FROM public.market
          UNION ALL SELECT id, ad, kaynak, kural_sira, geom FROM public.market_haric) m
      ON m.kaynak = 'osm' AND public.ad_anahtari(m.ad) = z.anahtar
     AND ST_DWithin(z.geom::geography, m.geom::geography,
                    CASE WHEN z.konum = 'site' THEN public.parametre_sayi('zincir_ayni_m')
                         ELSE least(greatest(public.parametre_sayi('zincir_ayni_m'), z.belirsizlik_m),
                                    public.parametre_sayi('zincir_konumlu_max_m')) END)
    ORDER BY d
LOOP
    UPDATE zincir.market z SET osm_market_id = r.id, eslesme_m = r.d
    WHERE z.sira = r.sira AND z.osm_market_id IS NULL
      AND NOT EXISTS (SELECT 1 FROM zincir.market x WHERE x.osm_market_id = r.id);
END LOOP;
END $yordam$;
COMMENT ON PROCEDURE zincir.market_hesapla() IS 'Zincir şubelerini konumlar ve OSM ile eşleştirir';
COMMENT ON TABLE zincir.ham IS 'Zincir mağaza listesi (data/ altında)';

CALL zincir.market_hesapla();
