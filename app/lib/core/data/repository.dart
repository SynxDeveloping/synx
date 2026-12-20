import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/env.dart';
import '../sync/local_store.dart';
import '../sync/sync_service.dart';
import '../utils/dates.dart';
import '../utils/ids.dart';
import '../l10n/strings.dart';
import 'models.dart';

/// Błąd pokazywany użytkownikowi (np. brak uprawnień, brak internetu).
class SynxException implements Exception {
  const SynxException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Centralne repozytorium danych SYNX.
/// Wszystkie ekrany czytają dane stąd, a każda zmiana:
///  1. zapisuje się natychmiast lokalnie (działa offline),
///  2. trafia do kolejki i jest wysyłana do Supabase w tle.
class Repository extends ChangeNotifier {
  Repository({required this.client, required this.store, required this.sync, required this.userId, required this.email}) {
    sync.addListener(_onSync);
  }

  final SupabaseClient client;
  final LocalStore store;
  final SyncService sync;
  final String userId;
  final String email;

  void _onSync() => notifyListeners();

  // ---------------------------------------------------------------------
  // Pamięć podręczna widoków (przeliczana tylko po zmianie danych)
  // ---------------------------------------------------------------------

  final Map<String, (int, Object?)> _memo = {};
  T _cached<T>(String key, T Function() build) {
    final hit = _memo[key];
    if (hit != null && hit.$1 == store.version) return hit.$2 as T;
    final v = build();
    _memo[key] = (store.version, v);
    return v;
  }

  List<T> _parse<T>(String table, T Function(Json) f) {
    final out = <T>[];
    for (final r in store.rows(table)) {
      try {
        out.add(f(r));
      } catch (_) {
        /* pomijamy uszkodzony wiersz */
      }
    }
    return out;
  }

  // ---------------------------------------------------------------------
  // Użytkownik, firma, uprawnienia
  // ---------------------------------------------------------------------

  Profile get me => _cached('me', () {
    final r = store.row('profiles', userId);
    return r == null ? Profile(id: userId) : Profile.fromJson(r);
  });

  UserSettings get settings => _cached('settings', () {
    final r = store.row('user_settings', userId);
    return r == null ? UserSettings(id: userId) : UserSettings.fromJson(r);
  });

  List<Workspace> get workspaces => _cached('workspaces', () {
    final mine = store
        .rows('workspace_members')
        .where((m) => m['user_id'] == userId && m['approved'] != false)
        .map((m) => m['workspace_id'])
        .toSet();
    final list = _parse('workspaces', Workspace.fromJson).where((w) => mine.contains(w.id)).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });

  Workspace? get workspace => _cached('workspace', () {
    final ws = workspaces;
    if (ws.isEmpty) return null;
    final active = settings.activeWorkspaceId;
    return ws.firstWhere((w) => w.id == active, orElse: () => ws.firstWhere((w) => w.ownerId == userId, orElse: () => ws.first));
  });

  String? get workspaceId => workspace?.id;

  /// Stan dostępu zalogowanej osoby (czy właściciel już ją zatwierdził).
  AccessState get access {
    final mine = _parse('workspace_members', Member.fromJson).where((m) => m.userId == userId).toList();
    if (mine.any((m) => m.approved)) return AccessState.granted;
    if (mine.isNotEmpty) return AccessState.pending;
    return sync.lastSyncedAt == null ? AccessState.loading : AccessState.noAccess;
  }

  /// Osoby czekające na zatwierdzenie w aktywnej firmie.
  List<Member> get pendingMembers => _cached('pending', () {
    final ws = workspaceId;
    return _parse('workspace_members', Member.fromJson).where((m) => m.workspaceId == ws && !m.approved).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
  });

  List<Member> get members => _cached('members', () {
    final ws = workspaceId;
    final list = _parse('workspace_members', Member.fromJson).where((m) => m.workspaceId == ws && m.approved).toList()
      ..sort((a, b) => a.role.index != b.role.index ? a.role.index.compareTo(b.role.index) : a.name.compareTo(b.name));
    return list;
  });

  WorkspaceRole get myRole => _cached('role', () {
    for (final m in members) {
      if (m.userId == userId) return m.role;
    }
    return WorkspaceRole.viewer;
  });

  bool get canWrite => myRole.canWrite;
  bool get canManage => myRole.canManage;
  bool get isOwner => myRole == WorkspaceRole.owner;

  /// Nazwa roli do wyświetlenia. Właściciel, który założył firmę, to
  /// „Właściciel”; pozostali z tą rolą to „Współwłaściciel”.
  String roleLabel(String userId, WorkspaceRole role) {
    if (role != WorkspaceRole.owner) return S.t.role(role);
    final founder = workspace?.ownerId;
    return founder == null || founder.isEmpty || founder == userId ? S.t.role(role) : S.t.coOwner;
  }

  String get myRoleLabel => roleLabel(userId, myRole);

  String memberName(String? id) {
    if (id == null) return '';
    if (id == userId) return me.name;
    for (final m in members) {
      if (m.userId == id) return m.name;
    }
    final p = store.row('profiles', id);
    return p == null ? 'Użytkownik' : Profile.fromJson(p).name;
  }

