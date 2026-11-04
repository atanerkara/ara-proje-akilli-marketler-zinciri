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
