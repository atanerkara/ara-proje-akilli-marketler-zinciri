#!/usr/bin/env bash
# Konum modülünü çalıştırır. Önce 05_market.sh ve 06_nufus.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Parametreler"
psql_db -f /sql/50_konum_parametre.sql

bilgi "Voronoi hizmet alanları ve nüfus"
psql_db -f /sql/51_hizmet_alani.sql

bilgi "Kontroller"
psql_db -f /sql/52_hizmet_alani_kontrol.sql

bilgi "Kapatma ve genişletme adayları"
psql_db -f /sql/53_kapatma_genisletme.sql
psql_db -f /sql/54_kapatma_genisletme_kontrol.sql

bilgi "Erişim (yol ağı) ve market ihtiyacı"
psql_db -f /sql/55_erisim.sql
psql_db -f /sql/56_ihtiyac.sql
psql_db -f /sql/57_erisim_ihtiyac_kontrol.sql

bilgi "Yeniden hesap yordamı: konum.hesapla()"
psql_db -f /sql/58_konum_hesapla.sql
bilgi "Tamam"
