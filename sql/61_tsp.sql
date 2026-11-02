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

CREATE OR REPLACE FUNCTION tedarik.yerel_arama(tur int[])
RETURNS int[] LANGUAGE plpgsql STABLE AS $$
DECLARE
    n int := cardinality(tur);
    en_iyi double precision := tedarik.tur_maliyet(tur);
    aday int[];
    m double precision;
    iyilesti boolean := true;
    i int; j int;
BEGIN
    -- 2-opt ve yer değiştirme ile tur iyileştirme
    WHILE iyilesti LOOP
        iyilesti := false;
        <<iki_opt>>
        FOR i IN 2 .. n - 1 LOOP
            FOR j IN i + 1 .. n LOOP
                aday := tur[1:i - 1] || tedarik.dizi_ters(tur[i:j]) || tur[j + 1:n];
                m := tedarik.tur_maliyet(aday);
                IF m < en_iyi - 1e-9 THEN
                    tur := aday; en_iyi := m; iyilesti := true;
                    EXIT iki_opt;
                END IF;
            END LOOP;
        END LOOP;
        CONTINUE WHEN iyilesti;
        <<yer>>
        FOR i IN 2 .. n LOOP
            FOR j IN 1 .. n - 1 LOOP
                CONTINUE WHEN j = i - 1;
                aday := (tur[1:i - 1] || tur[i + 1:n]);
                aday := aday[1:j] || tur[i] || aday[j + 1:n - 1];
                m := tedarik.tur_maliyet(aday);
                IF m < en_iyi - 1e-9 THEN
                    tur := aday; en_iyi := m; iyilesti := true;
                    EXIT yer;
                END IF;
            END LOOP;
        END LOOP;
    END LOOP;
    RETURN tur;
END $$;

CREATE OR REPLACE FUNCTION tedarik.rastgele_turlar(depo int, subeler int[], sayi int, tohum double precision)
RETURNS TABLE (deneme int, tur int[]) LANGUAGE plpgsql VOLATILE AS $$
BEGIN
    PERFORM setseed(tohum);
    FOR deneme IN 1 .. sayi LOOP
        SELECT depo || array_agg(s ORDER BY random()) INTO tur
        FROM unnest(subeler) s;
        RETURN NEXT;
    END LOOP;
END $$;

CREATE OR REPLACE FUNCTION tedarik.tsp_coz(depo_tur text, subeler int[] DEFAULT NULL)
RETURNS TABLE (yontem text, tur int[], maliyet double precision, sure_s double precision,
               mesafe_m double precision, iyilesme_yuzde double precision)
LANGUAGE plpgsql VOLATILE AS $$
DECLARE
    depo int;
    ss int[];
    sayi int := public.parametre_sayi('tsp_rastgele_sayi')::int;
    tohum double precision := public.parametre_sayi('tsp_tohum');
    ort record;
    turlar text[] := ARRAY['rastgele_en_iyi', 'en_yakin_komsu', 'pgr_tsp', 'pgr_tsp_iyilestirme'];
    k int;
    o record;
BEGIN
    SELECT nokta_id INTO depo FROM tedarik.tsp_nokta n WHERE n.tur = 'depo' AND n.depo_tur = tsp_coz.depo_tur;
    IF depo IS NULL THEN RAISE EXCEPTION 'depo yok: %', depo_tur; END IF;
    ss := coalesce(subeler, (SELECT array_agg(nokta_id ORDER BY nokta_id) FROM tedarik.tsp_nokta n WHERE n.tur = 'sube'));

    SELECT avg(x.maliyet) AS maliyet, avg(x.sure_s) AS sure_s, avg(x.mesafe_m) AS mesafe_m INTO ort
    FROM tedarik.rastgele_turlar(depo, ss, sayi, tohum) rt, LATERAL tedarik.tur_olcu(rt.tur) x;
    yontem := 'rastgele_ortalama'; tur := NULL;
    maliyet := ort.maliyet; sure_s := ort.sure_s; mesafe_m := ort.mesafe_m; iyilesme_yuzde := 0;
    RETURN NEXT;

    FOR k IN 1 .. cardinality(turlar) LOOP
        yontem := turlar[k];
        tur := CASE yontem
            WHEN 'rastgele_en_iyi' THEN
                (SELECT rt.tur FROM tedarik.rastgele_turlar(depo, ss, sayi, tohum) rt
                 ORDER BY tedarik.tur_maliyet(rt.tur) LIMIT 1)
            WHEN 'en_yakin_komsu' THEN tedarik.en_yakin_komsu(depo, ss)
            WHEN 'pgr_tsp' THEN tedarik.pgr_tsp_tur(depo, ss)
            WHEN 'pgr_tsp_iyilestirme' THEN tedarik.yerel_arama(tur)
        END;
        o := tedarik.tur_olcu(tur);
        maliyet := o.maliyet; sure_s := o.sure_s; mesafe_m := o.mesafe_m;
        iyilesme_yuzde := 100 * (ort.maliyet - o.maliyet) / ort.maliyet;
        RETURN NEXT;
    END LOOP;
END $$;
