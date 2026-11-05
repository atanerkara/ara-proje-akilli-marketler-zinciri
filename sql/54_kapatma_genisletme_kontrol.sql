-- kapatma/genişletme kontrolleri

\pset footer off

\echo '1. Kapatma: düşük yüklülerin kaçı kurala uyuyor, kaçı sıralı seçimden sonra öneriliyor'
SELECT (SELECT count(*) FROM konum.hizmet_alani WHERE bolge_ici AND yuk = 'dusuk') AS dusuk_yuk,
       count(*) AS kurala_uyan,
       count(*) FILTER (WHERE kapat_oneri) AS kapat_oneri,
       count(*) FILTER (WHERE alternatif_de_aday) AS alternatifi_de_aday
FROM konum.kapatma_aday;

\echo '2. Tutarlılık: önerilen her kapatmanın açık kalan bir alternatifi olmalı (0 beklenir)'
SELECT count(*) AS alternatifsiz
FROM konum.kapatma_aday ka
WHERE ka.kapat_oneri
  AND (ka.kalan_alternatif_id IS NULL
       OR EXISTS (SELECT 1 FROM konum.kapatma_aday x WHERE x.market_id = ka.kalan_alternatif_id AND x.kapat_oneri));

\echo '3. Kapatma adayları (yürüme = yaya ağı, kuş = düz çizgi; yeni yük: alternatif, üst sınır)'
SELECT coalesce(ka.ad, '(isimsiz)') AS ad, ka.tur, round(ka.nufus) AS nufus,
       coalesce(ka.alternatif_ad, '(isimsiz)') AS en_yakin_alternatif,
       round(ka.alternatif_yuru_m) AS yuru_m, round(ka.alternatif_kus_m) AS kus_m,
       ka.kapat_oneri,
       coalesce(m.ad, '') AS kalan_alternatif,
       round(ka.kalan_alternatif_yeni_yuk_orani::numeric, 2) AS yeni_yuk_orani
FROM konum.kapatma_aday ka
LEFT JOIN public.market m ON m.id = ka.kalan_alternatif_id
ORDER BY ka.nufus;

\echo '4. Kurala uymayan düşük yüklüler (eşik içinde aynı türden market yok)'
SELECT coalesce(ha.ad, '(isimsiz)') AS ad, ha.tur, round(ha.nufus) AS nufus
FROM konum.hizmet_alani ha
WHERE ha.bolge_ici AND ha.yuk = 'dusuk'
  AND NOT EXISTS (SELECT 1 FROM konum.kapatma_aday ka WHERE ka.market_id = ha.market_id);

\echo '5. Genişletme adayları (aşırı yüklü mini); süper_erisimde: yürüme eşiği içinde süper market var'
SELECT coalesce(g.ad, '(isimsiz)') AS ad, round(g.nufus) AS nufus, round(g.yuk_orani::numeric, 1) AS yuk_orani,
       round(g.alan_km2::numeric, 2) AS km2, coalesce(g.en_yakin_super_ad, '(isimsiz)') AS en_yakin_super,
       round(g.en_yakin_super_yuru_m) AS super_yuru_m, g.super_erisimde
FROM konum.genisletme_aday g ORDER BY g.nufus DESC;

\echo '6. Doğrulama: yürüme mesafesi kuş uçuşundan kısa olamaz (0 beklenir)'
SELECT count(*) AS hatali FROM konum.kapatma_aday WHERE alternatif_yuru_m < alternatif_kus_m - 1;
