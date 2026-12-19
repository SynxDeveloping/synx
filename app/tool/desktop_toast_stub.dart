// Zamiennik lib/core/push/desktop_toast.dart dla telefonu i przeglądarki.
abstract final class DesktopToast {
  static bool get available => false;
  static Future<void> init() async {}
  static Future<void> show(int id, String title, String? body) async {}
}
