import 'package:flutter/material.dart';

import '../core/app_controller.dart';
import '../core/data/models.dart';
import '../shared/widgets/common.dart';
import 'calendar/event_editor.dart';
import 'notes/note_editor.dart';
import 'projects/project_detail.dart';
import 'projects/project_form.dart';
import 'tasks/task_editor.dart';

/// Jedno miejsce otwierania ekranów szczegółów i formularzy — każdy moduł
/// korzysta z tych funkcji, więc zachowanie jest spójne w całej aplikacji.

Future<void> openTaskEditor(BuildContext context, {Task? task, String? projectId, DateTime? dueAt, TaskStatus? status}) =>
    openForm(context, TaskEditor(task: task, initialProjectId: projectId, initialDue: dueAt, initialStatus: status));

Future<void> openEventEditor(BuildContext context, {CalendarEvent? event, DateTime? start, String? projectId, String? taskId}) =>
    openForm(context, EventEditor(event: event, initialStart: start, initialProjectId: projectId, initialTaskId: taskId));

Future<void> openNoteEditor(BuildContext context, {Note? note, String? projectId}) =>
    openForm(context, NoteEditor(note: note, initialProjectId: projectId));

Future<void> openProjectForm(BuildContext context, {Project? project}) => openForm(context, ProjectForm(project: project));

Future<void> openProjectDetail(BuildContext context, Project project) =>
    openDetail(context, ProjectDetailPage(projectId: project.id));

/// Otwiera element wskazany przez powiadomienie lub historię.
Future<void> openEntity(BuildContext context, String? type, String? id) async {
  if (type == null || id == null) return;
  final repo = context.repoRead;
  switch (type) {
    case 'task' || 'tasks':
      final t = repo.task(id);
      if (t != null) return openTaskEditor(context, task: t);
    case 'event' || 'events':
      final e = repo.event(id);
      if (e != null) return openEventEditor(context, event: e);
    case 'note' || 'notes':
      final n = repo.note(id);
      if (n != null) return openNoteEditor(context, note: n);
    case 'project' || 'projects':
      final p = repo.project(id);
      if (p != null) return openProjectDetail(context, p);
    case 'workspace':
      if (repo.workspaces.any((w) => w.id == id)) {
        repo.setActiveWorkspace(id);
        return;
      }
  }
  showSnack(context, 'Ten element został usunięty lub nie jest jeszcze zsynchronizowany.', error: true);
}

/// Arkusz szybkiego dodawania (złoty przycisk „+").
Future<void> showQuickAdd(BuildContext context) async {
  final repo = context.repoRead;
  if (!repo.canWrite) {
    showSnack(context, 'Masz dostęp tylko do odczytu w tej firmie.', error: true);
    return;
  }
  final choice = await pickOne<String>(
    context,
    title: 'Dodaj nowe',
    options: const [
      PickOption('task', 'Zadanie', leading: Icon(Icons.check_circle_outline_rounded), subtitle: 'Coś do zrobienia'),
      PickOption('event', 'Wydarzenie', leading: Icon(Icons.event_outlined), subtitle: 'Spotkanie, termin, wyjazd'),
      PickOption('note', 'Notatka', leading: Icon(Icons.sticky_note_2_outlined), subtitle: 'Pomysł, ustalenia, informacje'),
      PickOption('project', 'Projekt', leading: Icon(Icons.folder_outlined), subtitle: 'Większe przedsięwzięcie z zadaniami'),
    ],
  );
  if (!context.mounted || choice == null) return;
  switch (choice) {
    case 'task':
      await openTaskEditor(context);
    case 'event':
      await openEventEditor(context);
    case 'note':
      await openNoteEditor(context);
    case 'project':
      await openProjectForm(context);
  }
}
