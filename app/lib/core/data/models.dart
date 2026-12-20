// Modele danych SYNX. Każdy model odpowiada tabeli w bazie (Supabase)
// i jest przechowywany lokalnie jako mapa JSON (praca offline).

typedef Json = Map<String, dynamic>;

DateTime? _ts(Object? v) => v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toLocal() : null;
String? _tsOut(DateTime? d) => d?.toUtc().toIso8601String();
DateTime? _date(Object? v) {
  if (v is! String || v.length < 10) return null;
  final p = v.substring(0, 10).split('-');
  if (p.length != 3) return null;
  return DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

String? _dateOut(DateTime? d) => d == null
    ? null
    : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;
bool _bool(Object? v, [bool def = false]) => v is bool ? v : def;
int _int(Object? v, [int def = 0]) => v is num ? v.toInt() : (v is String ? int.tryParse(v) ?? def : def);
double _dbl(Object? v, [double def = 0]) => v is num ? v.toDouble() : (v is String ? double.tryParse(v) ?? def : def);

// ---------------------------------------------------------------------
// Typy wyliczeniowe (wartości jak w bazie)
// ---------------------------------------------------------------------

enum TaskStatus {
  todo('todo'),
  inProgress('in_progress'),
  done('done');

  const TaskStatus(this.db);
  final String db;
  static TaskStatus parse(Object? v) => values.firstWhere((e) => e.db == v, orElse: () => todo);
}

enum Priority {
  low('low', 0),
  medium('medium', 1),
  high('high', 2),
  urgent('urgent', 3);

  const Priority(this.db, this.weight);
  final String db;
  final int weight;
  static Priority parse(Object? v) => values.firstWhere((e) => e.db == v, orElse: () => medium);
}

enum ProjectStatus {
  planned('planned'),
  active('active'),
  onHold('on_hold'),
  completed('completed'),
  cancelled('cancelled');

  const ProjectStatus(this.db);
  final String db;
  static ProjectStatus parse(Object? v) => values.firstWhere((e) => e.db == v, orElse: () => planned);
  bool get isOpen => this == planned || this == active || this == onHold;
}

enum WorkspaceRole {
  owner('owner'),
  admin('admin'),
  member('member'),
  viewer('viewer');

  const WorkspaceRole(this.db);
  final String db;
  static WorkspaceRole parse(Object? v) => values.firstWhere((e) => e.db == v, orElse: () => viewer);
  bool get canWrite => this != viewer;
  bool get canManage => this == owner || this == admin;
}

enum CategoryScope {
  task('task'),
  event('event'),
  note('note'),
  project('project');

  const CategoryScope(this.db);
  final String db;
  static CategoryScope parse(Object? v) => values.firstWhere((e) => e.db == v, orElse: () => task);
}

// ---------------------------------------------------------------------
// Konta i firma
// ---------------------------------------------------------------------

class Workspace {
  const Workspace({required this.id, required this.name, required this.ownerId});
  final String id;
  final String name;
  final String ownerId;

  factory Workspace.fromJson(Json j) =>
      Workspace(id: j['id'] as String, name: (j['name'] as String?) ?? '', ownerId: (j['owner_id'] as String?) ?? '');
}

class Member {
  const Member({
    required this.id,
    required this.workspaceId,
    required this.userId,
    required this.role,
    this.displayName,
    this.email,
    this.jobTitle,
    this.approved = true,
  });
  final String id;
  final String workspaceId;
  final String userId;
  final WorkspaceRole role;
  final String? displayName;
  final String? email;
  final String? jobTitle;

  /// false = konto czeka, aż właściciel nada imię, nazwisko i stanowisko.
  final bool approved;

  bool get hasName => displayName?.trim().isNotEmpty ?? false;
  String get name => hasName ? displayName!.trim() : (email?.trim().isNotEmpty ?? false ? email!.trim() : 'Użytkownik');

  /// Imię i nazwisko rozdzielone (do formularza edycji).
  (String, String) get nameParts {
    if (!hasName) return ('', '');
    final s = displayName!.trim();
    final i = s.indexOf(' ');
    return i < 0 ? (s, '') : (s.substring(0, i), s.substring(i + 1).trim());
  }

  factory Member.fromJson(Json j) => Member(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    userId: j['user_id'] as String,
    role: WorkspaceRole.parse(j['role']),
    displayName: _str(j['display_name']),
    email: _str(j['email']),
    jobTitle: _str(j['job_title']),
    approved: j['approved'] != false,
  );
}

class Profile {
  const Profile({required this.id, this.fullName, this.givenName, this.familyName, this.jobTitle, this.avatarUrl});
  final String id;
  final String? fullName;
  final String? givenName;
  final String? familyName;
  final String? jobTitle;
  final String? avatarUrl;

  String get name => (fullName?.trim().isNotEmpty ?? false) ? fullName!.trim() : 'Użytkownik';
  String get firstName => name.split(' ').first;

  factory Profile.fromJson(Json j) => Profile(
    id: j['id'] as String,
    fullName: _str(j['full_name']),
    givenName: _str(j['first_name']),
    familyName: _str(j['last_name']),
    jobTitle: _str(j['job_title']),
    avatarUrl: _str(j['avatar_url']),
  );
}

class UserSettings {
  const UserSettings({
    required this.id,
    this.locale = 'pl',
    this.theme = 'dark',
    this.weekStartsOn = 1,
    this.notificationPrefs = const {},
    this.activeWorkspaceId,
  });
  final String id;
  final String locale;
  final String theme;
  final int weekStartsOn;
  final Map<String, bool> notificationPrefs;
  final String? activeWorkspaceId;

  bool pref(String key) => notificationPrefs[key] ?? true;

  factory UserSettings.fromJson(Json j) {
    final raw = j['notification_prefs'];
    final prefs = <String, bool>{};
    if (raw is Map) {
      raw.forEach((k, v) {
        if (v is bool) prefs['$k'] = v;
      });
    }
    return UserSettings(
      id: j['id'] as String,
      locale: (j['locale'] as String?) ?? 'pl',
      theme: (j['theme'] as String?) ?? 'dark',
      weekStartsOn: _int(j['week_starts_on'], 1),
      notificationPrefs: prefs,
      activeWorkspaceId: _str(j['active_workspace_id']),
    );
  }
}

class WorkspaceModule {
  const WorkspaceModule({required this.id, required this.workspaceId, required this.key, required this.enabled});
  final String id;
  final String workspaceId;
  final String key;
  final bool enabled;

  factory WorkspaceModule.fromJson(Json j) => WorkspaceModule(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    key: (j['module_key'] as String?) ?? '',
    enabled: _bool(j['enabled'], true),
  );
}

class Category {
  const Category({required this.id, required this.workspaceId, required this.scope, required this.name, required this.color});
  final String id;
  final String workspaceId;
  final CategoryScope scope;
  final String name;
  final String color;

  factory Category.fromJson(Json j) => Category(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    scope: CategoryScope.parse(j['scope']),
    name: (j['name'] as String?) ?? '',
    color: (j['color'] as String?) ?? '#C6A45C',
  );

  Json toJson() => {'id': id, 'workspace_id': workspaceId, 'scope': scope.db, 'name': name, 'color': color};
}

class Tag {
  const Tag({required this.id, required this.workspaceId, required this.name, required this.color});
  final String id;
  final String workspaceId;
  final String name;
  final String color;

  factory Tag.fromJson(Json j) => Tag(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    name: (j['name'] as String?) ?? '',
    color: (j['color'] as String?) ?? '#929292',
  );

  Json toJson() => {'id': id, 'workspace_id': workspaceId, 'name': name, 'color': color};
}

// ---------------------------------------------------------------------
// Projekty
// ---------------------------------------------------------------------

class Project {
  const Project({
    required this.id,
    required this.workspaceId,
    required this.name,
    this.description,
    this.status = ProjectStatus.planned,
    this.priority = Priority.medium,
    this.progress = 0,
    this.autoProgress = true,
    this.categoryId,
    this.startDate,
    this.dueDate,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String? description;
  final ProjectStatus status;
  final Priority priority;
  final int progress;
  final bool autoProgress;
  final String? categoryId;
  final DateTime? startDate;
  final DateTime? dueDate;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  factory Project.fromJson(Json j) => Project(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    name: (j['name'] as String?) ?? '',
    description: _str(j['description']),
    status: ProjectStatus.parse(j['status']),
    priority: Priority.parse(j['priority']),
    progress: _int(j['progress']),
    autoProgress: _bool(j['auto_progress'], true),
    categoryId: _str(j['category_id']),
    startDate: _date(j['start_date']),
    dueDate: _date(j['due_date']),
    createdBy: _str(j['created_by']),
    createdAt: _ts(j['created_at']),
    updatedAt: _ts(j['updated_at']),
    deletedAt: _ts(j['deleted_at']),
  );

  Json toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'name': name,
    'description': description,
    'status': status.db,
    'priority': priority.db,
    'progress': progress,
    'auto_progress': autoProgress,
    'category_id': categoryId,
    'start_date': _dateOut(startDate),
    'due_date': _dateOut(dueDate),
    'created_by': createdBy,
    'created_at': _tsOut(createdAt),
    'deleted_at': _tsOut(deletedAt),
  };

  Project copyWith({
    String? name,
    String? description,
    ProjectStatus? status,
    Priority? priority,
    int? progress,
    bool? autoProgress,
    String? categoryId,
    DateTime? startDate,
    DateTime? dueDate,
    DateTime? deletedAt,
    bool clearCategory = false,
    bool clearStart = false,
    bool clearDue = false,
  }) {
    return Project(
      id: id,
      workspaceId: workspaceId,
      name: name ?? this.name,
      description: description ?? this.description,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      progress: progress ?? this.progress,
      autoProgress: autoProgress ?? this.autoProgress,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      startDate: clearStart ? null : (startDate ?? this.startDate),
      dueDate: clearDue ? null : (dueDate ?? this.dueDate),
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}

// ---------------------------------------------------------------------
// Zadania
// ---------------------------------------------------------------------

class Task {
  const Task({
    required this.id,
    required this.workspaceId,
    required this.title,
    this.projectId,
    this.description,
    this.status = TaskStatus.todo,
    this.priority = Priority.medium,
    this.categoryId,
    this.assigneeId,
    this.startAt,
    this.dueAt,
    this.recurrence,
    this.completedAt,
    this.position = 0,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String title;
  final String? projectId;
  final String? description;
  final TaskStatus status;
  final Priority priority;
  final String? categoryId;
  final String? assigneeId;

  /// Początek pracy („od”). Opcjonalny — bez niego zadanie ma tylko termin.
  final DateTime? startAt;

  /// Termin („do”).
  final DateTime? dueAt;

  /// Powtarzanie: daily / weekdays / weekly / biweekly / monthly (null = jednorazowe).
  final String? recurrence;
  final DateTime? completedAt;
  final double position;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDone => status == TaskStatus.done;
  bool get isDeleted => deletedAt != null;

  bool isOverdue(DateTime now) => !isDone && dueAt != null && dueAt!.isBefore(now);

  /// Zadanie z godzinami „od–do” w jednym dniu — rysowane w kalendarzu jako blok.
  bool get hasTimeBlock {
    final s = startAt, d = dueAt;
    if (s == null || d == null || !d.isAfter(s)) return false;
    return s.year == d.year && s.month == d.month && s.day == d.day;
  }

  /// Czy zadanie (od–do) obejmuje ten dzień. Bez „od” — tylko dzień terminu.
  bool coversDay(DateTime day) {
    final due = dueAt;
    if (due == null) return false;
    final d = DateTime(day.year, day.month, day.day);
    final s = startAt ?? due;
    final from = DateTime(s.year, s.month, s.day);
    final to = DateTime(due.year, due.month, due.day);
    return !d.isBefore(from) && !d.isAfter(to);
  }

  factory Task.fromJson(Json j) => Task(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    title: (j['title'] as String?) ?? '',
    projectId: _str(j['project_id']),
    description: _str(j['description']),
    status: TaskStatus.parse(j['status']),
    priority: Priority.parse(j['priority']),
    categoryId: _str(j['category_id']),
    assigneeId: _str(j['assignee_id']),
    startAt: _ts(j['start_at']),
    dueAt: _ts(j['due_at']),
    recurrence: _str(j['recurrence']),
    completedAt: _ts(j['completed_at']),
    position: _dbl(j['position']),
    createdBy: _str(j['created_by']),
    createdAt: _ts(j['created_at']),
    updatedAt: _ts(j['updated_at']),
    deletedAt: _ts(j['deleted_at']),
  );

  Json toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'title': title,
    'project_id': projectId,
    'description': description,
    'status': status.db,
    'priority': priority.db,
    'category_id': categoryId,
    'assignee_id': assigneeId,
    // Wysyłane tylko gdy ustawione — starsza baza bez tej kolumny nadal działa.
    if (startAt != null) 'start_at': _tsOut(startAt),
    'due_at': _tsOut(dueAt),
    if (recurrence != null) 'recurrence': recurrence,
    'completed_at': _tsOut(completedAt),
    'position': position,
    'created_by': createdBy,
    'created_at': _tsOut(createdAt),
    'deleted_at': _tsOut(deletedAt),
  };

  Task copyWith({
    String? title,
    String? projectId,
    String? description,
    TaskStatus? status,
    Priority? priority,
    String? categoryId,
    String? assigneeId,
    DateTime? dueAt,
    DateTime? completedAt,
    double? position,
    DateTime? deletedAt,
    bool clearProject = false,
    bool clearCategory = false,
    bool clearAssignee = false,
    bool clearDue = false,
    bool clearCompleted = false,
  }) {
    return Task(
      id: id,
      workspaceId: workspaceId,
      title: title ?? this.title,
      projectId: clearProject ? null : (projectId ?? this.projectId),
      description: description ?? this.description,
      status: status ?? this.status,
      priority: priority ?? this.priority,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      assigneeId: clearAssignee ? null : (assigneeId ?? this.assigneeId),
      startAt: clearDue ? null : startAt,
      dueAt: clearDue ? null : (dueAt ?? this.dueAt),
      recurrence: recurrence,
      completedAt: clearCompleted ? null : (completedAt ?? this.completedAt),
      position: position ?? this.position,
      createdBy: createdBy,
      createdAt: createdAt,
      updatedAt: updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }
}

class TaskTag {
  const TaskTag({required this.id, required this.workspaceId, required this.taskId, required this.tagId});
  final String id;
  final String workspaceId;
  final String taskId;
  final String tagId;

  factory TaskTag.fromJson(Json j) => TaskTag(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    taskId: j['task_id'] as String,
    tagId: j['tag_id'] as String,
  );
}

class NoteTag {
  const NoteTag({required this.id, required this.workspaceId, required this.noteId, required this.tagId});
  final String id;
  final String workspaceId;
  final String noteId;
  final String tagId;

  factory NoteTag.fromJson(Json j) => NoteTag(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    noteId: j['note_id'] as String,
    tagId: j['tag_id'] as String,
  );
}

// ---------------------------------------------------------------------
// Kalendarz
// ---------------------------------------------------------------------

class CalendarEvent {
  const CalendarEvent({
    required this.id,
    required this.workspaceId,
    required this.title,
    required this.startsAt,
    required this.endsAt,
    this.description,
    this.location,
    this.allDay = false,
    this.isImportant = false,
    this.categoryId,
    this.projectId,
    this.taskId,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String title;
  final DateTime startsAt;
  final DateTime endsAt;
  final String? description;
  final String? location;
  final bool allDay;
  final bool isImportant;
  final String? categoryId;
  final String? projectId;
  final String? taskId;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  /// Czy wydarzenie obejmuje dany dzień (lokalnie).
  bool occursOn(DateTime day) {
    final dayStart = DateTime(day.year, day.month, day.day);
    final dayEnd = dayStart.add(const Duration(days: 1));
    return startsAt.isBefore(dayEnd) && (endsAt.isAfter(dayStart) || !startsAt.isBefore(dayStart));
  }

  factory CalendarEvent.fromJson(Json j) {
    final start = _ts(j['starts_at']) ?? DateTime.now();
    return CalendarEvent(
      id: j['id'] as String,
      workspaceId: j['workspace_id'] as String,
      title: (j['title'] as String?) ?? '',
      startsAt: start,
      endsAt: _ts(j['ends_at']) ?? start,
      description: _str(j['description']),
      location: _str(j['location']),
      allDay: _bool(j['all_day']),
      isImportant: _bool(j['is_important']),
      categoryId: _str(j['category_id']),
      projectId: _str(j['project_id']),
      taskId: _str(j['task_id']),
      createdBy: _str(j['created_by']),
      createdAt: _ts(j['created_at']),
      updatedAt: _ts(j['updated_at']),
      deletedAt: _ts(j['deleted_at']),
    );
  }

  Json toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'title': title,
    'starts_at': _tsOut(startsAt),
    'ends_at': _tsOut(endsAt),
    'description': description,
    'location': location,
    'all_day': allDay,
    'is_important': isImportant,
    'category_id': categoryId,
    'project_id': projectId,
    'task_id': taskId,
    'created_by': createdBy,
    'created_at': _tsOut(createdAt),
    'deleted_at': _tsOut(deletedAt),
  };

  CalendarEvent copyWith({DateTime? deletedAt, DateTime? startsAt, DateTime? endsAt}) => CalendarEvent(
    id: id,
    workspaceId: workspaceId,
    title: title,
    startsAt: startsAt ?? this.startsAt,
    endsAt: endsAt ?? this.endsAt,
    description: description,
    location: location,
    allDay: allDay,
    isImportant: isImportant,
    categoryId: categoryId,
    projectId: projectId,
    taskId: taskId,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt ?? this.deletedAt,
  );
}

class Reminder {
  const Reminder({
    required this.id,
    required this.workspaceId,
    required this.userId,
    required this.entityType,
    required this.entityId,
    required this.remindAt,
    this.sentAt,
  });
  final String id;
  final String workspaceId;
  final String userId;
  final String entityType;
  final String entityId;
  final DateTime remindAt;
  final DateTime? sentAt;

  factory Reminder.fromJson(Json j) => Reminder(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    userId: j['user_id'] as String,
    entityType: (j['entity_type'] as String?) ?? 'event',
    entityId: j['entity_id'] as String,
    remindAt: _ts(j['remind_at']) ?? DateTime.now(),
    sentAt: _ts(j['sent_at']),
  );

  Json toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'user_id': userId,
    'entity_type': entityType,
    'entity_id': entityId,
    'remind_at': _tsOut(remindAt),
    'sent_at': _tsOut(sentAt),
  };
}

// ---------------------------------------------------------------------
// Notatki
// ---------------------------------------------------------------------

class Note {
  const Note({
    required this.id,
    required this.workspaceId,
    required this.title,
    this.content = '',
    this.categoryId,
    this.projectId,
    this.isPinned = false,
    this.createdBy,
    this.createdAt,
    this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String title;
  final String content;
  final String? categoryId;
  final String? projectId;
  final bool isPinned;
  final String? createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  factory Note.fromJson(Json j) => Note(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    title: (j['title'] as String?) ?? '',
    content: (j['content'] as String?) ?? '',
    categoryId: _str(j['category_id']),
    projectId: _str(j['project_id']),
    isPinned: _bool(j['is_pinned']),
    createdBy: _str(j['created_by']),
    createdAt: _ts(j['created_at']),
    updatedAt: _ts(j['updated_at']),
    deletedAt: _ts(j['deleted_at']),
  );

  Json toJson() => {
    'id': id,
    'workspace_id': workspaceId,
    'title': title,
    'content': content,
    'category_id': categoryId,
    'project_id': projectId,
    'is_pinned': isPinned,
    'created_by': createdBy,
    'created_at': _tsOut(createdAt),
    'deleted_at': _tsOut(deletedAt),
  };

  Note copyWith({bool? isPinned, DateTime? deletedAt}) => Note(
    id: id,
    workspaceId: workspaceId,
    title: title,
    content: content,
    categoryId: categoryId,
    projectId: projectId,
    isPinned: isPinned ?? this.isPinned,
    createdBy: createdBy,
    createdAt: createdAt,
    updatedAt: updatedAt,
    deletedAt: deletedAt ?? this.deletedAt,
  );
}

// ---------------------------------------------------------------------
// Powiadomienia, historia, dokumenty, urządzenia
// ---------------------------------------------------------------------

class AppNotification {
  const AppNotification({
    required this.id,
    required this.workspaceId,
    required this.userId,
    required this.type,
    required this.title,
    required this.createdAt,
    this.body,
    this.entityType,
    this.entityId,
    this.isImportant = false,
    this.readAt,
  });

  final String id;
  final String workspaceId;
  final String userId;
  final String type;
  final String title;
  final DateTime createdAt;
  final String? body;
  final String? entityType;
  final String? entityId;
  final bool isImportant;
  final DateTime? readAt;

  bool get isRead => readAt != null;

  factory AppNotification.fromJson(Json j) => AppNotification(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    userId: j['user_id'] as String,
    type: (j['type'] as String?) ?? 'info',
    title: (j['title'] as String?) ?? '',
    createdAt: _ts(j['created_at']) ?? DateTime.now(),
    body: _str(j['body']),
    entityType: _str(j['entity_type']),
    entityId: _str(j['entity_id']),
    isImportant: _bool(j['is_important']),
    readAt: _ts(j['read_at']),
  );
}

class Activity {
  const Activity({
    required this.id,
    required this.workspaceId,
    required this.entityType,
    required this.entityId,
    required this.action,
    required this.createdAt,
    this.actorId,
    this.projectId,
    this.summary,
  });

  final String id;
  final String workspaceId;
  final String entityType;
  final String entityId;
  final String action;
  final DateTime createdAt;
  final String? actorId;
  final String? projectId;
  final String? summary;

  factory Activity.fromJson(Json j) => Activity(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    entityType: (j['entity_type'] as String?) ?? '',
    entityId: (j['entity_id'] as String?) ?? '',
    action: (j['action'] as String?) ?? 'updated',
    createdAt: _ts(j['created_at']) ?? DateTime.now(),
    actorId: _str(j['actor_id']),
    projectId: _str(j['project_id']),
    summary: _str(j['summary']),
  );
}

class DocumentFile {
  const DocumentFile({
    required this.id,
    required this.workspaceId,
    required this.name,
    required this.storagePath,
    this.projectId,
    this.taskId,
    this.mimeType,
    this.sizeBytes,
    this.uploadedBy,
    this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String name;
  final String storagePath;
  final String? projectId;
  final String? taskId;
  final String? mimeType;
  final int? sizeBytes;
  final String? uploadedBy;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
  bool get isImage =>
      (mimeType?.startsWith('image/') ?? false) || RegExp(r'\.(png|jpe?g|gif|webp|heic)$', caseSensitive: false).hasMatch(name);

  factory DocumentFile.fromJson(Json j) => DocumentFile(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    name: (j['name'] as String?) ?? '',
    storagePath: (j['storage_path'] as String?) ?? '',
    projectId: _str(j['project_id']),
    taskId: _str(j['task_id']),
    mimeType: _str(j['mime_type']),
    sizeBytes: j['size_bytes'] == null ? null : _int(j['size_bytes']),
    uploadedBy: _str(j['uploaded_by']),
    createdAt: _ts(j['created_at']),
    deletedAt: _ts(j['deleted_at']),
  );
}

class Device {
  const Device({
    required this.id,
    required this.userId,
    required this.platform,
    this.deviceName,
    this.appVersion,
    this.lastSeenAt,
  });

  final String id;
  final String userId;
  final String platform;
  final String? deviceName;
  final String? appVersion;
  final DateTime? lastSeenAt;

  factory Device.fromJson(Json j) => Device(
    id: j['id'] as String,
    userId: j['user_id'] as String,
    platform: (j['platform'] as String?) ?? 'android',
    deviceName: _str(j['device_name']),
    appVersion: _str(j['app_version']),
    lastSeenAt: _ts(j['last_seen_at']),
  );
}

/// Konwersje dat do zapisu (używane także poza modelami).
abstract final class DbFormat {
  static String? timestamp(DateTime? d) => _tsOut(d);
  static String? date(DateTime? d) => _dateOut(d);
}

/// Komentarz pod zadaniem.
class TaskComment {
  const TaskComment({
    required this.id,
    required this.workspaceId,
    required this.taskId,
    required this.body,
    this.authorId,
    this.createdAt,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String taskId;
  final String body;
  final String? authorId;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;

  factory TaskComment.fromJson(Json j) => TaskComment(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    taskId: j['task_id'] as String,
    body: (j['body'] as String?) ?? '',
    authorId: _str(j['author_id']),
    createdAt: _ts(j['created_at']),
    deletedAt: _ts(j['deleted_at']),
  );
}

/// Wpis czasu pracy (od–do; bez końca = licznik trwa).
class TimeEntry {
  const TimeEntry({
    required this.id,
    required this.workspaceId,
    required this.userId,
    required this.startedAt,
    this.endedAt,
    this.taskId,
    this.note,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String userId;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? taskId;
  final String? note;
  final DateTime? deletedAt;

  bool get isRunning => endedAt == null;
  bool get isDeleted => deletedAt != null;

  Duration duration([DateTime? now]) {
    final end = endedAt ?? now ?? DateTime.now();
    final d = end.difference(startedAt);
    return d.isNegative ? Duration.zero : d;
  }

  /// Część czasu przypadająca na podany dzień (wpis przez północ liczy się do obu dni).
  Duration durationOn(DateTime day, [DateTime? now]) {
    final from = DateTime(day.year, day.month, day.day);
    final to = from.add(const Duration(days: 1));
    final end = endedAt ?? now ?? DateTime.now();
    final s = startedAt.isAfter(from) ? startedAt : from;
    final e = end.isBefore(to) ? end : to;
    return e.isAfter(s) ? e.difference(s) : Duration.zero;
  }

  factory TimeEntry.fromJson(Json j) => TimeEntry(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    userId: j['user_id'] as String,
    startedAt: _ts(j['started_at']) ?? DateTime.now(),
    endedAt: _ts(j['ended_at']),
    taskId: _str(j['task_id']),
    note: _str(j['note']),
    deletedAt: _ts(j['deleted_at']),
  );
}

/// „3 h 05 min”, „45 min”.
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h == 0) return '$m min';
  return '$h h ${m.toString().padLeft(2, '0')} min';
}

/// Licznik: „01:05:09”.
String formatClock(Duration d) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
}

/// Punkt listy kontrolnej w zadaniu.
class ChecklistItem {
  const ChecklistItem({
    required this.id,
    required this.workspaceId,
    required this.taskId,
    required this.title,
    this.done = false,
    this.position = 0,
    this.doneBy,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final String taskId;
  final String title;
  final bool done;
  final double position;
  final String? doneBy;
  final DateTime? deletedAt;

  factory ChecklistItem.fromJson(Json j) => ChecklistItem(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    taskId: j['task_id'] as String,
    title: (j['title'] as String?) ?? '',
    done: j['done'] == true,
    position: _dbl(j['position']),
    doneBy: _str(j['done_by']),
    deletedAt: _ts(j['deleted_at']),
  );
}

/// Opcje powtarzania zadań.
const recurrenceOptions = <String, String>{
  'daily': 'Codziennie',
  'weekdays': 'W dni robocze (pon–pt)',
  'weekly': 'Co tydzień',
  'biweekly': 'Co 2 tygodnie',
  'monthly': 'Co miesiąc',
};

/// Wpis finansowy: przychód albo wydatek.
class FinanceEntry {
  const FinanceEntry({
    required this.id,
    required this.workspaceId,
    required this.income,
    required this.amount,
    required this.date,
    required this.title,
    this.category,
    this.projectId,
    this.counterparty,
    this.paid = true,
    this.dueOn,
    this.note,
    this.deletedAt,
  });

  final String id;
  final String workspaceId;
  final bool income;
  final double amount;
  final DateTime date;
  final String title;
  final String? category;
  final String? projectId;
  final String? counterparty;
  final bool paid;
  final DateTime? dueOn;
  final String? note;
  final DateTime? deletedAt;

  /// Kwota ze znakiem: przychód +, wydatek −.
  double get signed => income ? amount : -amount;
  bool isOverdue(DateTime now) => !paid && dueOn != null && dueOn!.isBefore(DateTime(now.year, now.month, now.day));

  factory FinanceEntry.fromJson(Json j) => FinanceEntry(
    id: j['id'] as String,
    workspaceId: j['workspace_id'] as String,
    income: j['kind'] == 'income',
    amount: _dbl(j['amount']),
    date: _date(j['occurred_on']) ?? DateTime.now(),
    title: (j['title'] as String?) ?? '',
    category: _str(j['category']),
    projectId: _str(j['project_id']),
    counterparty: _str(j['counterparty']),
    paid: j['paid'] != false,
    dueOn: _date(j['due_on']),
    note: _str(j['note']),
    deletedAt: _ts(j['deleted_at']),
  );
}

String _thousands(String digits) {
  final out = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write('\u00a0');
    out.write(digits[i]);
  }
  return out.toString();
}

/// „12 500,50 zł”, „-3 200,00 zł”.
String formatMoney(double v, {bool sign = false}) {
  final neg = v < 0;
  final cents = (v.abs() * 100).round();
  final s = '${_thousands((cents ~/ 100).toString())},${(cents % 100).toString().padLeft(2, '0')} zł';
  if (neg) return '−$s';
  return sign && v > 0 ? '+$s' : s;
}

/// „1 234,5” / „1234.50” → 1234.5 (null gdy niepoprawne).
double? parseMoney(String text) {
  final t = text.replaceAll(RegExp(r'[\s\u00a0zł]'), '').replaceAll(',', '.');
  if (t.isEmpty || '.'.allMatches(t).length > 1) return null;
  final v = double.tryParse(t);
  if (v == null || v <= 0 || v >= 1e9) return null;
  return (v * 100).round() / 100;
}
