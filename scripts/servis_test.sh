#!/usr/bin/env bash
# Go servisinin testlerini çalıştırır.
source "$(dirname "$0")/lib.sh"
gerekli go
db_calisiyor_mu

export PGHOST=127.0.0.1 PGPORT="$POSTGRES_PORT" PGDATABASE="$POSTGRES_DB" \
       PGUSER="$POSTGRES_USER" PGPASSWORD="$POSTGRES_PASSWORD"
cd "$KOK/backend"
go vet ./...
go test -count=1 "$@" ./...
