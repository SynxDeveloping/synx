import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../calendar/event_tile.dart';
import '../dashboard/dashboard_page.dart';
import '../navigation.dart';
import '../notes/notes_page.dart';
import '../tasks/task_tile.dart';

/// Panel projektu: przegląd, zadania, notatki, dokumenty i historia.
class ProjectDetailPage extends StatelessWidget {
  const ProjectDetailPage({super.key, required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final project = repo.project(projectId);
    if (project == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const EmptyState(icon: Icons.folder_off_outlined, title: 'Projekt został usunięty'),
      );
    }
    final p = context.synx;
    final progress = repo.projectProgress(project);
    final tasks = repo.tasksForProject(project.id);
    final notes = repo.notes.where((n) => n.projectId == project.id).toList();
    final docs = repo.documents(projectId: project.id);

    return DefaultTabController(
      length: 5,
      child: Scaffold(
        appBar: AppBar(
          title: Text(project.name, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            if (repo.canWrite)
              IconButton(
                tooltip: S.t.edit,
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => openProjectForm(context, project: project),
              ),
            if (repo.canWrite)
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'delete') {
                    final ok = await confirmDialog(
                      context,
                      title: 'Usunąć projekt?',
                      message: 'Zadania i notatki zostaną zachowane, ale stracą powiązanie z projektem.',
                    );
                    if (ok && context.mounted && guardedSync(context, () => repo.deleteProject(project))) {
                      Navigator.of(context).pop();
                    }
                  }
                },
                itemBuilder: (_) => [PopupMenuItem(value: 'delete', child: Text(S.t.delete))],
              ),
          ],
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(118),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Pill(label: S.t.projectStatus(project.status), color: projectStatusColor(project.status), filled: true),
                          PriorityPill(project.priority),
                          if (project.dueDate != null)
                            Text(
                              'Termin: ${Dates.long(project.dueDate!)}',
                              style: context.text.labelMedium?.copyWith(color: p.textMuted),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Expanded(child: GoldProgress(progress / 100, height: 8)),
                          const SizedBox(width: 12),
                          Text('$progress%', style: context.text.titleSmall),
                        ],
                      ),
                    ],
                  ),
                ),
                TabBar(
                  isScrollable: true,
                  tabs: [
                    Tab(text: S.t.overview),
                    Tab(text: '${S.t.navTasks} ${tasks.length}'),
                    Tab(text: '${S.t.navNotes} ${notes.length}'),
                    Tab(text: '${S.t.documents} ${docs.length}'),
                    Tab(text: S.t.history),
                  ],
                ),
              ],
            ),
          ),
        ),
        body: TabBarView(
          children: [
            _Overview(project: project),
            _ProjectTasks(project: project, tasks: tasks),
            _ProjectNotes(project: project, notes: notes),
            _ProjectDocuments(project: project, docs: docs),
            _ProjectHistory(project: project),
          ],
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.project});
  final Project project;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final tasks = repo.tasksForProject(project.id);
    final done = tasks.where((t) => t.isDone).length;
    final overdue = tasks.where((t) => t.isOverdue(DateTime.now())).length;
    final events = repo.eventsForProject(project.id).where((e) => e.endsAt.isAfter(DateTime.now())).toList();
    final category = repo.category(project.categoryId);

    Widget stat(String value, String label, [Color? color]) => Expanded(
      child: SynxCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(value, style: context.text.headlineSmall?.copyWith(color: color)),
            Text(label, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
          ],
        ),
      ),
    );

    Widget row(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(icon, size: 18, color: p.textMuted),
          const SizedBox(width: 12),
          SizedBox(
            width: 140,
            child: Text(label, style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
          ),
          Expanded(child: Text(value, style: context.text.bodyMedium)),
        ],
      ),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            stat('${tasks.length - done}', 'otwarte zadania'),
            const SizedBox(width: 10),
            stat('$done', 'zakończone', SynxColors.success),
            const SizedBox(width: 10),
            stat('$overdue', 'zaległe', overdue > 0 ? SynxColors.danger : null),
          ],
        ),
        const SizedBox(height: 16),
        if (repo.canWrite) ...[
          Text('Zmień status', style: context.text.labelMedium?.copyWith(color: p.textMuted)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in ProjectStatus.values)
                ChoiceChip(
                  label: Text(S.t.projectStatus(s)),
                  selected: project.status == s,
                  onSelected: (_) => guardedSync(context, () => repo.saveProject(project.copyWith(status: s))),
                ),
            ],
          ),
          const SizedBox(height: 16),
        ],
        SynxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(Icons.play_arrow_rounded, S.t.startDate, project.startDate == null ? '—' : Dates.long(project.startDate!)),
              row(Icons.flag_outlined, S.t.endDate, project.dueDate == null ? '—' : Dates.long(project.dueDate!)),
              row(Icons.label_outline_rounded, S.t.category, category?.name ?? '—'),
              row(
                Icons.person_outline_rounded,
                'Utworzył(a)',
                project.createdBy == null ? '—' : repo.memberName(project.createdBy),
              ),
              row(Icons.speed_rounded, S.t.progress, project.autoProgress ? 'Automatycznie z zadań' : 'Ustawiany ręcznie'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(S.t.description, style: context.text.titleSmall),
        const SizedBox(height: 8),
        SelectableText(
          project.description ?? 'Brak opisu.',
          style: context.text.bodyLarge?.copyWith(color: project.description == null ? p.textMuted : null),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(child: Text('Nadchodzące wydarzenia', style: context.text.titleSmall)),
            if (repo.canWrite)
              TextButton.icon(
                onPressed: () => openEventEditor(context, projectId: project.id),
                icon: const Icon(Icons.add_rounded, size: 18),
                label: const Text('Wydarzenie'),
              ),
          ],
        ),
        if (events.isEmpty) Text('Brak zaplanowanych wydarzeń.', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
        for (final e in events) EventTile(event: e, showDate: true),
      ],
    );
  }
}

