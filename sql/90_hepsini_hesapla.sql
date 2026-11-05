-- bütün modülleri yeniden hesaplama

CREATE OR REPLACE PROCEDURE public.hepsini_hesapla()
LANGUAGE plpgsql AS $$
BEGIN
    CALL public.market_hesapla('osm');
    IF to_regprocedure('overture.market_hesapla()') IS NOT NULL THEN
        CALL overture.market_hesapla();
    END IF;
    IF to_regprocedure('zincir.market_hesapla()') IS NOT NULL THEN
        CALL zincir.market_hesapla();
    END IF;
    CALL public.market_hesapla();
    CALL konum.hesapla();
    CALL tedarik.hesapla();
    CALL musteri.market_hesapla();
END $$;
COMMENT ON PROCEDURE public.hepsini_hesapla() IS 'bütün modül hesapları';
