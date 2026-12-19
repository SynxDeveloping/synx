// Zamiennik lib/core/push/fcm.dart dla wersji bez Firebase (Windows).
abstract final class Fcm {
  static bool get available => false;
  static Future<String?> token({bool ask = true}) async => null;
  static Stream<String> get tokenRefresh => const Stream<String>.empty();
}
