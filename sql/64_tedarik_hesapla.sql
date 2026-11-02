-- tedarik modülünü baştan hesaplayan yordam

CREATE OR REPLACE PROCEDURE tedarik.hesapla()
LANGUAGE plpgsql AS $$
BEGIN
    CALL tedarik.depo_hesapla();
    CALL tedarik.tsp_matris_hesapla();
    CALL tedarik.tsp_sonuc_hesapla();
END $$;
COMMENT ON PROCEDURE tedarik.hesapla() IS 'tedarik modülü hesaplamaları';
