#!/usr/bin/env bash
# Przygotowanie projektu SYNX do budowania (GitHub Actions lub ręcznie).
# Tworzy brakujące projekty platform, ustawia nazwę/uprawnienia/podpisywanie,
# generuje ikony i ekran startowy oraz plik konfiguracji serwera.
#
# Zmienne środowiskowe (opcjonalne):
#   SUPABASE_URL, SUPABASE_ANON_KEY  — adres i klucz publiczny projektu Supabase
#   SYNX_ENV                          — dev / prod
set -euo pipefail
cd "$(dirname "$0")/.."
PY="$(command -v python3 || command -v python)"
export PYTHONIOENCODING=utf-8  # polskie znaki w konsoli Windows

flutter create --platforms=android,ios,windows,macos,web --org pl.synx --project-name synx . >/dev/null
# `flutter create` dodaje przykładowy test licznika — nie dotyczy SYNX
if [ -f test/widget_test.dart ] && grep -q "MyApp" test/widget_test.dart; then rm test/widget_test.dart; fi

"$PY" tool/prepare_platforms.py
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create

mkdir -p env
VERSION="$(grep '^version:' pubspec.yaml | sed 's/version: *//; s/+.*//' | tr -d '[:space:]')"
if [ -n "${SUPABASE_URL:-}" ] && [ -n "${SUPABASE_ANON_KEY:-}" ]; then
  printf '{\n  "SYNX_ENV": "%s",\n  "SYNX_VERSION": "%s",\n  "SUPABASE_URL": "%s",\n  "SUPABASE_ANON_KEY": "%s"\n}\n' \
    "${SYNX_ENV:-prod}" "$VERSION" "$SUPABASE_URL" "$SUPABASE_ANON_KEY" > env/prod.json
  echo "Konfiguracja serwera: $SUPABASE_URL"
elif [ -f env/public.json ]; then
  # Publiczna konfiguracja zapisana w repozytorium (adres + klucz publishable — bezpieczne)
  "$PY" -c "import json,sys; d=json.load(open('env/public.json')); d['SYNX_VERSION']=sys.argv[1]; json.dump(d, open('env/prod.json','w'), indent=2)" "$VERSION"
  echo "Konfiguracja serwera: env/public.json"
else
  sed "s/\"SYNX_ENV\": \"dev\"/\"SYNX_ENV\": \"dev\", \"SYNX_VERSION\": \"$VERSION\"/" env/example.json > env/prod.json
  echo "::warning::Brak sekretów SUPABASE_URL / SUPABASE_ANON_KEY — aplikacja pokaże ekran 'brak połączenia z bazą'."
fi
