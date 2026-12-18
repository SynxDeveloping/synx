/// Usługi zależne od platformy: zapis lokalnych danych, identyfikator
/// urządzenia i nazwa urządzenia. Telefon i komputer zapisują pliki,
/// przeglądarka — pamięć przeglądarki (localStorage).
library;

export 'platform_services_io.dart' if (dart.library.js_interop) 'platform_services_web.dart';
export 'store_backend.dart';