  Set<String> get enabledModules => _cached('modules', () {
    final list = _parse('workspace_modules', WorkspaceModule.fromJson).where((m) => m.workspaceId == workspaceId).toList();
    if (list.isEmpty) return {'dashboard', 'calendar', 'tasks', 'projects', 'notes', 'notifications', 'finance'};
    final on = list.where((m) => m.enabled).map((m) => m.key).toSet();
    // Nowy moduł bez zapisanego ustawienia = włączony
    if (!list.any((m) => m.key == 'finance')) on.add('finance');
    return on;
  });

  List<WorkspaceModule> get modules => _cached(
    'moduleList',
    () => _parse('workspace_modules', WorkspaceModule.fromJson).where((m) => m.workspaceId == workspaceId).toList(),
  );

  void _requireWrite() {
    if (workspaceId == null) throw const SynxException('Brak aktywnej firmy — poczekaj na synchronizację.');
    if (!canWrite) throw const SynxException('Masz dostęp tylko do odczytu w tej firmie.');
  }

  void _requireManage() {
    if (!canManage) throw const SynxException('Tylko właściciel lub administrator może to zmienić.');
  }

  // ---------------------------------------------------------------------
  // Zapisy (lokalnie + kolejka)
  // ---------------------------------------------------------------------

  void _save(String table, Json row) {
    final id = row['id'] as String;
    final existing = store.row(table, id);
    final merged = <String, dynamic>{...?existing, ...row};
    merged['updated_at'] = DateTime.now().toUtc().toIso8601String();
    store.put(table, merged);
    store.enqueue(PendingOp(table: table, rowId: id, kind: OpKind.upsert));
    sync.schedule();
    notifyListeners();
  }

  void _patch(String table, String id, Json patch) {
    final existing = store.row(table, id);
    if (existing != null) store.put(table, {...existing, ...patch});
    store.enqueue(PendingOp(table: table, rowId: id, kind: OpKind.update, patch: patch));
    sync.schedule();
    notifyListeners();
  }

  void _delete(String table, String id) {
    store.remove(table, id);
    store.enqueue(PendingOp(table: table, rowId: id, kind: OpKind.delete));
    sync.schedule();
    notifyListeners();
  }

  Future<void> refresh() => sync.syncNow();

  // ---------------------------------------------------------------------
  // Kategorie i tagi
  // ---------------------------------------------------------------------

  List<Category> categories([CategoryScope? scope]) => _cached('cat:${scope?.db}', () {
    final list =
        _parse(
            'categories',
            Category.fromJson,
          ).where((c) => c.workspaceId == workspaceId && (scope == null || c.scope == scope)).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });

  Category? category(String? id) => id == null ? null : _byId(categories(), id);

  Category saveCategory({String? id, required CategoryScope scope, required String name, required String color}) {
    _requireWrite();
    final c = Category(id: id ?? newId(), workspaceId: workspaceId!, scope: scope, name: name.trim(), color: color);
    _save('categories', c.toJson());
    return c;
  }

  void deleteCategory(String id) {
    _requireWrite();
    _delete('categories', id);
  }

  List<Tag> get tags => _cached('tags', () {
    final list = _parse('tags', Tag.fromJson).where((t) => t.workspaceId == workspaceId).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return list;
  });

  Tag? tag(String id) => _byId(tags, id);

  Tag saveTag({String? id, required String name, required String color}) {
    _requireWrite();
    final existing = tags.where((t) => t.name.toLowerCase() == name.trim().toLowerCase() && t.id != id);
    if (existing.isNotEmpty) return existing.first;
    final t = Tag(id: id ?? newId(), workspaceId: workspaceId!, name: name.trim(), color: color);
    _save('tags', t.toJson());
    return t;
  }

  void deleteTag(String id) {
    _requireWrite();
    for (final r in store.rows('task_tags').where((r) => r['tag_id'] == id).toList()) {
      store.remove('task_tags', r['id'] as String);
    }
    for (final r in store.rows('note_tags').where((r) => r['tag_id'] == id).toList()) {
      store.remove('note_tags', r['id'] as String);
    }
    _delete('tags', id);
  }

  T? _byId<T>(List<T> list, String id) {
    for (final e in list) {
      final eid = switch (e) {
        Category c => c.id,
        Tag t => t.id,
        Task t => t.id,
        Project p => p.id,
        CalendarEvent ev => ev.id,
        Note n => n.id,
        _ => null,
      };
      if (eid == id) return e;
    }
    return null;
  }

  // ---------------------------------------------------------------------
  // Zadania
  // ---------------------------------------------------------------------

  List<Task> get tasks => _cached('tasks', () {
    return _parse('tasks', Task.fromJson).where((t) => t.workspaceId == workspaceId && !t.isDeleted).toList();
  });

  Task? task(String id) => _byId(tasks, id);

  List<Task> tasksForProject(String projectId) => tasks.where((t) => t.projectId == projectId).toList();

  Set<String> taskTagIds(String taskId) =>
      store.rows('task_tags').where((r) => r['task_id'] == taskId).map((r) => r['tag_id'] as String).toSet();

  List<Tag> tagsForTask(String taskId) {
    final ids = taskTagIds(taskId);
    return tags.where((t) => ids.contains(t.id)).toList();
  }

