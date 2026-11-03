-- en yakın market ve yaya/araç rotası fonksiyonları

CREATE SCHEMA IF NOT EXISTS musteri;
COMMENT ON SCHEMA musteri IS 'müşteri modülü tabloları';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('musteri_max_baglanti_m', '500', 'Müşteri noktası yol ağına en fazla bu kadar uzak olabilir (m); uzaksa hata')
ON CONFLICT (anahtar) DO NOTHING;

CREATE OR REPLACE PROCEDURE musteri.market_hesapla()
LANGUAGE plpgsql AS $yordam$
BEGIN
DROP TABLE IF EXISTS musteri.market CASCADE;
CREATE TABLE musteri.market AS
SELECT m.id AS market_id, m.ad, m.marka, m.tur, m.bolge_ici, m.geom,
       CASE WHEN y.ana_yaya THEN m.dugum_yaya END AS dugum_yaya, m.dugum_yaya_m,
       m.dugum_arac, m.dugum_arac_m
FROM public.market m
CROSS JOIN LATERAL (SELECT d.ana_yaya FROM ag.dugum d WHERE d.bilesen_yaya IS NOT NULL
                    ORDER BY d.geom <-> m.geom LIMIT 1) y
WHERE m.tur <> 'haric';
ALTER TABLE musteri.market ADD PRIMARY KEY (market_id);
COMMENT ON TABLE musteri.market IS 'müşteri için marketler; dugum_yaya NULL ise yürünemez';
END $yordam$;
COMMENT ON PROCEDURE musteri.market_hesapla() IS 'müşteri market tablosu';

CALL musteri.market_hesapla();

CREATE OR REPLACE FUNCTION musteri.kenar_sql(kip text)
RETURNS text LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    RETURN CASE kip
        WHEN 'yaya' THEN
            'SELECT id, source, target,
                    CASE WHEN yaya_sure_s >= 0 THEN uzunluk_m ELSE -1 END AS cost,
                    CASE WHEN yaya_sure_s >= 0 THEN uzunluk_m ELSE -1 END AS reverse_cost
             FROM ag.kenar'
        WHEN 'arac' THEN
            'SELECT id, source, target, arac_sure_s AS cost, arac_sure_ters_s AS reverse_cost FROM ag.kenar'
        ELSE NULL END;
END $$;

-- müşteri noktasını en yakın kenarın üzerine yerleştiriyoruz (pgr_withPoints)
CREATE OR REPLACE FUNCTION musteri.baglan(nokta geometry, kip text,
    OUT kenar_id bigint, OUT oran double precision, OUT baglanti_m double precision, OUT yol_noktasi geometry)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    srid int := public.parametre_sayi('bolge_srid')::int;
    g_m geometry;
BEGIN
    IF kip NOT IN ('yaya', 'arac') THEN
        RAISE EXCEPTION 'kip yaya ya da arac olmalı: %', kip;
    END IF;
    SELECT a.id INTO kenar_id
    FROM (SELECT k.id, k.geom
          FROM ag.kenar k
          JOIN ag.dugum s ON s.id = k.source
          JOIN ag.dugum t ON t.id = k.target
          WHERE CASE kip WHEN 'yaya' THEN k.yaya_sure_s >= 0 AND s.ana_yaya AND t.ana_yaya
                         ELSE (k.arac_sure_s >= 0 OR k.arac_sure_ters_s >= 0) AND s.ana_arac AND t.ana_arac END
          ORDER BY k.geom <-> nokta
          LIMIT 10) a
    ORDER BY ST_Distance(a.geom::geography, nokta::geography), a.id
    LIMIT 1;
    IF kenar_id IS NOT NULL THEN
        g_m := (SELECT ST_Transform(geom, srid) FROM ag.kenar WHERE id = kenar_id);
        oran := ST_LineLocatePoint(g_m, ST_Transform(nokta, srid));
        yol_noktasi := ST_Transform(ST_LineInterpolatePoint(g_m, oran), 4326);
        baglanti_m := ST_Distance(nokta::geography, yol_noktasi::geography);
    END IF;
    IF kenar_id IS NULL OR baglanti_m > public.parametre_sayi('musteri_max_baglanti_m') THEN
        RAISE EXCEPTION 'Nokta yol ağına çok uzak (% m; sınır musteri_max_baglanti_m = % m)',
            round(baglanti_m::numeric), public.parametre_sayi('musteri_max_baglanti_m')
            USING ERRCODE = 'AM001';
    END IF;
END $$;

CREATE OR REPLACE FUNCTION musteri.kenar_parcasi(geom geometry, oran1 double precision, oran2 double precision)
RETURNS geometry LANGUAGE sql STABLE AS $$
    SELECT ST_Transform(ST_LineSubstring(ST_Transform(geom, public.parametre_sayi('bolge_srid')::int),
                                         oran1, oran2), 4326)
