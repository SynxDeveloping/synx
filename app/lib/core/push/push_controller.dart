import 'dart:async';

import 'package:flutter/foundation.dart';

import '../config/env.dart';
import '../data/repository.dart';
import 'desktop_toast.dart';
import 'fcm.dart';
import 'web_push.dart';

/// Stan powiadomień push na tym urządzeniu.
enum PushState { on, off, denied, needsHomeScreen, notConfigured, unsupported }

/// Powiadomienia poza aplikacją:
///  * Android — Firebase (token zapisany przy urządzeniu, wysyła serwer)
///  * przeglądarka / iPhone — Web Push (włączane przyciskiem w Ustawieniach)
///  * Windows — powiadomienia systemowe, gdy SYNX działa (także zminimalizowany)
class PushController extends ChangeNotifier {
  PushController(this.repo, this.deviceId);

  final Repository repo;
  final String deviceId;
  StreamSubscription<String>? _refresh;
  final Set<String> _seen = {};
  bool _disposed = false;
  bool _tokenSaved = false;

  Future<void> start() async {
    try {
      if (Fcm.available) {
        _save(await Fcm.token());
        _refresh = Fcm.tokenRefresh.listen(_save);
      } else if (kIsWeb) {
        _save(await webPushExisting());
      }
      if (DesktopToast.available) {
        await DesktopToast.init();
        _seen.addAll(repo.notifications.map((n) => n.id));
        repo.addListener(_onRepoChanged);
      }
    } catch (e) {
      debugPrint('Push: $e');
    }
    _notify();
  }

  PushState get state {
    if (DesktopToast.available) return PushState.on;
    if (kIsWeb) {
      if (webNeedsHomeScreen()) return PushState.needsHomeScreen;
      if (Env.vapidPublicKey.isEmpty) return PushState.notConfigured;
      return switch (webPushPermission()) {
        'granted' => _tokenSaved ? PushState.on : PushState.off,
        'denied' => PushState.denied,
        'unsupported' => PushState.unsupported,
        _ => PushState.off,
      };
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      if (!Fcm.available) return PushState.notConfigured;
      return _tokenSaved ? PushState.on : PushState.off;
    }
    return PushState.unsupported;
  }

  /// Włączenie po kliknięciu (przeglądarka wymaga gestu użytkownika).
  Future<PushState> enable() async {
    try {
      if (kIsWeb) {
        _save(await webPushSubscribe(Env.vapidPublicKey));
      } else if (Fcm.available) {
        _save(await Fcm.token());
      }
    } catch (e) {
      debugPrint('Push enable: $e');
    }
    _notify();
    return state;
  }

  void _save(String? token) {
    if (token == null || token.isEmpty || _disposed) return;
    repo.setPushToken(deviceId, token);
    _tokenSaved = true;
    _notify();
  }

  void _onRepoChanged() {
    final now = DateTime.now();
    for (final n in repo.notifications) {
      if (!_seen.add(n.id)) continue;
      if (n.isRead || now.difference(n.createdAt).inMinutes > 5) continue;
      unawaited(DesktopToast.show(n.id.hashCode & 0x7fffffff, n.title, n.body));
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _refresh?.cancel();
    if (DesktopToast.available) repo.removeListener(_onRepoChanged);
    super.dispose();
  }
}
