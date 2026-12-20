import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../data/models.dart';
import 'local_store.dart';

enum SyncStatus { idle, syncing, offline }

/// Błąd zapisu odrzuconego przez serwer (np. brak uprawnień).
class SyncError {
  SyncError(this.table, this.message);
  final String table;
  final String message;
  final DateTime at = DateTime.now();
}

/// Synchronizacja lokalnej bazy z Supabase:
///  1. wysyła kolejkę zmian (outbox) — zapisy z urządzenia,
///  2. pobiera zmiany z serwera (przyrostowo tam, gdzie się da),
///  3. nasłuchuje zmian w czasie rzeczywistym (Realtime),
///  4. ponawia próby, gdy nie ma internetu.
/// Konflikty: wygrywa zmiana zapisana później (serwer ustawia `updated_at`).
class SyncService extends ChangeNotifier {
  SyncService(this.client, this.store);

  final SupabaseClient client;
  final LocalStore store;

  /// Tabele pobierane w całości (małe) — usunięcia widać od razu.
  static const fullTables = <String>[
    'workspaces',
    'workspace_members',
    'workspace_modules',
    'categories',
    'tags',
    'task_tags',
    'note_tags',
    'reminders',
    'profiles',
    'user_settings',
    'user_devices',
  ];

  /// Tabele pobierane przyrostowo według kolumny czasu.
  static const incrementalTables = <String, String>{
    'projects': 'updated_at',
    'tasks': 'updated_at',
    'events': 'updated_at',
    'notes': 'updated_at',
    'documents': 'updated_at',
    'task_comments': 'updated_at',
    'time_entries': 'updated_at',
    'task_checklist_items': 'updated_at',
    'finance_entries': 'updated_at',
    'activity_log': 'created_at',
  };

  /// Tabele dodane w nowszych wersjach bazy — jeśli baza jeszcze ich nie ma,
  /// synchronizacja pomija je zamiast zatrzymywać się z błędem.
  static const optionalTables = {'task_comments', 'time_entries', 'task_checklist_items', 'finance_entries'};

  /// Tabele, w których zmiana z aplikacji to aktualizacja (bez prawa INSERT).
  static const updateOnlyTables = {'notifications', 'profiles', 'workspaces', 'workspace_members'};

  static const _pageSize = 1000;

  SyncStatus _status = SyncStatus.idle;
  SyncStatus get status => _status;
  bool get isOffline => _status == SyncStatus.offline;
  DateTime? lastSyncedAt;
  final List<SyncError> errors = [];
  final _errorController = StreamController<SyncError>.broadcast();
  Stream<SyncError> get errorStream => _errorController.stream;

  RealtimeChannel? _channel;
  Timer? _timer;
  Timer? _debounce;
  bool _running = false;
  bool _again = false;
  bool _disposed = false;

  Future<void> start() async {
    _subscribeRealtime();
    _timer = Timer.periodic(const Duration(seconds: 45), (_) => syncNow());
    await syncNow();
  }

  /// Zaplanuj synchronizację (np. po lokalnej zmianie) — z krótkim opóźnieniem,
  /// żeby kilka szybkich zmian wysłać razem.
  void schedule({Duration delay = const Duration(milliseconds: 600)}) {
    _debounce?.cancel();
    _debounce = Timer(delay, syncNow);
  }

  Future<void> syncNow() async {
    if (_disposed) return;
    if (_running) {
      _again = true;
      return;
    }
    _running = true;
    _setStatus(SyncStatus.syncing);
    try {
      do {
        _again = false;
        final pushedAll = await _push();
        if (!pushedAll) throw const _Offline();
        await _pull();
      } while (_again && !_disposed);
      lastSyncedAt = DateTime.now();
      _setStatus(SyncStatus.idle);
    } on _Offline {
      _setStatus(SyncStatus.offline);
    } catch (e) {
      _setStatus(_isNetworkError(e) ? SyncStatus.offline : SyncStatus.idle);
    } finally {
      _running = false;
    }
  }

