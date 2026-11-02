#!/usr/bin/env bash
# Tedarik modülünü çalıştırır. Önce 07_depo.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Maliyet matrisi"
psql_db -f /sql/60_tsp_matris.sql

bilgi "TSP fonksiyonları"
psql_db -f /sql/61_tsp.sql

bilgi "TSP: iki depo, bütün yöntemler"
psql_db -f /sql/62_tsp_sonuc.sql

bilgi "Kontroller"
psql_db -f /sql/63_tsp_kontrol.sql

bilgi "Yeniden hesap yordamı: tedarik.hesapla()"
psql_db -f /sql/64_tedarik_hesapla.sql
bilgi "Tamam"
