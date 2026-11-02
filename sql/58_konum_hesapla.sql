-- konum modülünü baştan hesaplayan yordam

CREATE OR REPLACE PROCEDURE konum.hesapla()
LANGUAGE plpgsql AS $$
BEGIN
    CALL konum.hizmet_alani_hesapla();
    CALL konum.kapatma_genisletme_hesapla();
    CALL konum.erisim_hesapla();
    CALL konum.ihtiyac_hesapla();
END $$;
COMMENT ON PROCEDURE konum.hesapla() IS 'konum modülü hesaplamaları';