class _ProjectTasks extends StatelessWidget {
  const _ProjectTasks({required this.project, required this.tasks});
  final Project project;
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final open = tasks.where((t) => !t.isDone).toList()..sort(_cmp);
    final done = tasks.where((t) => t.isDone).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 40),
      children: [
        if (repo.canWrite)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: _QuickTaskField(projectId: project.id),
          ),
        if (tasks.isEmpty) const EmptyState(compact: true, icon: Icons.checklist_rounded, title: 'Brak zadań w projekcie'),
        for (final t in open) TaskTile(task: t, showProject: false),
        if (done.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
            child: Text('Zakończone (${done.length})', style: context.text.labelMedium?.copyWith(color: context.synx.textMuted)),
          ),
          for (final t in done) TaskTile(task: t, showProject: false, dense: true),
        ],
      ],
    );
  }

  static int _cmp(Task a, Task b) {
    if (a.dueAt == null && b.dueAt == null) return b.priority.weight.compareTo(a.priority.weight);
    if (a.dueAt == null) return 1;
    if (b.dueAt == null) return -1;
    return a.dueAt!.compareTo(b.dueAt!);
  }
}

class _QuickTaskField extends StatefulWidget {
  const _QuickTaskField({required this.projectId});
  final String projectId;

  @override
  State<_QuickTaskField> createState() => _QuickTaskFieldState();
}

class _QuickTaskFieldState extends State<_QuickTaskField> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _add() {
    final title = _c.text.trim();
    if (title.isEmpty) return;
    if (guardedSync(context, () => context.repoRead.newTask(title: title, projectId: widget.projectId))) _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: _c,
        onSubmitted: (_) => _add(),
        decoration: InputDecoration(
          hintText: 'Dodaj zadanie do projektu…',
          prefixIcon: Icon(Icons.add_rounded, color: context.synx.gold),
          suffixIcon: IconButton(
            icon: const Icon(Icons.open_in_full_rounded, size: 18),
            tooltip: 'Więcej opcji',
            onPressed: () => openTaskEditor(context, projectId: widget.projectId),
          ),
        ),
      ),
    );
  }
}

