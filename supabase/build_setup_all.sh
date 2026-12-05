#!/usr/bin/env bash
# Łączy wszystkie migracje w jeden plik do wklejenia w Supabase → SQL Editor.
set -euo pipefail
cd "$(dirname "$0")"
{
  echo "-- SYNX — pełna instalacja bazy danych (wygenerowane z folderu migrations/)."
  echo "-- Wklej całość w Supabase → SQL Editor → Run. Uruchamiaj tylko raz, na nowym projekcie."
  for f in migrations/*.sql; do echo; echo "-- ===== $f ====="; cat "$f"; done
} > setup_all.sql
echo "Zapisano supabase/setup_all.sql"
