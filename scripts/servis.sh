#!/usr/bin/env bash
# Go servisini derler ve çalıştırır.
source "$(dirname "$0")/lib.sh"
gerekli go
db_calisiyor_mu

export PGHOST=127.0.0.1 PGPORT="$POSTGRES_PORT" PGDATABASE="$POSTGRES_DB" \
       PGUSER="$POSTGRES_USER" PGPASSWORD="$POSTGRES_PASSWORD"
cd "$KOK/backend"
go build -o bin/server ./cmd/server
exec ./bin/server
