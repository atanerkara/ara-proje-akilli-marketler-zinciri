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
