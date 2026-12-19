// Firebase Cloud Messaging — powiadomienia push na Androidzie.
// W wersji na Windows ten plik jest zastępowany przez tool/fcm_stub.dart
// (Firebase nie jest tam potrzebny, a jego biblioteka mocno spowalnia budowanie).
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

import '../config/env.dart';

abstract final class Fcm {
  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android && Env.firebaseApiKey.isNotEmpty && Env.firebaseAppId.isNotEmpty;

  static Future<void> _init() async {
    if (Firebase.apps.isNotEmpty) return;
    await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: Env.firebaseApiKey,
        appId: Env.firebaseAppId,
        messagingSenderId: Env.firebaseSenderId,
        projectId: Env.firebaseProjectId,
      ),
    );
  }

  /// Prosi o zgodę (Android 13+) i zwraca token urządzenia albo null.
  static Future<String?> token({bool ask = true}) async {
    if (!available) return null;
    await _init();
    final m = FirebaseMessaging.instance;
    if (ask) {
      final s = await m.requestPermission();
      if (s.authorizationStatus == AuthorizationStatus.denied) return null;
    }
    return m.getToken();
  }

  static Stream<String> get tokenRefresh =>
      available && Firebase.apps.isNotEmpty ? FirebaseMessaging.instance.onTokenRefresh : const Stream<String>.empty();
}
