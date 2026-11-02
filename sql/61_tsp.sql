-- TSP çözüm fonksiyonları

CREATE OR REPLACE FUNCTION tedarik.dizi_ters(a int[])
RETURNS int[] LANGUAGE sql IMMUTABLE AS $$
    SELECT coalesce(array_agg(x ORDER BY o DESC), '{}') FROM unnest(a) WITH ORDINALITY u(x, o)
$$;

CREATE OR REPLACE FUNCTION tedarik.tur_olcu(tur int[],
    OUT maliyet double precision, OUT sure_s double precision, OUT mesafe_m double precision, OUT eksik int)
LANGUAGE sql STABLE AS $$
    SELECT sum(m.maliyet), sum(m.sure_s), sum(m.mesafe_m),
           cardinality(tur) - count(m.kaynak)::int
    FROM generate_subscripts(tur, 1) i
    LEFT JOIN tedarik.matris m
           ON m.kaynak = tur[i]
          AND m.hedef = tur[CASE WHEN i = cardinality(tur) THEN 1 ELSE i + 1 END]
$$;

CREATE OR REPLACE FUNCTION tedarik.tur_maliyet(tur int[])
RETURNS double precision LANGUAGE sql STABLE AS $$ SELECT (tedarik.tur_olcu(tur)).maliyet $$;

CREATE OR REPLACE FUNCTION tedarik.en_yakin_komsu(depo int, subeler int[])
RETURNS int[] LANGUAGE plpgsql STABLE AS $$
DECLARE
    tur int[] := ARRAY[depo];
    kalan int[] := subeler;
    sonraki int;
BEGIN
    WHILE cardinality(kalan) > 0 LOOP
        SELECT m.hedef INTO sonraki FROM tedarik.matris m
        WHERE m.kaynak = tur[cardinality(tur)] AND m.hedef = ANY (kalan)
        ORDER BY m.maliyet, m.hedef LIMIT 1;
        tur := tur || sonraki;
        kalan := array_remove(kalan, sonraki);
    END LOOP;
    RETURN tur;
END $$;

CREATE OR REPLACE FUNCTION tedarik.pgr_tsp_tur(depo int, subeler int[])
RETURNS int[] LANGUAGE plpgsql STABLE AS $$
DECLARE
    noktalar int[] := depo || subeler;
    tur int[];
BEGIN
    -- pgr_TSP simetrik matris istiyor, iki yönün ortalamasını veriyoruz
    SELECT array_agg(t.node::int ORDER BY t.seq) INTO tur
    FROM pgr_TSP(format(
        $q$SELECT a.kaynak AS start_vid, a.hedef AS end_vid, (a.maliyet + b.maliyet) / 2 AS agg_cost
           FROM tedarik.matris a
           JOIN tedarik.matris b ON b.kaynak = a.hedef AND b.hedef = a.kaynak
           WHERE a.kaynak < a.hedef AND a.kaynak = ANY (%L) AND a.hedef = ANY (%L)$q$,
        noktalar, noktalar), start_id => depo) t;
    tur := tur[1:cardinality(tur) - 1];
    IF tedarik.tur_maliyet(depo || tedarik.dizi_ters(tur[2:])) < tedarik.tur_maliyet(tur) THEN
        tur := depo || tedarik.dizi_ters(tur[2:]);
    END IF;
    RETURN tur;
END $$;
