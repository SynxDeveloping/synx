import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const _script = 'push-sw.js';
const _scope = 'push-scope/';

bool webPushSupported() =>
    web.window.navigator.has('serviceWorker') && globalContext.has('PushManager') && globalContext.has('Notification');

/// iPhone / iPad w Safari (nie z ekranu początkowego) — tam Apple nie pozwala na powiadomienia.
bool webNeedsHomeScreen() {
  final ua = web.window.navigator.userAgent;
  final ios =
      ua.contains('iPhone') || ua.contains('iPad') || (ua.contains('Macintosh') && web.window.navigator.maxTouchPoints > 1);
  final standalone = web.window.matchMedia('(display-mode: standalone)').matches;
  return ios && !standalone;
}

String webPushPermission() => webPushSupported() ? web.Notification.permission : 'unsupported';

Uint8List _b64url(String s) => base64Url.decode(s.padRight(s.length + (4 - s.length % 4) % 4, '='));

String _key(web.PushSubscription sub, String name) {
  final buf = sub.getKey(name);
  if (buf == null) return '';
  return base64Url.encode(buf.toDart.asUint8List()).replaceAll('=', '');
}

String _json(web.PushSubscription sub) => jsonEncode({
  'endpoint': sub.endpoint,
  'keys': {'p256dh': _key(sub, 'p256dh'), 'auth': _key(sub, 'auth')},
});

Future<web.ServiceWorkerRegistration> _register() async {
  final reg = await web.window.navigator.serviceWorker.register(_script.toJS, web.RegistrationOptions(scope: _scope)).toDart;
  for (var i = 0; i < 100 && reg.active == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return reg;
}

/// Prosi o zgodę i zapisuje subskrypcję. Musi być wywołane po kliknięciu (wymóg Safari).
Future<String?> webPushSubscribe(String vapidPublicKey) async {
  if (!webPushSupported() || vapidPublicKey.isEmpty) return null;
  final perm = (await web.Notification.requestPermission().toDart).toDart;
  if (perm != 'granted') return null;
  final reg = await _register();
  final existing = await reg.pushManager.getSubscription().toDart;
  if (existing != null) return _json(existing);
  final sub = await reg.pushManager
      .subscribe(web.PushSubscriptionOptionsInit(userVisibleOnly: true, applicationServerKey: _b64url(vapidPublicKey).toJS))
      .toDart;
  return _json(sub);
}

/// Istniejąca subskrypcja (bez pytania o zgodę) — odświeżana przy starcie aplikacji.
Future<String?> webPushExisting() async {
  if (!webPushSupported() || web.Notification.permission != 'granted') return null;
  final reg = await _register();
  final sub = await reg.pushManager.getSubscription().toDart;
  return sub == null ? null : _json(sub);
}