$$;

CREATE OR REPLACE FUNCTION musteri.rota_parca(lon double precision, lat double precision,
                                              hedef_market int, kip text)
RETURNS TABLE (sira int, kenar_id bigint, yol_adi text, uzunluk_m double precision,
               sure_s double precision, geom geometry)
LANGUAGE plpgsql STABLE AS $$
DECLARE
    p geometry := ST_SetSRID(ST_MakePoint(lon, lat), 4326);
    b record;
    m record;
    hedef bigint;
    v double precision := public.parametre_sayi('yaya_hiz_kmh') / 3.6;
BEGIN
    b := musteri.baglan(p, kip);
    SELECT * INTO m FROM musteri.market mm WHERE mm.market_id = hedef_market;
    hedef := CASE kip WHEN 'yaya' THEN m.dugum_yaya ELSE m.dugum_arac END;
    IF hedef IS NULL THEN
        RAISE EXCEPTION 'Market % bu kiple ulaşılabilir değil (%)', hedef_market, kip
            USING ERRCODE = 'AM002';
    END IF;

    RETURN QUERY
    WITH yol AS (
        SELECT w.path_seq, w.node, w.edge, w.cost, lead(w.node) OVER (ORDER BY w.path_seq) AS sonraki
        FROM pgr_withPoints(musteri.kenar_sql(kip),
                            format('SELECT 1 AS pid, %s AS edge_id, %s::float8 AS fraction', b.kenar_id, b.oran),
                            -1, hedef, 'b', directed => kip = 'arac') w
    ),
    parca AS (
        SELECT y.path_seq, k.id, k.name,
               CASE
                   WHEN y.node = -1 AND y.sonraki = k.target THEN musteri.kenar_parcasi(k.geom, b.oran, 1)
                   WHEN y.node = -1 THEN ST_Reverse(musteri.kenar_parcasi(k.geom, 0, b.oran))
                   WHEN y.node = k.source THEN k.geom
                   ELSE ST_Reverse(k.geom)
               END AS g,
               y.cost
        FROM yol y JOIN ag.kenar k ON k.id = y.edge
    )
    SELECT 0, NULL::bigint, 'bağlantı'::text, b.baglanti_m, b.baglanti_m / v, ST_MakeLine(p, b.yol_noktasi)
    UNION ALL
    SELECT pa.path_seq, pa.id, pa.name, ST_Length(pa.g::geography),
           CASE kip WHEN 'yaya' THEN ST_Length(pa.g::geography) / v ELSE pa.cost END, pa.g
    FROM parca pa
    UNION ALL
    SELECT 1000000, NULL, 'bağlantı', CASE kip WHEN 'yaya' THEN m.dugum_yaya_m ELSE m.dugum_arac_m END,
           CASE kip WHEN 'yaya' THEN m.dugum_yaya_m ELSE m.dugum_arac_m END / v,
           ST_MakeLine((SELECT d.geom FROM ag.dugum d WHERE d.id = hedef), m.geom)
    ORDER BY 1;
END $$;

CREATE OR REPLACE FUNCTION musteri.rota(lon double precision, lat double precision,
                                        market_id int, kip text DEFAULT 'yaya')
RETURNS TABLE (mesafe_m double precision, sure_s double precision, baglanti_m double precision,
               geom geometry(LineString, 4326))
LANGUAGE sql STABLE AS $$
    SELECT sum(r.uzunluk_m), sum(r.sure_s), sum(r.uzunluk_m) FILTER (WHERE r.kenar_id IS NULL),
           ST_MakeLine(r.geom ORDER BY r.sira)::geometry(LineString, 4326)
    FROM musteri.rota_parca(lon, lat, market_id, kip) r
$$;

CREATE OR REPLACE FUNCTION musteri.rota_adim(lon double precision, lat double precision,
                                             market_id int, kip text DEFAULT 'yaya')
RETURNS TABLE (adim int, yol_adi text, mesafe_m double precision, sure_s double precision)
LANGUAGE sql STABLE AS $$
    WITH r AS (
        SELECT r.*, coalesce(r.yol_adi, '(isimsiz yol)') AS ad,
               coalesce(r.yol_adi, '(isimsiz yol)')
                   IS DISTINCT FROM lag(coalesce(r.yol_adi, '(isimsiz yol)')) OVER (ORDER BY r.sira) AS yeni
        FROM musteri.rota_parca(lon, lat, market_id, kip) r
    ),
    g AS (SELECT r.*, sum(r.yeni::int) OVER (ORDER BY r.sira) AS grup FROM r)
    SELECT grup::int, min(ad), sum(uzunluk_m), sum(sure_s)
    FROM g GROUP BY grup ORDER BY grup
$$;
