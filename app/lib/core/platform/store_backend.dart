/// Miejsce na lokalną kopię danych jednego użytkownika.
abstract class StoreBackend {
  /// Wszystkie zapisane pliki: nazwa → zawartość (JSON).
  Future<Map<String, String>> readAll();
  Future<void> write(String name, String data);
  Future<void> deleteAll();
}
