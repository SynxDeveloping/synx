/// Konfiguracja środowiska przekazywana przy budowaniu:
///   flutter run --dart-define-from-file=env/dev.json
/// W aplikacji są WYŁĄCZNIE klucze publiczne (adres projektu i klucz
/// publiczny "publishable/anon"). Klucz serwisowy Supabase nigdy nie trafia
/// do aplikacji — bez zalogowania klucz publiczny nie daje dostępu do danych.
abstract final class Env {
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
  static const supabaseKey = String.fromEnvironment('SUPABASE_ANON_KEY');
  static const environment = String.fromEnvironment('SYNX_ENV', defaultValue: 'dev');

  static bool get isConfigured =>
      supabaseUrl.startsWith('https://') && supabaseKey.length > 20 && !supabaseUrl.contains('TWOJ-PROJEKT');
}

/// Informacje o wersji aplikacji. Przy budowaniu wersja jest brana automatycznie
/// z `version` w pubspec.yaml (tool/ci_prepare.sh zapisuje ją do env/prod.json).
abstract final class AppInfo {
  static const version = String.fromEnvironment('SYNX_VERSION', defaultValue: '1.0.0');
  static const name = 'SYNX';
}
