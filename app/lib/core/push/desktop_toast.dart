// Powiadomienia systemowe Windows (gdy SYNX jest otwarty lub zminimalizowany).
// W wersjach na telefon / przeglądarkę ten plik jest zastępowany przez
// tool/desktop_toast_stub.dart (tam powiadomienia wysyła serwer).
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

abstract final class DesktopToast {
  static bool get available => !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;

  static final _plugin = FlutterLocalNotificationsPlugin();
  static bool _ready = false;

  static Future<void> init() async {
    if (!available || _ready) return;
    await _plugin.initialize(
      settings: const InitializationSettings(
        windows: WindowsInitializationSettings(
          appName: 'SYNX',
          appUserModelId: 'pl.synx.synx',
          guid: 'd49b0314-ee7a-4626-bf79-97cdb8a991bb',
        ),
      ),
    );
    _ready = true;
  }

  static Future<void> show(int id, String title, String? body) async {
    if (!_ready) return;
    await _plugin.show(id: id, title: title, body: body);
  }
}
