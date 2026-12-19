// Poza przeglądarką Web Push nie jest używany.
bool webPushSupported() => false;
String webPushPermission() => 'unsupported';
Future<String?> webPushSubscribe(String vapidPublicKey) async => null;
Future<String?> webPushExisting() async => null;
bool webNeedsHomeScreen() => false;
