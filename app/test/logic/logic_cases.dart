// Przypadki testowe logiki SYNX niezależnej od interfejsu.
// Uruchamiane przez `flutter test` (test/logic_test.dart) oraz bez Fluttera
// (tool/run_logic_tests.dart), dzięki czemu można je sprawdzić w każdym środowisku.

import 'dart:io';

import 'package:synx/core/data/models.dart';
import 'package:synx/core/platform/io_store_backend.dart';
import 'package:synx/core/sync/local_store.dart';
import 'package:synx/core/utils/dates.dart';
import 'package:synx/core/utils/ids.dart';

typedef TestFn = void Function(String name, Future<void> Function() body);
typedef EqFn = void Function(Object? actual, Object? expected, [String? reason]);

void runLogicCases(TestFn test, EqFn eq) {
  // -------------------------------------------------------------------
  test('newId tworzy poprawne, unikalne UUID v4', () async {
    final ids = {for (var i = 0; i < 2000; i++) newId()};
    eq(ids.length, 2000, 'unikalność');
    final re = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$');
    eq(ids.every(re.hasMatch), true, 'format UUID v4');
  });

  test('compareVersions porównuje numerycznie', () async {
    eq(compareVersions('1.2.10', '1.2.9') > 0, true);
    eq(compareVersions('1.0.0', '1.0.0'), 0);
    eq(compareVersions('1.0', '1.0.1') < 0, true);
    eq(compareVersions('2.0.0+5', '2.0.0'), 0);
  });

  test('plural: polska odmiana', () async {
    String z(int n) => plural(n, 'zadanie', 'zadania', 'zadań');
    eq(z(1), 'zadanie');
    eq(z(2), 'zadania');
    eq(z(4), 'zadania');
    eq(z(5), 'zadań');
    eq(z(12), 'zadań');
    eq(z(14), 'zadań');
    eq(z(22), 'zadania');
    eq(z(25), 'zadań');
    eq(z(0), 'zadań');
  });

  test('Dates: początek tygodnia, miesiące, formaty', () async {
    final wed = DateTime(2026, 12, 2, 15, 30); // środa
    eq(Dates.weekStart(wed), DateTime(2026, 11, 30), 'poniedziałek');
    eq(Dates.weekStart(wed, startsOn: 0), DateTime(2026, 11, 29), 'niedziela');
    eq(Dates.weekStart(DateTime(2026, 11, 30)), DateTime(2026, 11, 30), 'poniedziałek sam dla siebie');
    eq(Dates.addMonths(DateTime(2027, 1, 31), 1), DateTime(2027, 2, 28), 'koniec lutego');
    eq(Dates.addMonths(DateTime(2028, 1, 31), 1), DateTime(2028, 2, 29), 'rok przestępny');
    eq(Dates.addMonths(DateTime(2026, 12, 15), 1), DateTime(2027, 1, 15), 'przejście roku');
    eq(Dates.long(DateTime(2026, 12, 3)), '3 grudnia 2026');
    eq(Dates.weekdayLong(DateTime(2026, 12, 1)), 'wtorek, 1 grudnia');
    eq(Dates.numeric(DateTime(2026, 2, 5)), '05.02.2026');
    eq(Dates.relative(DateTime.now()).startsWith('Dziś'), true);
    eq(Dates.relative(DateTime.now().add(const Duration(days: 1))).startsWith('Jutro'), true);
  });

  test('Task: zapis i odczyt JSON zachowuje dane', () async {
    final due = DateTime(2026, 12, 24, 18, 0);
    final t = Task(
      id: newId(),
      workspaceId: newId(),
      title: 'Faktura VAT',
      status: TaskStatus.inProgress,
      priority: Priority.urgent,
      dueAt: due,
      position: 3.5,
      createdAt: DateTime(2026, 12, 1, 9),
    );
    final json = t.toJson();
    eq(json['status'], 'in_progress');
    eq(json['priority'], 'urgent');
    eq((json['due_at'] as String).endsWith('Z'), true, 'czas w UTC');
    final back = Task.fromJson(json);
    eq(back.title, 'Faktura VAT');
    eq(back.status, TaskStatus.inProgress);
    eq(back.priority, Priority.urgent);
    eq(back.dueAt, due, 'ten sam moment czasu lokalnego');
    eq(back.position, 3.5);
    eq(back.isOverdue(DateTime(2026, 12, 25)), true);
    eq(back.copyWith(status: TaskStatus.done).isOverdue(DateTime(2026, 12, 25)), false);
    eq(back.copyWith(clearDue: true).dueAt, null);
  });

  test('Task od–do: obejmuje dni zakresu, JSON bez „od” nie wysyła kolumny', () async {
    final t = Task(
      id: 'a',
      workspaceId: 'w',
      title: 'Malowanie',
      startAt: DateTime(2026, 1, 12, 8),
      dueAt: DateTime(2026, 1, 15, 17),
    );
    eq(t.coversDay(DateTime(2026, 1, 11)), false);
    eq(t.coversDay(DateTime(2026, 1, 12)), true);
    eq(t.coversDay(DateTime(2026, 1, 14, 23)), true);
    eq(t.coversDay(DateTime(2026, 1, 15)), true);
    eq(t.coversDay(DateTime(2026, 1, 16)), false);
    eq(Task.fromJson(t.toJson()).startAt, DateTime(2026, 1, 12, 8));
    final only = Task(id: 'b', workspaceId: 'w', title: 'x', dueAt: DateTime(2026, 1, 15));
    eq(only.toJson().containsKey('start_at'), false);
    eq(only.coversDay(DateTime(2026, 1, 15, 12)), true);
    eq(only.coversDay(DateTime(2026, 1, 14)), false);
    eq(const Task(id: 'c', workspaceId: 'w', title: 'x').coversDay(DateTime(2026, 1, 1)), false);
  });

  test('Czas pracy: suma, podział przez północ, formaty', () async {
    final e = TimeEntry(
      id: 'a',
      workspaceId: 'w',
      userId: 'u',
      startedAt: DateTime(2026, 1, 12, 22),
      endedAt: DateTime(2026, 1, 13, 6, 30),
    );
    eq(e.duration(), const Duration(hours: 8, minutes: 30));
    eq(e.durationOn(DateTime(2026, 1, 12)), const Duration(hours: 2));
    eq(e.durationOn(DateTime(2026, 1, 13)), const Duration(hours: 6, minutes: 30));
    eq(e.durationOn(DateTime(2026, 1, 14)), Duration.zero);
    final running = TimeEntry(id: 'b', workspaceId: 'w', userId: 'u', startedAt: DateTime(2026, 1, 12, 8));
    eq(running.isRunning, true);
    eq(running.duration(DateTime(2026, 1, 12, 9, 15)), const Duration(hours: 1, minutes: 15));
    eq(formatDuration(const Duration(hours: 3, minutes: 5)), '3 h 05 min');
    eq(formatDuration(const Duration(minutes: 45)), '45 min');
    eq(formatClock(const Duration(hours: 1, minutes: 5, seconds: 9)), '01:05:09');
  });

  test('Zadanie: blok godzinowy i powtarzanie w JSON', () async {
    final block = Task(
      id: 'a',
      workspaceId: 'w',
      title: 'Montaż',
      startAt: DateTime(2026, 1, 12, 8),
      dueAt: DateTime(2026, 1, 12, 16),
      recurrence: 'weekdays',
    );
    eq(block.hasTimeBlock, true);
    eq(Task.fromJson(block.toJson()).recurrence, 'weekdays');
    eq(Task(id: 'b', workspaceId: 'w', title: 'x', startAt: DateTime(2026, 1, 12, 8), dueAt: DateTime(2026, 1, 13, 8)).hasTimeBlock, false);
    eq(Task(id: 'c', workspaceId: 'w', title: 'x', dueAt: DateTime(2026, 1, 12, 8)).hasTimeBlock, false);
    eq(const Task(id: 'd', workspaceId: 'w', title: 'x').toJson().containsKey('recurrence'), false);
    eq(block.copyWith(status: TaskStatus.done).recurrence, 'weekdays');
  });

  test('Finanse: kwoty, format, data', () async {
    eq(parseMoney('1 250,50'), 1250.5);
    eq(parseMoney('1250.5 zł'), 1250.5);
    eq(parseMoney('0'), null);
    eq(parseMoney('-5'), null);
    eq(parseMoney('1,2,3'), null);
    eq(formatMoney(12500.5), '12\u00a0500,50 zł');
    eq(formatMoney(-3200, sign: true), '−3\u00a0200,00 zł');
    eq(formatMoney(99.999), '100,00 zł');
    final e = FinanceEntry.fromJson({
      'id': 'a',
      'workspace_id': 'w',
      'kind': 'expense',
      'amount': '3200.00',
      'occurred_on': '2026-01-12',
      'title': 'Materiały',
      'paid': false,
      'due_on': '2026-01-10',
    });
    eq(e.signed, -3200.0);
    eq(e.date, DateTime(2026, 1, 12));
    eq(e.isOverdue(DateTime(2026, 1, 12)), true);
  });

  test('Project: daty bez godziny i nieznane wartości', () async {
    final p = Project.fromJson({
      'id': 'p1',
      'workspace_id': 'w1',
      'name': 'Strona',
      'status': 'on_hold',
      'priority': 'coś-nowego',
      'start_date': '2026-12-01',
      'due_date': '2027-01-31',
      'progress': 40,
    });
    eq(p.status, ProjectStatus.onHold);
    eq(p.priority, Priority.medium, 'nieznany priorytet -> średni');
    eq(p.startDate, DateTime(2026, 12, 1));
    eq(p.toJson()['due_date'], '2027-01-31');
    eq(p.status.isOpen, true);
  });

  test('CalendarEvent.occursOn: wielodniowe, zerowe, do północy', () async {
    CalendarEvent ev(DateTime s, DateTime e) => CalendarEvent(id: 'e', workspaceId: 'w', title: 'x', startsAt: s, endsAt: e);
    final multi = ev(DateTime(2026, 12, 1, 22), DateTime(2026, 12, 3, 10));
    eq(multi.occursOn(DateTime(2026, 12, 1)), true);
    eq(multi.occursOn(DateTime(2026, 12, 2)), true);
    eq(multi.occursOn(DateTime(2026, 12, 3)), true);
    eq(multi.occursOn(DateTime(2026, 12, 4)), false);
    final zero = ev(DateTime(2026, 12, 5, 9), DateTime(2026, 12, 5, 9));
    eq(zero.occursOn(DateTime(2026, 12, 5)), true, 'wydarzenie bez czasu trwania');
    final toMidnight = ev(DateTime(2026, 12, 6, 20), DateTime(2026, 12, 7));
    eq(toMidnight.occursOn(DateTime(2026, 12, 7)), false, 'kończy się o północy — nie wchodzi na kolejny dzień');
  });

  test('UserSettings: domyślne preferencje powiadomień', () async {
    final s = UserSettings.fromJson({
      'id': 'u',
      'notification_prefs': {'overdue': false},
      'week_starts_on': 0,
    });
    eq(s.pref('overdue'), false);
    eq(s.pref('events'), true, 'brak klucza = włączone');
    eq(s.weekStartsOn, 0);
    eq(s.theme, 'dark', 'domyślnie ciemny motyw');
  });

  // -------------------------------------------------------------------
  // Lokalna baza i kolejka zmian (praca offline)
  // -------------------------------------------------------------------

  Future<Directory> tmp() => Directory.systemTemp.createTemp('synx_test_');

  test('Kolejka: upsert + update = jeden upsert', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.put('tasks', {'id': 't1', 'title': 'A'});
    s.enqueue(PendingOp(table: 'tasks', rowId: 't1', kind: OpKind.upsert));
    s.enqueue(PendingOp(table: 'tasks', rowId: 't1', kind: OpKind.update, patch: {'title': 'B'}));
    eq(s.outbox.length, 1);
    eq(s.outbox.single.kind, OpKind.upsert);
    await dir.delete(recursive: true);
  });

  test('Kolejka: dwie aktualizacje łączą się w jedną', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.enqueue(PendingOp(table: 'notifications', rowId: 'n1', kind: OpKind.update, patch: {'read_at': '1'}));
    s.enqueue(PendingOp(table: 'notifications', rowId: 'n1', kind: OpKind.update, patch: {'x': 2}));
    eq(s.outbox.length, 1);
    eq(s.outbox.single.patch, {'read_at': '1', 'x': 2});
    await dir.delete(recursive: true);
  });

  test('Kolejka: usunięcie zastępuje wcześniejsze zmiany', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.enqueue(PendingOp(table: 'task_tags', rowId: 'x', kind: OpKind.upsert));
    s.enqueue(PendingOp(table: 'task_tags', rowId: 'x', kind: OpKind.delete));
    eq(s.outbox.length, 1);
    eq(s.outbox.single.kind, OpKind.delete);
    eq(s.hasPendingFor('task_tags', 'x'), true);
    await dir.delete(recursive: true);
  });

  test('Synchronizacja: dane z serwera nie nadpisują niewysłanych zmian', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.put('tags', {'id': 'local', 'name': 'offline'});
    s.enqueue(PendingOp(table: 'tags', rowId: 'local', kind: OpKind.upsert));
    s.put('tags', {'id': 'gone', 'name': 'usuwany'});
    s.enqueue(PendingOp(table: 'tags', rowId: 'gone', kind: OpKind.delete));
    s.put('tags', {'id': 'old', 'name': 'stary'});
    s.replaceAll('tags', [
      {'id': 'srv', 'name': 'z serwera'},
      {'id': 'gone', 'name': 'jeszcze na serwerze'},
      {'id': 'local', 'name': 'starsza wersja z serwera'},
    ]);
    final names = {for (final r in s.rows('tags')) r['id']: r['name']};
    eq(names['srv'], 'z serwera');
    eq(names['local'], 'offline', 'lokalna zmiana wygrywa do czasu wysłania');
    eq(names.containsKey('gone'), false, 'usunięty lokalnie nie wraca');
    eq(names.containsKey('old'), false, 'usunięty na serwerze znika');

    s.putAll('tasks', [
      {'id': 't', 'title': 'serwer'},
    ]);
    s.put('tasks', {'id': 't', 'title': 'lokalnie'});
    s.enqueue(PendingOp(table: 'tasks', rowId: 't', kind: OpKind.upsert));
    s.putAll('tasks', [
      {'id': 't', 'title': 'serwer2'},
    ]);
    eq(s.row('tasks', 't')?['title'], 'lokalnie');
    await dir.delete(recursive: true);
  });

  test('retainWhere usuwa dane firm bez dostępu, ale nie niewysłane', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.putAll('tasks', [
      {'id': 'a', 'workspace_id': 'w1'},
      {'id': 'b', 'workspace_id': 'w2'},
      {'id': 'c', 'workspace_id': 'w2'},
    ]);
    s.enqueue(PendingOp(table: 'tasks', rowId: 'c', kind: OpKind.upsert));
    s.retainWhere('tasks', (r) => r['workspace_id'] == 'w1');
    eq(s.rows('tasks').map((r) => r['id']).toSet(), {'a', 'c'});
    await dir.delete(recursive: true);
  });

  test('Dane i kolejka przetrwają zamknięcie aplikacji', () async {
    final dir = await tmp();
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    s.put('notes', {'id': 'n1', 'title': 'Pomysł', 'content': 'Zażółć gęślą jaźń'});
    s.enqueue(PendingOp(table: 'notes', rowId: 'n1', kind: OpKind.upsert));
    s.setMeta('cursor:notes', '2026-12-01T10:00:00Z');
    await s.flush();

    final again = await LocalStore.openWith(IoStoreBackend(dir));
    eq(again.row('notes', 'n1')?['content'], 'Zażółć gęślą jaźń', 'polskie znaki');
    eq(again.outbox.length, 1);
    eq(again.outbox.single.table, 'notes');
    eq(again.meta('cursor:notes'), '2026-12-01T10:00:00Z');
    again.completeOp(again.outbox.single);
    await again.flush();
    eq((await LocalStore.openWith(IoStoreBackend(dir))).outbox.isEmpty, true);

    await again.wipe();
    eq(await dir.exists(), false, 'wylogowanie czyści dane');
  });

  test('Uszkodzony plik nie blokuje startu', () async {
    final dir = await tmp();
    await File('${dir.path}${Platform.pathSeparator}tasks.json').writeAsString('{to nie jest json');
    final s = await LocalStore.openWith(IoStoreBackend(dir));
    eq(s.rows('tasks').isEmpty, true);
    await dir.delete(recursive: true);
  });
}
