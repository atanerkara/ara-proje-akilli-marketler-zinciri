-- konum modülü parametreleri

CREATE SCHEMA IF NOT EXISTS konum;
COMMENT ON SCHEMA konum IS 'konum modülü tabloları';

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('konum_mini_yuru_m',          '500',  'Mini markete erişim: yürüme mesafesi, yol ağı üzerinden (m)'),
    ('konum_super_yuru_m',         '1000', 'Süper markete erişim: yürüme mesafesi, yol ağı üzerinden (m)'),
    ('konum_seyrek_yogunluk_km2',  '500',  'Bu yoğunluğun altındaki mahallelerde araç ölçütü kullanılır (kişi/km²)'),
    ('konum_mini_arac_dk',         '5',    'Seyrek bölgede mini markete erişim (dk, varsayım)'),
    ('konum_super_arac_dk',        '10',   'Seyrek bölgede süper markete erişim: araç süresi (dk)'),
    ('konum_asiri_yuk_kat',        '2',    'Aşırı yük: hizmet alanı nüfusu > medyan × bu değer'),
    ('konum_dusuk_yuk_kat',        '0.25', 'Düşük yük: hizmet alanı nüfusu < medyan × bu değer'),
    ('konum_kapatma_komsu_m',      '300',  'Kapatma adayı: bu mesafe içinde aynı türden başka market olmalı (m)'),
    ('konum_ihtiyac_min_kat',      '0.5',  'Market ihtiyacı: hizmet açığındaki nüfus >= medyan × bu değer'),
    ('konum_izgara_m',             '250',  'Erişim analizi ızgara hücresi kenarı (m)'),
    ('konum_yerlesim_yol_turleri', 'residential,living_street,unclassified',
                                           'Yerleşim yolu sayılan highway türleri; nüfus mahalle içinde bu yolların uzunluğuna göre dağıtılır')
ON CONFLICT (anahtar) DO NOTHING;
