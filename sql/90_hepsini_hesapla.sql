-- bütün modülleri yeniden hesaplama

CREATE OR REPLACE PROCEDURE public.hepsini_hesapla()
LANGUAGE plpgsql AS $$
BEGIN
    CALL public.market_hesapla();
    CALL konum.hesapla();
    CALL tedarik.hesapla();
    CALL musteri.market_hesapla();
END $$;
COMMENT ON PROCEDURE public.hepsini_hesapla() IS 'bütün modül hesapları';
