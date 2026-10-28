-- aktif bölgenin sınırı ve tamponu

DROP TABLE IF EXISTS public.bolge;

CREATE TABLE public.bolge AS
SELECT
    s.relation_id,
    s.name                                                         AS ad,
    s.geom                                                         AS sinir,
    ST_Transform(
        ST_Buffer(ST_Transform(s.geom, srid), tampon_m),
        4326)                                                      AS tampon,
    ST_Area(ST_Transform(s.geom, srid)) / 1e6                      AS alan_km2
FROM osm.sinir s,
     LATERAL (SELECT public.parametre_sayi('bolge_srid')::int AS srid,
                     public.parametre_sayi('bolge_tampon_m')     AS tampon_m) p
WHERE s.relation_id = public.parametre_sayi('bolge_osm_relation')::bigint;

DO $$
DECLARE n int;
BEGIN
    SELECT count(*) INTO n FROM public.bolge;
    IF n <> 1 THEN
        RAISE EXCEPTION 'bolge tablosunda % satır var, 1 bekleniyordu (bolge_osm_relation doğru mu?)', n;
    END IF;
END $$;

ALTER TABLE public.bolge ADD PRIMARY KEY (relation_id);
CREATE INDEX ON public.bolge USING gist (sinir);
CREATE INDEX ON public.bolge USING gist (tampon);

COMMENT ON TABLE public.bolge IS 'aktif bölge sınırı ve tamponu';