  // ---------------------------------------------------------------------
  // Wysyłanie zmian
  // ---------------------------------------------------------------------

  /// Zwraca false, gdy przerwano z powodu braku połączenia.
  Future<bool> _push() async {
    for (final op in List<PendingOp>.from(store.outbox)) {
      if (_disposed) return false;
      try {
        await _execute(op);
        store.completeOp(op);
      } on PostgrestException catch (e) {
        if (_isAuthError(e)) return false;
        // Serwer odrzucił zmianę (uprawnienia / walidacja) — cofamy ją lokalnie.
        store.completeOp(op);
        _report(op.table, _friendly(e));
        await _refetchRow(op.table, op.rowId);
      } catch (e) {
        if (_isNetworkError(e)) return false;
        store.bumpAttempts(op);
        if (op.attempts >= 5) {
          store.completeOp(op);
          _report(op.table, 'Nie udało się zapisać zmiany: $e');
        }
      }
    }
    return true;
  }

  Future<void> _execute(PendingOp op) async {
    final table = client.from(op.table);
    switch (op.kind) {
      case OpKind.delete:
        await table.delete().eq('id', op.rowId);
      case OpKind.update:
        final patch = Map<String, dynamic>.from(op.patch ?? const {})..remove('id');
        if (patch.isEmpty) return;
        await table.update(patch).eq('id', op.rowId);
      case OpKind.upsert:
        final row = store.row(op.table, op.rowId);
        if (row == null) return;
        final payload = Map<String, dynamic>.from(row)..remove('updated_at');
        if (updateOnlyTables.contains(op.table)) {
          payload.remove('id');
          await table.update(payload).eq('id', op.rowId);
        } else {
          await table.upsert(payload);
        }
    }
  }

  Future<void> _refetchRow(String table, String id) async {
    try {
      final rows = await client.from(table).select().eq('id', id);
      if (rows.isEmpty) {
        store.remove(table, id);
      } else {
        store.put(table, Map<String, dynamic>.from(rows.first));
      }
      notifyListeners();
    } catch (_) {}
  }

  // ---------------------------------------------------------------------
  // Pobieranie zmian
  // ---------------------------------------------------------------------

  Future<void> _pull() async {
    for (final t in fullTables) {
      final rows = await _fetchAll(t);
      store.replaceAll(t, rows);
    }
    // Nowa firma (np. właściciel właśnie zatwierdził konto albo dodał nas do
    // innej firmy) — pobieramy dane od nowa, żeby nie pominąć starszych wpisów.
    final ids = store.rows('workspaces').map((r) => r['id'] as String).toList()..sort();
    final known = (store.meta('workspaces') ?? '').split(',').where((e) => e.isNotEmpty).toSet();
    if (ids.any((id) => !known.contains(id))) {
      for (final t in incrementalTables.keys) {
        store.setMeta('cursor:$t', null);
      }
    }
    store.setMeta('workspaces', ids.join(','));

    // Powiadomienia: najnowsze 300
    final notes = await client.from('notifications').select().order('created_at', ascending: false).limit(300);
    store.replaceAll('notifications', notes.map((r) => Map<String, dynamic>.from(r)));

    for (final entry in incrementalTables.entries) {
      final t = entry.key, col = entry.value;
      final cursor = store.meta('cursor:$t');
      final rows = <Json>[];
      if (cursor == null && t == 'activity_log') {
        final res = await client.from(t).select().order(col, ascending: false).limit(500);
        rows.addAll(res.map((r) => Map<String, dynamic>.from(r)));
      } else {
        final since = cursor == null
            ? null
            : DateTime.parse(cursor).toUtc().subtract(const Duration(minutes: 2)).toIso8601String();
        try {
          rows.addAll(await _fetchAll(t, since: since, column: col));
        } on PostgrestException {
          if (optionalTables.contains(t)) continue;
          rethrow;
        }
      }
      if (rows.isEmpty) continue;
      store.putAll(t, rows);
      var max = cursor;
      for (final r in rows) {
        final v = r[col] as String?;
        if (v != null && (max == null || DateTime.parse(v).isAfter(DateTime.parse(max)))) max = v;
      }
      if (max != null) store.setMeta('cursor:$t', max);
    }
    // Dane firm, do których nie mamy już dostępu, znikają z urządzenia.
    final workspaceIds = store.rows('workspaces').map((r) => r['id']).toSet();
    for (final t in incrementalTables.keys) {
      store.retainWhere(t, (r) => workspaceIds.contains(r['workspace_id']));
    }

    final config = await client.from('app_config').select();
    store.replaceAll('app_config', config.map((r) => {'id': r['key'], 'value': r['value']}));
    notifyListeners();
  }

