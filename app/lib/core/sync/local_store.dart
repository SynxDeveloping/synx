import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../data/models.dart';
import '../utils/ids.dart';

/// Rodzaj zmiany czekającej na wysłanie do serwera.
enum OpKind { upsert, update, delete }

/// Zmiana zapisana lokalnie, która czeka w kolejce na wysłanie (outbox).
class PendingOp {
  PendingOp({
    required this.table,
    required this.rowId,
    required this.kind,
    this.patch,
    String? id,
    DateTime? createdAt,
    this.attempts = 0,
  }) : id = id ?? newId(),
       createdAt = createdAt ?? DateTime.now();

  final String id;
  final String table;
  final String rowId;
  final OpKind kind;
  Json? patch;
  final DateTime createdAt;
  int attempts;

  Json toJson() => {
    'id': id,
    'table': table,
    'row_id': rowId,
    'kind': kind.name,
    'patch': patch,
    'created_at': createdAt.toIso8601String(),
    'attempts': attempts,
  };

  factory PendingOp.fromJson(Json j) => PendingOp(
    id: j['id'] as String,
    table: j['table'] as String,
    rowId: j['row_id'] as String,
    kind: OpKind.values.firstWhere((k) => k.name == j['kind'], orElse: () => OpKind.upsert),
    patch: (j['patch'] as Map?)?.cast<String, dynamic>(),
    createdAt: DateTime.tryParse('${j['created_at']}') ?? DateTime.now(),
    attempts: (j['attempts'] as num?)?.toInt() ?? 0,
  );
}

/// Lokalna baza danych SYNX: kopia tabel w plikach JSON na urządzeniu
/// i kolejka zmian do wysłania. Dzięki niej aplikacja działa bez internetu.
/// Dane każdego użytkownika są w osobnym folderze.
class LocalStore {
  LocalStore._(this._dir);

  final Directory _dir;
  final Map<String, Map<String, Json>> _tables = {};
  final List<PendingOp> _outbox = [];
  final Map<String, String> _meta = {};
  final Set<String> _dirty = {};
  Timer? _saveTimer;
  int _version = 0;

  /// Rośnie przy każdej zmianie danych — pozwala odświeżać widoki.
  int get version => _version;
  List<PendingOp> get outbox => List.unmodifiable(_outbox);
  bool get hasPending => _outbox.isNotEmpty;

  /// Otwiera dane użytkownika w folderze aplikacji [base] (np. Application Support).
  static Future<LocalStore> open(Directory base, String userId) async {
    final dir = Directory('${base.path}${Platform.pathSeparator}synx_data${Platform.pathSeparator}$userId');
    await dir.create(recursive: true);
    final store = LocalStore._(dir);
    await store._load();
    return store;
  }

  /// Wersja do testów: dane w podanym katalogu.
  static Future<LocalStore> openAt(Directory dir) async {
    await dir.create(recursive: true);
    final store = LocalStore._(dir);
    await store._load();
    return store;
  }

  File _file(String name) => File('${_dir.path}${Platform.pathSeparator}$name.json');

  Future<void> _load() async {
    await for (final entity in _dir.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final name = entity.uri.pathSegments.last.replaceAll('.json', '');
      try {
        final decoded = jsonDecode(await entity.readAsString());
        if (name == '_outbox' && decoded is List) {
          _outbox.addAll(decoded.whereType<Map>().map((m) => PendingOp.fromJson(m.cast<String, dynamic>())));
        } else if (name == '_meta' && decoded is Map) {
          decoded.forEach((k, v) => _meta['$k'] = '$v');
        } else if (decoded is Map) {
          final t = <String, Json>{};
          decoded.forEach((k, v) {
            if (v is Map) t['$k'] = v.cast<String, dynamic>();
          });
          _tables[name] = t;
        }
      } catch (_) {
        // Uszkodzony plik — zostanie odtworzony przy następnej synchronizacji.
      }
    }
  }

  // ---------------------------------------------------------------------
  // Odczyt
  // ---------------------------------------------------------------------

  Map<String, Json> _table(String name) => _tables.putIfAbsent(name, () => <String, Json>{});
  Iterable<Json> rows(String table) => _table(table).values;
  Json? row(String table, String id) => _table(table)[id];
  String? meta(String key) => _meta[key];

  bool hasPendingFor(String table, String rowId) => _outbox.any((o) => o.table == table && o.rowId == rowId);

