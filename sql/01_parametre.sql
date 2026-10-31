-- parametre tablosu: bölge ve eşik değerleri burada tutulur

CREATE TABLE IF NOT EXISTS public.parametre (
    anahtar  text PRIMARY KEY,
    deger    text NOT NULL,
    aciklama text
);

COMMENT ON TABLE public.parametre IS 'anahtar-değer parametreleri';

CREATE OR REPLACE FUNCTION public.parametre_metin(p_anahtar text)
RETURNS text
LANGUAGE plpgsql STABLE AS $$
DECLARE
    v text;
BEGIN
    SELECT deger INTO v FROM public.parametre WHERE anahtar = p_anahtar;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'parametre bulunamadı: %', p_anahtar;
    END IF;
    RETURN v;
END;
$$;

CREATE OR REPLACE FUNCTION public.parametre_sayi(p_anahtar text)
RETURNS double precision
LANGUAGE sql STABLE AS $$
    SELECT public.parametre_metin(p_anahtar)::double precision;
$$;
