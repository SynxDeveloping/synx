import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/secure_session_storage.dart';
import 'config/env.dart';
import 'data/repository.dart';
import 'push/push_controller.dart';
import 'sync/local_store.dart';
import 'sync/sync_service.dart';
import 'utils/ids.dart';

enum AppStatus { starting, notConfigured, signedOut, signedIn, failed }

/// Stan całej aplikacji: konfiguracja, sesja logowania i dane zalogowanego
/// użytkownika. Udostępniany ekranom przez [AppScope].
class AppController extends ChangeNotifier with WidgetsBindingObserver {
  AppStatus status = AppStatus.starting;
  String? startupError;
  Repository? repo;

  /// Powiadomienia push na tym urządzeniu (po zalogowaniu).
  PushController? push;
  String? _deviceId;
  StreamSubscription<AuthState>? _authSub;
  String? _openedUserId;

  SupabaseClient get client => Supabase.instance.client;

  ThemeMode get themeMode {
    switch (repo?.settings.theme) {
      case 'light':
        return ThemeMode.light;
      case 'system':
        return ThemeMode.system;
      default:
        return ThemeMode.dark;
    }
  }

  Future<void> init() async {
    if (!Env.isConfigured) {
      status = AppStatus.notConfigured;
      notifyListeners();
      return;
    }
    try {
      await Supabase.initialize(
        url: Env.supabaseUrl,
        publishableKey: Env.supabaseKey,
        authOptions: const FlutterAuthClientOptions(
          localStorage: SecureSessionStorage(),
          detectSessionInUri: false,
          autoRefreshToken: true,
        ),
      );
    } catch (e) {
      status = AppStatus.failed;
      startupError = '$e';
      notifyListeners();
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    _authSub = client.auth.onAuthStateChange.listen((state) {
      final user = state.session?.user;
      if (state.event == AuthChangeEvent.signedOut || user == null) {
        if (state.event == AuthChangeEvent.signedOut) _closeUser();
      } else if (state.event != AuthChangeEvent.passwordRecovery) {
        _openUser(user);
      }
    }, onError: (_) {});

    final user = client.auth.currentUser;
    if (user != null) {
      await _openUser(user);
    } else {
      status = AppStatus.signedOut;
      notifyListeners();
    }
  }

  Future<void> _openUser(User user) async {
    if (_openedUserId == user.id) return;
    _openedUserId = user.id;
    final store = await LocalStore.openWith(await openUserBackend(user.id));
    final sync = SyncService(client, store);
    final r = Repository(client: client, store: store, sync: sync, userId: user.id, email: user.email ?? '');
    r.addListener(notifyListeners);
    repo = r;
    status = AppStatus.signedIn;
    notifyListeners();
    unawaited(
      sync.start().then((_) async {
        final id = await deviceId(newId);
        if (repo != r) return;
        _deviceId = id;
        r.registerDevice(id: id, platform: currentPlatform(), name: currentDeviceName());
        final p = PushController(r, id);
        push = p;
        p.addListener(notifyListeners);
        await p.start();
      }),
    );
  }

  void _closeUser() {
    final r = repo;
    repo = null;
    _openedUserId = null;
    push?.removeListener(notifyListeners);
    push?.dispose();
    push = null;
    if (r != null) {
      r.removeListener(notifyListeners);
      r.sync.dispose();
      r.dispose();
    }
    status = AppStatus.signedOut;
    notifyListeners();
  }

  /// Wylogowanie. `everywhere` — wylogowuje także wszystkie inne urządzenia.
  Future<void> signOut({bool everywhere = false, bool wipeLocal = true}) async {
    final r = repo;
    final device = _deviceId;
    if (device != null) {
      // Wylogowane urządzenie nie dostaje już powiadomień
      try {
        await client.from('user_devices').update({'push_token': null}).eq('id', device);
      } catch (_) {}
    }
    if (r != null) {
      await r.store.flush();
      if (wipeLocal && !r.store.hasPending) await r.store.wipe();
    }
    try {
      await client.auth.signOut(scope: everywhere ? SignOutScope.global : SignOutScope.local);
    } catch (_) {
      await client.auth.signOut(scope: SignOutScope.local);
    }
    _closeUser();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final r = repo;
    if (r == null) return;
    if (state == AppLifecycleState.resumed) {
      r.sync.syncNow();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      r.store.flush();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _authSub?.cancel();
    super.dispose();
  }
}

/// Udostępnia [AppController] w drzewie widżetów.
class AppScope extends InheritedNotifier<AppController> {
  const AppScope({super.key, required AppController controller, required super.child}) : super(notifier: controller);

  static AppController of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;

  static AppController read(BuildContext context) =>
      (context.getElementForInheritedWidgetOfExactType<AppScope>()!.widget as AppScope).notifier!;
}

extension RepoContext on BuildContext {
  /// Repozytorium danych (przebudowuje widżet przy zmianach).
  Repository get repo => AppScope.of(this).repo!;

  /// Repozytorium bez subskrypcji zmian (do akcji w obsłudze zdarzeń).
  Repository get repoRead => AppScope.read(this).repo!;
}