  // ---------------------------------------------------------------------
  // Zapis
  // ---------------------------------------------------------------------

  void put(String table, Json row) {
    _table(table)['${row['id']}'] = row;
    _touch(table);
  }

  void putAll(String table, Iterable<Json> rows, {bool skipPending = true}) {
    final t = _table(table);
    for (final r in rows) {
      final id = '${r['id']}';
      if (skipPending && hasPendingFor(table, id)) continue;
      t[id] = r;
    }
    _touch(table);
  }

  void remove(String table, String id) {
    if (_table(table).remove(id) != null) _touch(table);
  }

  /// Zastępuje całą tabelę danymi z serwera, zachowując lokalne,
  /// jeszcze niewysłane zmiany.
  void replaceAll(String table, Iterable<Json> rows) {
    final old = _table(table);
    final next = <String, Json>{for (final r in rows) '${r['id']}': r};
    for (final op in _outbox.where((o) => o.table == table)) {
      final local = old[op.rowId];
      if (op.kind == OpKind.delete) {
        next.remove(op.rowId);
      } else if (local != null) {
        next[op.rowId] = local;
      }
    }
    _tables[table] = next;
    _touch(table);
  }

  /// Usuwa wiersze, które nie spełniają warunku (np. dane firmy, do której
  /// utraciliśmy dostęp).
  void retainWhere(String table, bool Function(Json row) keep) {
    final t = _table(table);
    final before = t.length;
    t.removeWhere((id, r) => !keep(r) && !hasPendingFor(table, id));
    if (t.length != before) _touch(table);
  }

  void setMeta(String key, String? value) {
    if (value == null) {
      _meta.remove(key);
    } else {
      _meta[key] = value;
    }
    _dirty.add('_meta');
    _scheduleSave();
  }

  /// Dodaje zmianę do kolejki, łącząc ją z wcześniejszymi zmianami tego samego wiersza.
  void enqueue(PendingOp op) {
    final same = _outbox.where((o) => o.table == op.table && o.rowId == op.rowId).toList();
    switch (op.kind) {
      case OpKind.upsert:
        _outbox.removeWhere((o) => o.table == op.table && o.rowId == op.rowId && o.kind != OpKind.delete);
        _outbox.add(op);
      case OpKind.update:
        final existing = same.where((o) => o.kind == OpKind.upsert || o.kind == OpKind.update).toList();
        if (existing.any((o) => o.kind == OpKind.upsert)) break; // pełny wiersz i tak zostanie wysłany
        if (existing.isNotEmpty) {
          existing.first.patch = {...?existing.first.patch, ...?op.patch};
        } else {
          _outbox.add(op);
        }
      case OpKind.delete:
        _outbox.removeWhere((o) => o.table == op.table && o.rowId == op.rowId);
        _outbox.add(op);
    }
    _dirty.add('_outbox');
    _scheduleSave();
  }

  void completeOp(PendingOp op) {
    _outbox.removeWhere((o) => o.id == op.id);
    _dirty.add('_outbox');
    _scheduleSave();
  }

  void bumpAttempts(PendingOp op) {
    op.attempts++;
    _dirty.add('_outbox');
    _scheduleSave();
  }

  void _touch(String table) {
    _version++;
    _dirty.add(table);
    _scheduleSave();
  }

  void _scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), flush);
  }

  /// Zapisuje zmienione tabele na dysk (atomowo: plik tymczasowy + zamiana).
  Future<void> flush() async {
    _saveTimer?.cancel();
    final names = _dirty.toList();
    _dirty.clear();
    for (final name in names) {
      final Object data = switch (name) {
        '_outbox' => _outbox.map((o) => o.toJson()).toList(),
        '_meta' => _meta,
        _ => _table(name),
      };
      final file = _file(name);
      final tmp = File('${file.path}.tmp');
      try {
        await tmp.writeAsString(jsonEncode(data), flush: true);
        await tmp.rename(file.path);
      } catch (_) {
        _dirty.add(name);
      }
    }
  }

  /// Usuwa wszystkie lokalne dane użytkownika (np. przy wylogowaniu).
  Future<void> wipe() async {
    _saveTimer?.cancel();
    _tables.clear();
    _outbox.clear();
    _meta.clear();
    _dirty.clear();
    _version++;
    if (await _dir.exists()) await _dir.delete(recursive: true);
  }
}