class _ProjectNotes extends StatelessWidget {
  const _ProjectNotes({required this.project, required this.notes});
  final Project project;
  final List<Note> notes;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (repo.canWrite)
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => openNoteEditor(context, projectId: project.id),
              icon: const Icon(Icons.note_add_outlined, size: 18),
              label: Text(S.t.newNote),
            ),
          ),
        const SizedBox(height: 12),
        if (notes.isEmpty) const EmptyState(compact: true, icon: Icons.sticky_note_2_outlined, title: 'Brak notatek w projekcie'),
        for (final n in notes)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SizedBox(height: 132, child: NoteCard(note: n)),
          ),
      ],
    );
  }
}

class _ProjectDocuments extends StatefulWidget {
  const _ProjectDocuments({required this.project, required this.docs});
  final Project project;
  final List<DocumentFile> docs;

  @override
  State<_ProjectDocuments> createState() => _ProjectDocumentsState();
}

class _ProjectDocumentsState extends State<_ProjectDocuments> {
  bool _uploading = false;

  Future<void> _upload(Repository repo) async {
    final file = await openFile();
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    final ok = await guarded(context, () async {
      final bytes = await file.readAsBytes();
      await repo.uploadDocument(name: file.name, bytes: bytes, mimeType: file.mimeType, projectId: widget.project.id);
    });
    if (!mounted) return;
    setState(() => _uploading = false);
    if (ok) showSnack(context, 'Dodano dokument „${file.name}”');
  }

  IconData _icon(DocumentFile d) {
    final n = d.name.toLowerCase();
    if (n.endsWith('.pdf')) return Icons.picture_as_pdf_outlined;
    if (RegExp(r'\.(png|jpe?g|gif|webp|heic)$').hasMatch(n)) return Icons.image_outlined;
    if (RegExp(r'\.(xlsx?|csv|ods)$').hasMatch(n)) return Icons.table_chart_outlined;
    if (RegExp(r'\.(docx?|odt|txt|rtf)$').hasMatch(n)) return Icons.description_outlined;
    return Icons.insert_drive_file_outlined;
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (repo.canWrite)
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _uploading ? null : () => _upload(repo),
              icon: _uploading
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.upload_file_rounded, size: 20),
              label: Text(_uploading ? 'Wysyłanie…' : 'Dodaj dokument'),
            ),
          ),
        const SizedBox(height: 8),
        Text(
          'Umowy, faktury, oferty, zdjęcia — do 100 MB. Pliki są prywatne i widoczne tylko dla członków firmy.',
          style: context.text.bodySmall?.copyWith(color: p.textMuted),
        ),
        const SizedBox(height: 12),
        if (widget.docs.isEmpty) const EmptyState(compact: true, icon: Icons.folder_zip_outlined, title: 'Brak dokumentów'),
        for (final d in widget.docs)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(_icon(d), color: p.gold),
              title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                [
                  formatBytes(d.sizeBytes),
                  if (d.createdAt != null) Dates.short(d.createdAt!),
                  if (d.uploadedBy != null) repo.memberName(d.uploadedBy),
                ].where((s) => s.isNotEmpty).join(' · '),
              ),
              onTap: () => guarded(context, () => repo.openDocument(d)),
              trailing: repo.canWrite
                  ? IconButton(
                      tooltip: S.t.delete,
                      icon: const Icon(Icons.delete_outline_rounded),
                      onPressed: () async {
                        if (await confirmDialog(context, title: 'Usunąć dokument?', message: d.name) && context.mounted) {
                          await guarded(context, () => repo.deleteDocument(d));
                        }
                      },
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

class _ProjectHistory extends StatelessWidget {
  const _ProjectHistory({required this.project});
  final Project project;

  @override
  Widget build(BuildContext context) {
    final items = context.repo.activity(projectId: project.id, limit: 200);
    if (items.isEmpty) {
      return const EmptyState(
        icon: Icons.history_rounded,
        title: 'Brak historii',
        message: 'Zmiany w projekcie i jego zadaniach pojawią się tutaj.',
      );
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [for (final a in items) ActivityTile(activity: a)],
    );
  }
}
