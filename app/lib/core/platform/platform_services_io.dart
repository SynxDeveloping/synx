import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'io_store_backend.dart';
import 'store_backend.dart';

export 'io_store_backend.dart';

Future<StoreBackend> openUserBackend(String userId) async {
  final base = await getApplicationSupportDirectory();
  final sep = Platform.pathSeparator;
  return IoStoreBackend(Directory('${base.path}${sep}synx_data$sep$userId'));
}

Future<File> _appFile(String name) async {
  final dir = await getApplicationSupportDirectory();
  return File('${dir.path}${Platform.pathSeparator}$name');
}

/// Zapasowe miejsce na sesję, gdy sejf systemu jest niedostępny.
Future<String?> readSessionFallback() async {
  final f = await _appFile('.synx_session');
  return await f.exists() ? await f.readAsString() : null;
}

Future<void> writeSessionFallback(String? value) async {
  final f = await _appFile('.synx_session');
  if (value == null) {
    if (await f.exists()) await f.delete();
  } else {
    await f.writeAsString(value, flush: true);
  }
}

/// Stały identyfikator tego urządzenia (do listy zalogowanych urządzeń).
Future<String> deviceId(String Function() generate) async {
  final f = await _appFile('.synx_device');
  if (await f.exists()) {
    final v = (await f.readAsString()).trim();
    if (v.length == 36) return v;
  }
  final id = generate();
  await f.writeAsString(id, flush: true);
  return id;
}

String currentPlatform() {
  if (Platform.isAndroid) return 'android';
  if (Platform.isIOS) return 'ios';
  if (Platform.isWindows) return 'windows';
  if (Platform.isMacOS) return 'macos';
  return 'web';
}

String currentDeviceName() => switch (currentPlatform()) {
  'android' => 'Telefon z Androidem',
  'ios' => 'iPhone / iPad',
  'windows' => 'Komputer z Windows (${Platform.localHostname})',
  'macos' => 'Mac (${Platform.localHostname})',
  _ => 'Urządzenie',
};
