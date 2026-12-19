/// Web Push (przeglądarka, iPhone po dodaniu do ekranu początkowego).
library;

export 'web_push_io.dart' if (dart.library.js_interop) 'web_push_web.dart';
