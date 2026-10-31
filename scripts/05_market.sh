#!/usr/bin/env bash
# Marketleri sınıflandırır ve yol ağına bağlar. Önce 04_ag_kur.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Marketler sınıflandırılıyor"
psql_db -f /sql/20_market.sql

bilgi "Kontroller"
psql_db -f /sql/21_market_kontrol.sql
bilgi "Tamam"
