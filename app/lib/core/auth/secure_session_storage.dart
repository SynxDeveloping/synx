import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Przechowuje sesję logowania w sejfie systemu:
/// Android Keystore, iOS/macOS Keychain, Windows (szyfrowanie DPAPI).
/// Gdyby sejf był niedostępny, sesja trafia do prywatnego folderu aplikacji.
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();

  static const _key = 'synx_supabase_session';
  static const _storage = FlutterSecureStorage();

  Future<File> _fallbackFile() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}.synx_session');
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> hasAccessToken() async => (await accessToken()) != null;

  @override
  Future<String?> accessToken() async {
    try {
      final v = await _storage.read(key: _key);
      if (v != null) return v;
    } catch (_) {}
    try {
      final f = await _fallbackFile();
      if (await f.exists()) return await f.readAsString();
    } catch (_) {}
    return null;
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await _storage.write(key: _key, value: persistSessionString);
      final f = await _fallbackFile();
      if (await f.exists()) await f.delete();
      return;
    } catch (_) {}
    final f = await _fallbackFile();
    await f.writeAsString(persistSessionString, flush: true);
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
    try {
      final f = await _fallbackFile();
      if (await f.exists()) await f.delete();
    } catch (_) {}
  }
}

/// Stały identyfikator tego urządzenia (do listy zalogowanych urządzeń).
Future<String> deviceId(String Function() generate) async {
  final dir = await getApplicationSupportDirectory();
  final f = File('${dir.path}${Platform.pathSeparator}.synx_device');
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

String currentDeviceName() {
  switch (currentPlatform()) {
    case 'android':
      return 'Telefon z Androidem';
    case 'ios':
      return 'iPhone / iPad';
    case 'windows':
      return 'Komputer z Windows (${Platform.localHostname})';
    case 'macos':
      return 'Mac (${Platform.localHostname})';
    default:
      return 'Urządzenie';
  }
}
