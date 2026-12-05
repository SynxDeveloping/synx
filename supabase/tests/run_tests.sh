#!/usr/bin/env bash
# Uruchamia migracje SYNX na czystej lokalnej bazie i testy bezpieczeństwa.
# Użycie: PGHOST=... PGPORT=... PGUSER=postgres ./run_tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
P="psql -v ON_ERROR_STOP=1 -q"
$P -c "drop database if exists synx_test" -c "create database synx_test"
$P -d synx_test -f tests/supabase_stub.sql
for f in migrations/*.sql; do $P -d synx_test -f "$f"; done
for t in tests/*test.sql; do $P -d synx_test -f "$t"; done
