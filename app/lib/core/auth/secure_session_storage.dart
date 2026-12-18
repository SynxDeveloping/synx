import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../platform/platform_services.dart';

export '../platform/platform_services.dart' show deviceId, currentPlatform, currentDeviceName, openUserBackend;

/// Przechowuje sesję logowania w sejfie systemu:
/// Android Keystore, iOS/macOS Keychain, Windows (szyfrowanie DPAPI).
/// Gdyby sejf był niedostępny, sesja trafia do prywatnego folderu aplikacji.
class SecureSessionStorage extends LocalStorage {
  const SecureSessionStorage();

  static const _key = 'synx_supabase_session';
  static const _storage = FlutterSecureStorage();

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
      return await readSessionFallback();
    } catch (_) {}
    return null;
  }

  @override
  Future<void> persistSession(String persistSessionString) async {
    try {
      await _storage.write(key: _key, value: persistSessionString);
      await writeSessionFallback(null);
      return;
    } catch (_) {}
    await writeSessionFallback(persistSessionString);
  }

  @override
  Future<void> removePersistedSession() async {
    try {
      await _storage.delete(key: _key);
    } catch (_) {}
    try {
      await writeSessionFallback(null);
    } catch (_) {}
  }
}
