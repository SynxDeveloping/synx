import 'package:web/web.dart' as web;

import 'store_backend.dart';

/// Dane w pamięci przeglądarki (localStorage), osobno dla każdego użytkownika.
class WebStoreBackend implements StoreBackend {
  WebStoreBackend(this.prefix);
  final String prefix;

  web.Storage get _ls => web.window.localStorage;

  List<String> _keys() {
    final out = <String>[];
    for (var i = 0; i < _ls.length; i++) {
      final k = _ls.key(i);
      if (k != null && k.startsWith(prefix)) out.add(k);
    }
    return out;
  }

  @override
  Future<Map<String, String>> readAll() async => {for (final k in _keys()) k.substring(prefix.length): ?_ls.getItem(k)};

  @override
  Future<void> write(String name, String data) async => _ls.setItem('$prefix$name', data);

  @override
  Future<void> deleteAll() async {
    for (final k in _keys()) {
      _ls.removeItem(k);
    }
  }
}

Future<StoreBackend> openUserBackend(String userId) async => WebStoreBackend('synx:$userId:');

Future<String?> readSessionFallback() async => web.window.localStorage.getItem('synx:session');

Future<void> writeSessionFallback(String? value) async {
  if (value == null) {
    web.window.localStorage.removeItem('synx:session');
  } else {
    web.window.localStorage.setItem('synx:session', value);
  }
}

Future<String> deviceId(String Function() generate) async {
  final v = web.window.localStorage.getItem('synx:device');
  if (v != null && v.length == 36) return v;
  final id = generate();
  web.window.localStorage.setItem('synx:device', id);
  return id;
}

String currentPlatform() => 'web';

String currentDeviceName() {
  final ua = web.window.navigator.userAgent;
  final device = ua.contains('iPhone')
      ? 'iPhone'
      : ua.contains('iPad') || (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1)
      ? 'iPad'
      : ua.contains('Android')
      ? 'Android'
      : ua.contains('Windows')
      ? 'Windows'
      : ua.contains('Mac')
      ? 'Mac'
      : 'komputer';
  return 'Przeglądarka ($device)';
}
