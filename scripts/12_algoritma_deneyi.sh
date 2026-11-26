#!/usr/bin/env bash
# En kısa yol algoritmalarını karşılaştırır. Önce 05_market.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Deney (süreler makineye göre değişir)"
psql_db -f /sql/80_algoritma_deneyi.sql

bilgi "Özet"
psql_db -f /sql/81_algoritma_deneyi_ozet.sql
bilgi "Tamam"
