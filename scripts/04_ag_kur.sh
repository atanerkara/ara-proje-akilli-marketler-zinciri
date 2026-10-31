#!/usr/bin/env bash
# Yönlendirme grafını SQL ile kurar. Önce 03_osm_yukle.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Yol türü parametreleri"
psql_db -f /sql/10_ag_yol_turu.sql

bilgi "Graf kuruluyor"
psql_db -f /sql/11_ag_kur.sql

bilgi "Kontroller"
psql_db -f /sql/12_ag_kontrol.sql
bilgi "Tamam"