  Task saveTask(Task task, {Set<String>? tagIds}) {
    _requireWrite();
    var t = task;
    if (t.isDone && t.completedAt == null) t = t.copyWith(completedAt: DateTime.now());
    if (!t.isDone && t.completedAt != null) t = t.copyWith(clearCompleted: true);
    final prev = store.row('tasks', t.id);
    _save('tasks', t.toJson());
    // Pola wysyłane tylko gdy ustawione — wyczyszczenie trzeba wysłać osobno
    final cleared = <String, dynamic>{
      if (t.startAt == null && prev?['start_at'] != null) 'start_at': null,
      if (t.recurrence == null && prev?['recurrence'] != null) 'recurrence': null,
    };
    if (cleared.isNotEmpty) _patch('tasks', t.id, cleared);
    if (tagIds != null) _setTags('task_tags', 'task_id', t.id, tagIds);
    return t;
  }

  Task newTask({
    required String title,
    String? description,
    DateTime? startAt,
    DateTime? dueAt,
    String? recurrence,
    Priority priority = Priority.medium,
    TaskStatus status = TaskStatus.todo,
    String? projectId,
    String? categoryId,
    String? assigneeId,
    Set<String>? tagIds,
  }) {
    _requireWrite();
    final maxPos = tasks.where((t) => t.status == status).fold<double>(0, (m, t) => t.position > m ? t.position : m);
    return saveTask(
      Task(
        id: newId(),
        workspaceId: workspaceId!,
        title: title.trim(),
        description: description,
        startAt: startAt,
        dueAt: dueAt,
        recurrence: recurrence,
        priority: priority,
        status: status,
        projectId: projectId,
        categoryId: categoryId,
        assigneeId: assigneeId,
        position: maxPos + 1,
        createdBy: userId,
        createdAt: DateTime.now(),
      ),
      tagIds: tagIds,
    );
  }

  void setTaskStatus(Task task, TaskStatus status, {double? position}) {
    saveTask(task.copyWith(status: status, position: position));
  }

  void toggleTaskDone(Task task) => setTaskStatus(task, task.isDone ? TaskStatus.todo : TaskStatus.done);

  void deleteTask(Task task) {
    _requireWrite();
    _save('tasks', task.copyWith(deletedAt: DateTime.now()).toJson());
  }

  void restoreTask(Task task) {
    _requireWrite();
    final row = Map<String, dynamic>.from(task.toJson())..['deleted_at'] = null;
    _save('tasks', row);
  }

  void _setTags(String table, String fk, String ownerId, Set<String> tagIds) {
    final current = store.rows(table).where((r) => r[fk] == ownerId).toList();
    final currentIds = current.map((r) => r['tag_id'] as String).toSet();
    for (final r in current) {
      if (!tagIds.contains(r['tag_id'])) _delete(table, r['id'] as String);
    }
    for (final tagId in tagIds.difference(currentIds)) {
      _save(table, {'id': newId(), 'workspace_id': workspaceId, fk: ownerId, 'tag_id': tagId});
    }
  }

  // Widoki zadań
  List<Task> get tasksToday {
    final now = DateTime.now();
    return tasks.where((t) => !t.isDone && t.coversDay(now) && !t.dueAt!.isBefore(Dates.dayStart(now))).toList()..sort(_byDue);
  }

  List<Task> get overdueTasks {
    final start = Dates.dayStart(DateTime.now());
    return tasks.where((t) => !t.isDone && t.dueAt != null && t.dueAt!.isBefore(start)).toList()..sort(_byDue);
  }

  List<Task> get upcomingTasks {
    final end = Dates.dayEnd(DateTime.now());
    return tasks.where((t) => !t.isDone && (t.dueAt == null || !t.dueAt!.isBefore(end))).toList()..sort(_byDue);
  }

  List<Task> get openTasks => tasks.where((t) => !t.isDone).toList();

  static int _byDue(Task a, Task b) {
    if (a.dueAt == null && b.dueAt == null) return b.priority.weight.compareTo(a.priority.weight);
    if (a.dueAt == null) return 1;
    if (b.dueAt == null) return -1;
    return a.dueAt!.compareTo(b.dueAt!);
  }

  int get doneThisWeek {
    final ws = Dates.weekStart(DateTime.now(), startsOn: settings.weekStartsOn);
    return tasks.where((t) => t.isDone && t.completedAt != null && !t.completedAt!.isBefore(ws)).length;
  }

  // ---------------------------------------------------------------------
  // Projekty
  // ---------------------------------------------------------------------

