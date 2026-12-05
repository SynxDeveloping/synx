# SYNX

System do zarządzania firmą: jedna aplikacja na **Androida, iPhone'a i Windows** (macOS przygotowany),
jedno konto, jedna wspólna baza danych, praca także bez internetu.

**Moduły:** Dashboard · Kalendarz (dzień / tydzień / miesiąc) · Zadania (lista i Kanban) · Projekty
(z zadaniami, notatkami, dokumentami i historią) · Notatki · Powiadomienia · Ustawienia
(profil, hasło, motyw, urządzenia, firma i moduły, zespół i role, kategorie i tagi, aktualizacje).

Instrukcja uruchomienia krok po kroku jest w dokumencie „SYNX — Instrukcja uruchomienia”.

## Struktura

```
synx/
├── app/                        Aplikacja Flutter (jeden kod na wszystkie platformy)
│   ├── lib/
│   │   ├── main.dart, app.dart Start, motyw, ekran powitalny
│   │   ├── core/               Fundament
│   │   │   ├── app_controller  Start, logowanie, wybór użytkownika
│   │   │   ├── auth/           Bezpieczne przechowywanie sesji (sejf systemu)
│   │   │   ├── data/           Modele i repozytorium (wszystkie operacje na danych)
│   │   │   ├── sync/           Lokalna baza offline + synchronizacja z Supabase
│   │   │   ├── l10n/           Teksty interfejsu (polski; kolejne języki = nowa klasa)
│   │   │   ├── theme/          Kolory i motyw czarno-złoty
│   │   │   └── utils/          Daty po polsku, identyfikatory
│   │   ├── features/           Ekrany: auth, shell (nawigacja), dashboard, calendar,
│   │   │                       tasks, projects, notes, notifications, settings, search
│   │   └── shared/widgets/     Wspólne komponenty (logo, karty, formularze, wybory)
│   ├── assets/brand/           Logo i ikony (tool/make_brand_assets.py)
│   ├── assets/fonts/           Manrope i Inter (licencja OFL)
│   ├── env/                    Konfiguracja serwera (prawdziwe pliki poza Gitem)
│   ├── test/                   Testy logiki i interfejsu
│   └── tool/                   Skrypty: przygotowanie platform, ikony, testy
├── supabase/
│   ├── migrations/             Schemat bazy, zabezpieczenia RLS, pliki, powiadomienia
│   ├── setup_all.sql           Wszystkie migracje w jednym pliku (do SQL Editora)
│   ├── enable_cron.sql         Automatyczne przypomnienia (pg_cron)
│   ├── email_templates/        E-maile: potwierdzenie konta, reset hasła (z kodem)
│   └── tests/                  Testy bezpieczeństwa i funkcji bazy (run_tests.sh)
├── installer/windows/          Instalator Windows (Inno Setup)
├── website/                    Strona pobierania (GitHub Pages)
├── codemagic.yaml              iPhone → TestFlight (chmurowy Mac)
└── .github/workflows/ci.yml    Testy + budowanie APK / instalatora Windows / iOS + wydania
```

## Jak to działa

* **Offline najpierw:** każda zmiana zapisuje się od razu w lokalnej kopii danych na urządzeniu
  i trafia do kolejki. Synchronizacja wysyła kolejkę do Supabase, pobiera zmiany
  (przyrostowo) i słucha zmian na żywo (Realtime). Gdy brak internetu — aplikacja działa dalej,
  a zmiany wyjdą po powrocie zasięgu. Konflikty: wygrywa późniejsza zmiana.
* **Bezpieczeństwo:** Row Level Security w bazie — każda osoba widzi wyłącznie dane firm,
  do których należy; role: właściciel, administrator, członek, obserwator (tylko odczyt).
  W aplikacji jest wyłącznie publiczny klucz Supabase; sesja w sejfie systemu.
* **Powiadomienia:** serwer co 5 minut tworzy powiadomienia o terminach, zaległych zadaniach,
  nadchodzących wydarzeniach i przypomnieniach; do tego przypisania zadań i zmiany projektów.

## Testy

```bash
# Baza danych (PostgreSQL 16): migracje + 16 grup testów bezpieczeństwa i funkcji
PGHOST=localhost PGUSER=postgres ./supabase/tests/run_tests.sh

# Aplikacja
cd app
flutter analyze
flutter test                       # albo bez Fluttera: dart run tool/run_logic_tests.dart
```

## Uruchomienie na własnym komputerze (dla programisty)

```bash
cd app
cp env/example.json env/dev.json   # wpisz SUPABASE_URL i SUPABASE_ANON_KEY
bash tool/ci_prepare.sh            # tworzy projekty platform, ikony, ekran startowy
flutter run -d windows --dart-define-from-file=env/dev.json
```

## Nowa wersja

1. Zmień `version:` w `app/pubspec.yaml` (np. `1.0.1+2`).
2. Utwórz wydanie z tagiem `v1.0.1` — GitHub Actions zbuduje i opublikuje pliki.
3. W Supabase ustaw nową wersję, żeby aplikacje pokazały komunikat o aktualizacji:
   `update app_config set value = '1.0.1' where key = 'latest_version';`
