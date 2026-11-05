#!/usr/bin/env bash
# Müşteri fonksiyonlarını oluşturur. Önce 05_market.sh çalışmalı.
source "$(dirname "$0")/lib.sh"
gerekli docker
db_calisiyor_mu

bilgi "Müşteri fonksiyonları"
psql_db -f /sql/70_musteri.sql

bilgi "Kontroller"
psql_db -f /sql/71_musteri_kontrol.sql

bilgi "Bütün modülleri yeniden hesaplayan yordam: public.hepsini_hesapla()"
psql_db -f /sql/90_hepsini_hesapla.sql
bilgi "Tamam"