  List<Project> get projects => _cached('projects', () {
    final list = _parse('projects', Project.fromJson).where((p) => p.workspaceId == workspaceId && !p.isDeleted).toList()
      ..sort((a, b) {
        if (a.status.isOpen != b.status.isOpen) return a.status.isOpen ? -1 : 1;
        if (a.dueDate != null && b.dueDate != null) return a.dueDate!.compareTo(b.dueDate!);
        if (a.dueDate != null) return -1;
        if (b.dueDate != null) return 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
    return list;
  });

  Project? project(String? id) => id == null ? null : _byId(projects, id);

  /// Postęp: automatyczny (z zadań) albo ręczny.
  int projectProgress(Project p) {
    if (!p.autoProgress) return p.progress;
    final list = tasksForProject(p.id);
    if (list.isEmpty) return p.progress;
    return (100 * list.where((t) => t.isDone).length / list.length).round();
  }

  Project saveProject(Project p) {
    _requireWrite();
    _save('projects', p.toJson());
    return p;
  }

  Project newProject({
    required String name,
    String? description,
    ProjectStatus status = ProjectStatus.planned,
    Priority priority = Priority.medium,
    DateTime? startDate,
    DateTime? dueDate,
    String? categoryId,
    bool autoProgress = true,
    int progress = 0,
  }) {
    _requireWrite();
    return saveProject(
      Project(
        id: newId(),
        workspaceId: workspaceId!,
        name: name.trim(),
        description: description,
        status: status,
        priority: priority,
        startDate: startDate,
        dueDate: dueDate,
        categoryId: categoryId,
        autoProgress: autoProgress,
        progress: progress,
        createdBy: userId,
        createdAt: DateTime.now(),
      ),
    );
  }

  void deleteProject(Project p) {
    _requireWrite();
    _save('projects', p.copyWith(deletedAt: DateTime.now()).toJson());
  }

  List<Activity> activity({String? projectId, int limit = 50}) => _cached('activity:$projectId:$limit', () {
    final list =
        _parse(
            'activity_log',
            Activity.fromJson,
          ).where((a) => a.workspaceId == workspaceId && (projectId == null || a.projectId == projectId)).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list.take(limit).toList();
  });

  // ---------------------------------------------------------------------
  // Kalendarz
  // ---------------------------------------------------------------------

  List<CalendarEvent> get events => _cached('events', () {
    final list = _parse('events', CalendarEvent.fromJson).where((e) => e.workspaceId == workspaceId && !e.isDeleted).toList()
      ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
    return list;
  });

  CalendarEvent? event(String id) => _byId(events, id);

  List<CalendarEvent> eventsOn(DateTime day) => events.where((e) => e.occursOn(day)).toList()
    ..sort((a, b) {
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      return a.startsAt.compareTo(b.startsAt);
    });

  List<CalendarEvent> eventsBetween(DateTime from, DateTime to) =>
      events.where((e) => e.startsAt.isBefore(to) && e.endsAt.isAfter(from)).toList();

  List<CalendarEvent> upcomingEvents({int days = 7}) {
    final now = DateTime.now();
    final until = Dates.dayEnd(now).add(Duration(days: days));
    return events.where((e) => e.endsAt.isAfter(now) && e.startsAt.isBefore(until)).toList();
  }

  List<CalendarEvent> eventsForTask(String taskId) => events.where((e) => e.taskId == taskId).toList();
  List<CalendarEvent> eventsForProject(String projectId) => events.where((e) => e.projectId == projectId).toList();

  CalendarEvent saveEvent(CalendarEvent e) {
    _requireWrite();
    _save('events', e.toJson());
    return e;
  }

  CalendarEvent newEvent({
    required String title,
    required DateTime startsAt,
    required DateTime endsAt,
    String? description,
    String? location,
    bool allDay = false,
    bool isImportant = false,
    String? categoryId,
    String? projectId,
    String? taskId,
  }) {
    _requireWrite();
    return saveEvent(
      CalendarEvent(
        id: newId(),
        workspaceId: workspaceId!,
        title: title.trim(),
        startsAt: startsAt,
        endsAt: endsAt,
        description: description,
        location: location,
        allDay: allDay,
        isImportant: isImportant,
        categoryId: categoryId,
        projectId: projectId,
        taskId: taskId,
        createdBy: userId,
        createdAt: DateTime.now(),
      ),
    );
  }

  void deleteEvent(CalendarEvent e) {
    _requireWrite();
    _save('events', e.copyWith(deletedAt: DateTime.now()).toJson());
    final r = reminderFor('event', e.id);
    if (r != null) _delete('reminders', r.id);
  }

  void restoreEvent(CalendarEvent e) {
    _requireWrite();
    _save('events', Map<String, dynamic>.from(e.toJson())..['deleted_at'] = null);
  }

  // Przypomnienia (generowane jako powiadomienia przez serwer)
  Reminder? reminderFor(String entityType, String entityId) {
    for (final r in _parse('reminders', Reminder.fromJson)) {
      if (r.entityType == entityType && r.entityId == entityId && r.userId == userId && r.sentAt == null) return r;
    }
    return null;
  }

  void setReminder(String entityType, String entityId, DateTime? at) {
    final existing = reminderFor(entityType, entityId);
    if (at == null) {
      if (existing != null) _delete('reminders', existing.id);
      return;
    }
    if (workspaceId == null) return;
    _save(
      'reminders',
      Reminder(
        id: existing?.id ?? newId(),
        workspaceId: workspaceId!,
        userId: userId,
        entityType: entityType,
        entityId: entityId,
        remindAt: at,
      ).toJson(),
    );
  }

  // ---------------------------------------------------------------------
  // Notatki
  // ---------------------------------------------------------------------

  List<Note> get notes => _cached('notes', () {
    final list = _parse('notes', Note.fromJson).where((n) => n.workspaceId == workspaceId && !n.isDeleted).toList()
      ..sort((a, b) {
        if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
        final ad = a.updatedAt ?? a.createdAt ?? DateTime(2000);
        final bd = b.updatedAt ?? b.createdAt ?? DateTime(2000);
        return bd.compareTo(ad);
      });
    return list;
  });

  Note? note(String id) => _byId(notes, id);

  Set<String> noteTagIds(String noteId) =>
      store.rows('note_tags').where((r) => r['note_id'] == noteId).map((r) => r['tag_id'] as String).toSet();

  List<Tag> tagsForNote(String noteId) {
    final ids = noteTagIds(noteId);
    return tags.where((t) => ids.contains(t.id)).toList();
  }

  Note saveNote(Note n, {Set<String>? tagIds}) {
    _requireWrite();
    _save('notes', n.toJson());
    if (tagIds != null) _setTags('note_tags', 'note_id', n.id, tagIds);
    return n;
  }

  Note createNote({required String title, String content = '', String? categoryId, String? projectId, bool pinned = false}) {
    _requireWrite();
    return saveNote(
      Note(
        id: newId(),
        workspaceId: workspaceId!,
        title: title.trim().isEmpty ? 'Bez tytułu' : title.trim(),
        content: content,
        categoryId: categoryId,
        projectId: projectId,
        isPinned: pinned,
        createdBy: userId,
        createdAt: DateTime.now(),
      ),
    );
  }

  void togglePin(Note n) => saveNote(n.copyWith(isPinned: !n.isPinned));

  void deleteNote(Note n) {
    _requireWrite();
    _save('notes', n.copyWith(deletedAt: DateTime.now()).toJson());
  }

  void restoreNote(Note n) {
    _requireWrite();
    _save('notes', Map<String, dynamic>.from(n.toJson())..['deleted_at'] = null);
  }

  // ---------------------------------------------------------------------
  // Powiadomienia
  // ---------------------------------------------------------------------

  List<AppNotification> get notifications => _cached('notifications', () {
    final ids = workspaces.map((w) => w.id).toSet();
    final list =
        _parse('notifications', AppNotification.fromJson).where((n) => n.userId == userId && ids.contains(n.workspaceId)).toList()
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return list;
  });

  int get unreadCount => notifications.where((n) => !n.isRead).length;

  void markRead(AppNotification n) {
    if (n.isRead) return;
    _patch('notifications', n.id, {'read_at': DateTime.now().toUtc().toIso8601String()});
  }

  void markAllRead() {
    final now = DateTime.now().toUtc().toIso8601String();
    for (final n in notifications.where((n) => !n.isRead)) {
      _patch('notifications', n.id, {'read_at': now});
    }
  }

  void deleteNotification(AppNotification n) => _delete('notifications', n.id);

  void clearReadNotifications() {
    for (final n in notifications.where((n) => n.isRead).toList()) {
      _delete('notifications', n.id);
    }
  }

  // ---------------------------------------------------------------------
  // Dokumenty (wymagają internetu)
  // ---------------------------------------------------------------------

  List<DocumentFile> documents({String? projectId, String? taskId}) => _cached('docs:$projectId:$taskId', () {
    final list =
        _parse('documents', DocumentFile.fromJson)
            .where(
              (d) =>
                  d.workspaceId == workspaceId &&
                  !d.isDeleted &&
                  (projectId == null || d.projectId == projectId) &&
                  (taskId == null || d.taskId == taskId),
            )
            .toList()
          ..sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
    return list;
  });

  Future<void> uploadDocument({
    required String name,
    required Uint8List bytes,
    String? mimeType,
    String? projectId,
    String? taskId,
  }) async {
    _requireWrite();
    if (bytes.length > 100 * 1024 * 1024) throw const SynxException('Plik jest za duży (maksymalnie 100 MB).');
    final id = newId();
    final safeName = name.replaceAll(RegExp(r'[^\w\.\-ąćęłńóśźżĄĆĘŁŃÓŚŹŻ ]'), '_');
    final path = '$workspaceId/$id/$safeName';
    try {
      await client.storage.from('documents').uploadBinary(path, bytes, fileOptions: FileOptions(contentType: mimeType));
      final row = {
        'id': id,
        'workspace_id': workspaceId,
        'project_id': projectId,
        'task_id': ?taskId,
        'name': name,
        'storage_path': path,
        'mime_type': mimeType,
        'size_bytes': bytes.length,
        'uploaded_by': userId,
      };
      final saved = await client.from('documents').insert(row).select().single();
      store.put('documents', Map<String, dynamic>.from(saved));
      notifyListeners();
    } on StorageException catch (e) {
      throw SynxException('Nie udało się wysłać pliku: ${e.message}');
    } on PostgrestException catch (e) {
      throw SynxException('Nie udało się zapisać dokumentu: ${e.message}');
    } catch (_) {
      throw const SynxException('Dodawanie dokumentów wymaga połączenia z internetem.');
    }
  }

  final Map<String, (String, DateTime)> _signed = {};

  /// Podpisany (tymczasowy) adres pliku — do miniatur zdjęć.
  Future<String> fileUrl(DocumentFile d) async {
    final hit = _signed[d.storagePath];
    if (hit != null && hit.$2.isAfter(DateTime.now())) return hit.$1;
    final url = await client.storage.from('documents').createSignedUrl(d.storagePath, 3600);
    _signed[d.storagePath] = (url, DateTime.now().add(const Duration(minutes: 50)));
    return url;
  }

  // ---------------------------------------------------------------------
  // Komentarze w zadaniach
  // ---------------------------------------------------------------------

  List<TaskComment> commentsFor(String taskId) => _cached('comments:$taskId', () {
    return _parse('task_comments', TaskComment.fromJson).where((c) => c.taskId == taskId && !c.isDeleted).toList()
      ..sort((a, b) => (a.createdAt ?? DateTime(2000)).compareTo(b.createdAt ?? DateTime(2000)));
  });

  void addComment(String taskId, String body) {
    _requireWrite();
    final text = body.trim();
    if (text.isEmpty) return;
    if (text.length > 4000) throw const SynxException('Komentarz jest za długi (maksymalnie 4000 znaków).');
    _save('task_comments', {
      'id': newId(),
      'workspace_id': workspaceId,
      'task_id': taskId,
      'author_id': userId,
      'body': text,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  // ---------------------------------------------------------------------
  // Czas pracy
  // ---------------------------------------------------------------------

  /// Wpisy widoczne dla mnie (moje; właściciel / administrator — całego zespołu).
  List<TimeEntry> get timeEntries => _cached('time', () {
    final ws = workspaceId;
    return _parse('time_entries', TimeEntry.fromJson).where((e) => e.workspaceId == ws && !e.isDeleted).toList()
      ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
  });

  TimeEntry? get runningEntry {
    for (final e in timeEntries) {
      if (e.userId == userId && e.isRunning) return e;
    }
    return null;
  }

  List<TimeEntry> timeEntriesFor({String? userId, String? taskId, DateTime? from, DateTime? to}) => timeEntries
      .where(
        (e) =>
            (userId == null || e.userId == userId) &&
            (taskId == null || e.taskId == taskId) &&
            (from == null || (e.endedAt ?? DateTime.now()).isAfter(from)) &&
            (to == null || e.startedAt.isBefore(to)),
      )
      .toList();

  Duration timeOnTask(String taskId) => timeEntriesFor(taskId: taskId).fold(Duration.zero, (sum, e) => sum + e.duration());

  /// Start pracy. Trwający licznik (np. przy innym zadaniu) zostaje zakończony.
  void startWork({String? taskId, String? note}) {
    _requireWrite();
    final now = DateTime.now();
    final running = runningEntry;
    if (running != null) stopWork(at: now);
    _save('time_entries', {
      'id': newId(),
      'workspace_id': workspaceId,
      'user_id': userId,
      'task_id': taskId,
      'note': note,
      'started_at': now.toUtc().toIso8601String(),
      'ended_at': null,
      'created_at': now.toUtc().toIso8601String(),
    });
  }

  void stopWork({DateTime? at}) {
    final running = runningEntry;
    if (running == null) return;
    var end = at ?? DateTime.now();
    // Licznik zapomniany na noc — maksymalnie 24 h jednego wpisu
    final limit = running.startedAt.add(const Duration(hours: 24));
    if (end.isAfter(limit)) end = limit;
    _patch('time_entries', running.id, {'ended_at': end.toUtc().toIso8601String()});
  }

  /// Dodawanie ręczne, poprawki i usuwanie godzin — tylko właściciel / administrator.
  bool canEditTime(TimeEntry e) => canManage;

  /// Dodanie / poprawka wpisu ręcznie.
  void saveTimeEntry({
    String? id,
    String? forUserId,
    required DateTime start,
    required DateTime end,
    String? taskId,
    String? note,
  }) {
    if (!canManage) throw const SynxException('Godziny poprawia właściciel lub administrator.');
    if (!end.isAfter(start)) throw const SynxException('Koniec musi być po początku.');
    if (end.difference(start) > const Duration(hours: 24)) {
      throw const SynxException('Jeden wpis może trwać najwyżej 24 godziny.');
    }
    final existing = id == null ? null : store.row('time_entries', id);
    final fields = {
      'task_id': taskId,
      'note': (note?.trim().isEmpty ?? true) ? null : note!.trim(),
      'started_at': start.toUtc().toIso8601String(),
      'ended_at': end.toUtc().toIso8601String(),
    };
    if (existing != null) {
      // Poprawka (także cudzego wpisu przez właściciela) — tylko aktualizacja
      _patch('time_entries', id!, fields);
    } else {
      _save('time_entries', {
        'id': newId(),
        'workspace_id': workspaceId,
        'user_id': forUserId ?? userId,
        ...fields,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  void deleteTimeEntry(TimeEntry e) {
    if (!canEditTime(e)) throw const SynxException('Godziny usuwa właściciel lub administrator.');
    _patch('time_entries', e.id, {'deleted_at': DateTime.now().toUtc().toIso8601String()});
  }

  // ---------------------------------------------------------------------
  // Lista kontrolna w zadaniu
  // ---------------------------------------------------------------------

  List<ChecklistItem> checklistFor(String taskId) => _cached('check:$taskId', () {
    return _parse('task_checklist_items', ChecklistItem.fromJson).where((c) => c.taskId == taskId && c.deletedAt == null).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
  });

  void addChecklistItem(String taskId, String title) {
    _requireWrite();
    final text = title.trim();
    if (text.isEmpty) return;
    final items = checklistFor(taskId);
    _save('task_checklist_items', {
      'id': newId(),
      'workspace_id': workspaceId,
      'task_id': taskId,
      'title': text.length > 300 ? text.substring(0, 300) : text,
      'done': false,
      'position': items.isEmpty ? 1.0 : items.last.position + 1,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  void toggleChecklistItem(ChecklistItem c) {
    _requireWrite();
    _patch('task_checklist_items', c.id, {'done': !c.done});
  }

  void renameChecklistItem(ChecklistItem c, String title) {
    _requireWrite();
    if (title.trim().isEmpty) return;
    _patch('task_checklist_items', c.id, {'title': title.trim()});
  }

  void deleteChecklistItem(ChecklistItem c) {
    _requireWrite();
    _patch('task_checklist_items', c.id, {'deleted_at': DateTime.now().toUtc().toIso8601String()});
  }

  // ---------------------------------------------------------------------
  // Finanse (tylko właściciel / administrator)
  // ---------------------------------------------------------------------

  List<FinanceEntry> get financeEntries => _cached('finance', () {
    final ws = workspaceId;
    return _parse('finance_entries', FinanceEntry.fromJson).where((e) => e.workspaceId == ws && e.deletedAt == null).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
  });

  /// Kategorie użyte wcześniej (podpowiedzi).
  List<String> financeCategories({required bool income}) {
    final counts = <String, int>{};
    for (final e in financeEntries.where((e) => e.income == income && e.category != null)) {
      counts[e.category!] = (counts[e.category!] ?? 0) + 1;
    }
    final list = counts.keys.toList()..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return list;
  }

  void saveFinance({
    String? id,
    required bool income,
    required double amount,
    required DateTime date,
    required String title,
    String? category,
    String? projectId,
    String? counterparty,
    bool paid = true,
    DateTime? dueOn,
    String? note,
  }) {
    if (!canManage) throw const SynxException('Finansami zarządza właściciel lub administrator.');
    if (title.trim().isEmpty) throw const SynxException('Wpisz tytuł.');
    if (amount <= 0) throw const SynxException('Kwota musi być większa od zera.');
    String? clean(String? s) => (s == null || s.trim().isEmpty) ? null : s.trim();
    String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${Dates.two(d.month)}-${Dates.two(d.day)}';
    final fields = {
      'kind': income ? 'income' : 'expense',
      'amount': amount,
      'occurred_on': day(date),
      'title': title.trim(),
      'category': clean(category),
      'project_id': projectId,
      'counterparty': clean(counterparty),
      'paid': paid,
      'due_on': paid || dueOn == null ? null : day(dueOn),
      'note': clean(note),
    };
    if (id != null && store.row('finance_entries', id) != null) {
      _patch('finance_entries', id, fields);
    } else {
      _save('finance_entries', {
        'id': newId(),
        'workspace_id': workspaceId,
        'currency': 'PLN',
        'created_by': userId,
        ...fields,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
    }
  }

  void setFinancePaid(FinanceEntry e, bool paid) {
    if (!canManage) throw const SynxException('Finansami zarządza właściciel lub administrator.');
    _patch('finance_entries', e.id, {'paid': paid, if (paid) 'due_on': null});
  }

  void deleteFinance(FinanceEntry e) {
    if (!canManage) throw const SynxException('Finansami zarządza właściciel lub administrator.');
    _patch('finance_entries', e.id, {'deleted_at': DateTime.now().toUtc().toIso8601String()});
  }

  bool canDeleteComment(TaskComment c) => c.authorId == userId || canManage;

  void deleteComment(TaskComment c) {
    if (!canDeleteComment(c)) throw const SynxException('Możesz usunąć tylko swój komentarz.');
    _patch('task_comments', c.id, {'deleted_at': DateTime.now().toUtc().toIso8601String()});
  }

  Future<void> openDocument(DocumentFile d) async {
    try {
      final url = await client.storage.from('documents').createSignedUrl(d.storagePath, 600);
      final ok = await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      if (!ok) throw const SynxException('Nie udało się otworzyć pliku.');
    } on SynxException {
      rethrow;
    } catch (_) {
      throw const SynxException('Otwieranie dokumentów wymaga połączenia z internetem.');
    }
  }

  Future<void> deleteDocument(DocumentFile d) async {
    _requireWrite();
    try {
      await client.storage.from('documents').remove([d.storagePath]);
      await client.from('documents').delete().eq('id', d.id);
      store.remove('documents', d.id);
      notifyListeners();
    } on PostgrestException catch (e) {
      throw SynxException(e.message);
    } catch (_) {
      throw const SynxException('Usuwanie dokumentów wymaga połączenia z internetem.');
    }
  }

  // ---------------------------------------------------------------------
  // Profil, ustawienia, firma, zespół
  // ---------------------------------------------------------------------

  /// Imię i nazwisko zmienia każdy sam (stanowisko nadaje właściciel).
  void updateMyName({required String firstName, required String lastName}) {
    final f = firstName.trim(), l = lastName.trim();
    _patch('profiles', userId, {'first_name': f, 'last_name': l, 'full_name': '$f $l'});
    // Nazwa na liście zespołu odświeża się po synchronizacji (trigger w bazie)
    for (final m in store.rows('workspace_members').where((m) => m['user_id'] == userId).toList()) {
      store.put('workspace_members', {...m, 'display_name': '$f $l'});
    }
  }

  void updateSettings({String? theme, String? locale, int? weekStartsOn, Map<String, bool>? prefs, String? activeWorkspaceId}) {
    final s = settings;
    _save('user_settings', {
      'id': userId,
      'locale': locale ?? s.locale,
      'theme': theme ?? s.theme,
      'week_starts_on': weekStartsOn ?? s.weekStartsOn,
      'notification_prefs': prefs ?? s.notificationPrefs,
      'active_workspace_id': activeWorkspaceId ?? s.activeWorkspaceId,
    });
  }

  void setActiveWorkspace(String id) => updateSettings(activeWorkspaceId: id);

  void renameWorkspace(String name) {
    _requireManage();
    _patch('workspaces', workspaceId!, {'name': name.trim()});
  }

  void setModuleEnabled(String key, bool enabled) {
    _requireManage();
    final existing = modules.where((m) => m.key == key).toList();
    _save('workspace_modules', {
      'id': existing.isEmpty ? newId() : existing.first.id,
      'workspace_id': workspaceId,
      'module_key': key,
      'enabled': enabled,
    });
  }

  Future<void> addMember(String email, WorkspaceRole role) async {
    _requireManage();
    try {
      await client.rpc('add_workspace_member', params: {'p_workspace': workspaceId, 'p_email': email.trim(), 'p_role': role.db});
      await sync.syncNow();
    } on PostgrestException catch (e) {
      throw SynxException(e.message);
    } catch (_) {
      throw const SynxException('Dodawanie osób wymaga połączenia z internetem.');
    }
  }

  /// Zatwierdza osobę / zmienia jej stanowisko i rolę.
  Future<void> setMemberDetails(Member m, {String? jobTitle, WorkspaceRole? role}) async {
    _requireManage();
    try {
      await client.rpc(
        'set_member_details',
        params: {
          'p_member': m.id,
          'p_first': null,
          'p_last': null,
          'p_job': jobTitle?.trim() ?? '',
          'p_role': m.role == WorkspaceRole.owner ? null : role?.db,
        },
      );
      await sync.syncNow();
    } on PostgrestException catch (e) {
      throw SynxException(e.message);
    } catch (_) {
      throw const SynxException('Zatwierdzanie osób wymaga połączenia z internetem.');
    }
  }

  void changeMemberRole(Member m, WorkspaceRole role) {
    _requireManage();
    if (m.role == WorkspaceRole.owner) throw const SynxException('Nie można zmienić roli właściciela.');
    _patch('workspace_members', m.id, {'role': role.db});
  }

  void removeMember(Member m) {
    if (m.userId != userId) _requireManage();
    if (m.role == WorkspaceRole.owner) throw const SynxException('Właściciela nie można usunąć z firmy.');
    _delete('workspace_members', m.id);
  }

  Future<String> createWorkspace(String name) async {
    try {
      final id = await client.rpc('create_workspace', params: {'p_name': name.trim()}) as String;
      await sync.syncNow();
      setActiveWorkspace(id);
      return id;
    } on PostgrestException catch (e) {
      throw SynxException(e.message);
    } catch (_) {
      throw const SynxException('Tworzenie firmy wymaga połączenia z internetem.');
    }
  }

  // Urządzenia / sesje
  List<Device> get devices => _cached('devices', () {
    final list = _parse('user_devices', Device.fromJson).where((d) => d.userId == userId).toList()
      ..sort((a, b) => (b.lastSeenAt ?? DateTime(2000)).compareTo(a.lastSeenAt ?? DateTime(2000)));
    return list;
  });

  void registerDevice({required String id, required String platform, required String name}) {
    _save('user_devices', {
      'id': id,
      'user_id': userId,
      'platform': platform,
      'device_name': name,
      'app_version': AppInfo.version,
      'last_seen_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  void removeDevice(Device d) => _delete('user_devices', d.id);

  /// Token powiadomień push tego urządzenia (Firebase / subskrypcja Web Push).
  void setPushToken(String deviceId, String? token) {
    if (store.row('user_devices', deviceId)?['push_token'] == token) return;
    _patch('user_devices', deviceId, {'push_token': token});
  }

  // Aktualizacje
  String? config(String key) => store.row('app_config', key)?['value'] as String?;

  // ---------------------------------------------------------------------
  // Wyszukiwanie
  // ---------------------------------------------------------------------

  SearchResults search(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return const SearchResults();
    bool m(String? s) => s != null && s.toLowerCase().contains(q);
    return SearchResults(
      tasks: tasks.where((t) => m(t.title) || m(t.description)).take(20).toList(),
      projects: projects.where((p) => m(p.name) || m(p.description)).take(10).toList(),
      events: events.where((e) => m(e.title) || m(e.description) || m(e.location)).take(10).toList(),
      notes: notes.where((n) => m(n.title) || m(n.content)).take(20).toList(),
    );
  }

  @override
  void dispose() {
    sync.removeListener(_onSync);
    super.dispose();
  }
}

enum AccessState { loading, granted, pending, noAccess }

class SearchResults {
  const SearchResults({this.tasks = const [], this.projects = const [], this.events = const [], this.notes = const []});
  final List<Task> tasks;
  final List<Project> projects;
  final List<CalendarEvent> events;
  final List<Note> notes;
  bool get isEmpty => tasks.isEmpty && projects.isEmpty && events.isEmpty && notes.isEmpty;
}