  Future<List<Json>> _fetchAll(String table, {String? since, String? column}) async {
    final out = <Json>[];
    var from = 0;
    while (true) {
      final PostgrestFilterBuilder<List<Map<String, dynamic>>> q = client.from(table).select();
      final res = since != null && column != null
          ? await q.gt(column, since).order(column).range(from, from + _pageSize - 1)
          : await q.order('id').range(from, from + _pageSize - 1);
      out.addAll(res.map((r) => Map<String, dynamic>.from(r)));
      if (res.length < _pageSize) break;
      from += _pageSize;
    }
    return out;
  }

  // ---------------------------------------------------------------------
  // Czas rzeczywisty
  // ---------------------------------------------------------------------

  void _subscribeRealtime() {
    _channel = client
        .channel('synx-sync')
        .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', callback: _onChange)
        .subscribe((status, error) {
          if (status == RealtimeSubscribeStatus.subscribed) schedule();
        });
  }

  void _onChange(PostgresChangePayload p) {
    final table = p.table;
    if (p.eventType == PostgresChangeEvent.delete) {
      final id = p.oldRecord['id'];
      if (id is String && !store.hasPendingFor(table, id)) store.remove(table, id);
    } else {
      final rec = Map<String, dynamic>.from(p.newRecord);
      final id = rec['id'];
      if (table == 'app_config') {
        store.put('app_config', {'id': rec['key'], 'value': rec['value']});
      } else if (id is String && !store.hasPendingFor(table, id)) {
        store.put(table, rec);
      }
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Pomocnicze
  // ---------------------------------------------------------------------

  void _setStatus(SyncStatus s) {
    if (_status == s || _disposed) return;
    _status = s;
    notifyListeners();
  }

  void _report(String table, String message) {
    final err = SyncError(table, message);
    errors.add(err);
    if (errors.length > 20) errors.removeAt(0);
    _errorController.add(err);
  }

  static bool _isAuthError(PostgrestException e) =>
      e.code == 'PGRST301' || e.code == 'PGRST303' || (e.message.toLowerCase().contains('jwt'));

  static bool _isNetworkError(Object e) {
    if (e is PostgrestException || e is StorageException) return false;
    if (e is AuthException) return e is AuthRetryableFetchException;
    final s = e.toString().toLowerCase();
    return e is TimeoutException ||
        s.contains('socket') ||
        s.contains('clientexception') ||
        s.contains('connection') ||
        s.contains('network') ||
        s.contains('failed host lookup') ||
        s.contains('handshake');
  }

  static String _friendly(PostgrestException e) {
    switch (e.code) {
      case '42501':
        return 'Brak uprawnień do tej zmiany — przywrócono poprzednią wersję.';
      case '23514':
      case '22001':
        return 'Dane nie przeszły walidacji: ${e.message}';
      case '23505':
        return 'Taki element już istnieje.';
      case '23503':
        return 'Powiązany element nie istnieje (mógł zostać usunięty).';
      default:
        return e.message;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _debounce?.cancel();
    final ch = _channel;
    if (ch != null) client.removeChannel(ch);
    _errorController.close();
    super.dispose();
  }
}

class _Offline implements Exception {
  const _Offline();
}
