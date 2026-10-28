-- yol türlerine göre araç/yaya erişimi ve hızlar

CREATE SCHEMA IF NOT EXISTS ag;
COMMENT ON SCHEMA ag IS 'yönlendirme grafı tabloları';

CREATE TABLE IF NOT EXISTS ag.yol_turu (
    highway   text PRIMARY KEY,
    arac      boolean NOT NULL,
    yaya      boolean NOT NULL,
    hiz_kmh   real,
    aciklama  text
);

COMMENT ON TABLE ag.yol_turu IS
    'OSM highway türüne göre erişim ve varsayılan hız. Hızlar şehir içi ortalama seyir hızı varsayımıdır.';

INSERT INTO ag.yol_turu (highway, arac, yaya, hiz_kmh, aciklama) VALUES
    ('motorway',       true,  false, 90, 'Otoyol'),
    ('motorway_link',  true,  false, 50, 'Otoyol bağlantı yolu'),
    ('trunk',          true,  true,  70, 'Ana arter / devlet yolu'),
    ('trunk_link',     true,  true,  40, NULL),
    ('primary',        true,  true,  50, 'Birinci derece yol'),
    ('primary_link',   true,  true,  40, NULL),
    ('secondary',      true,  true,  40, 'İkinci derece yol'),
    ('secondary_link', true,  true,  30, NULL),
    ('tertiary',       true,  true,  35, 'Üçüncü derece yol'),
    ('tertiary_link',  true,  true,  30, NULL),
    ('unclassified',   true,  true,  30, 'Sınıflandırılmamış küçük yol'),
    ('residential',    true,  true,  25, 'Mahalle içi sokak'),
    ('living_street',  true,  true,  10, 'Yaya öncelikli sokak'),
    ('service',        true,  true,  15, 'Servis yolu, otopark içi'),
    ('road',           true,  true,  25, 'Türü bilinmeyen yol'),
    ('track',          false, true,  NULL, 'Orman/tarla yolu: araç için dışarıda bırakıldı'),
    ('pedestrian',     false, true,  NULL, 'Yaya yolu'),
    ('footway',        false, true,  NULL, 'Yaya yolu, kaldırım'),
    ('path',           false, true,  NULL, 'Patika'),
    ('steps',          false, true,  NULL, 'Merdiven'),
    ('cycleway',       false, true,  NULL, 'Bisiklet yolu'),
    ('bridleway',      false, true,  NULL, 'Atlı yolu'),
    ('corridor',       false, true,  NULL, 'Bina içi koridor')
ON CONFLICT (highway) DO NOTHING;

INSERT INTO public.parametre (anahtar, deger, aciklama) VALUES
    ('yaya_hiz_kmh', '4.8', 'Yaya ortalama yürüme hızı (km/sa)')
ON CONFLICT (anahtar) DO NOTHING;
