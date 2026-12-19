import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';
import '../calendar/event_tile.dart';
import '../time/work_timer.dart';
import 'task_activity.dart';
import '../navigation.dart';

/// Tworzenie i edycja zadania (także podgląd szczegółów).
class TaskEditor extends StatefulWidget {
  const TaskEditor({super.key, this.task, this.initialProjectId, this.initialDue, this.initialStatus});
  final Task? task;
  final String? initialProjectId;
  final DateTime? initialDue;
  final TaskStatus? initialStatus;

  @override
  State<TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<TaskEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _desc;
  late TaskStatus _status;
  late Priority _priority;
  DateTime? _start;
  DateTime? _due;
  String? _dateError;
  String? _projectId;
  String? _categoryId;
  String? _assigneeId;
  Set<String> _tagIds = {};
  int? _reminderMinutes; // minuty przed terminem
  String? _recurrence;
  bool _dirty = false;

  bool get _isNew => widget.task == null;

  @override
  void initState() {
    super.initState();
    final t = widget.task;
    _title = TextEditingController(text: t?.title ?? '');
    _desc = TextEditingController(text: t?.description ?? '');
    _status = t?.status ?? widget.initialStatus ?? TaskStatus.todo;
    _priority = t?.priority ?? Priority.medium;
    _start = t?.startAt;
    _recurrence = t?.recurrence;
    _due = t?.dueAt ?? widget.initialDue;
    _projectId = t?.projectId ?? widget.initialProjectId;
    _categoryId = t?.categoryId;
    _assigneeId = t?.assigneeId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || t == null) return;
      final repo = context.repoRead;
      setState(() {
        _tagIds = repo.taskTagIds(t.id);
        final r = repo.reminderFor('task', t.id);
        if (r != null && t.dueAt != null) _reminderMinutes = t.dueAt!.difference(r.remindAt).inMinutes;
      });
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
  });

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_start != null && _due != null && _due!.isBefore(_start!)) {
      setState(() => _dateError = 'Termin „do” nie może być wcześniej niż „od”.');
      return;
    }
    if (_start != null && _due == null) {
      setState(() => _dateError = 'Ustaw też termin „do”.');
      return;
    }
    final repo = context.repoRead;
    final ok = guardedSync(context, () {
      final desc = _desc.text.trim().isEmpty ? null : _desc.text.trim();
      final Task saved;
      if (_isNew) {
        saved = repo.newTask(
          title: _title.text,
          description: desc,
          startAt: _start,
          dueAt: _due,
          recurrence: _due == null ? null : _recurrence,
          priority: _priority,
          status: _status,
          projectId: _projectId,
          categoryId: _categoryId,
          assigneeId: _assigneeId,
          tagIds: _tagIds,
        );
      } else {
        final base = widget.task!;
        saved = repo.saveTask(
          Task(
            id: base.id,
            workspaceId: base.workspaceId,
            title: _title.text.trim(),
            description: desc,
            status: _status,
            priority: _priority,
            startAt: _start,
            dueAt: _due,
            recurrence: _due == null ? null : _recurrence,
            projectId: _projectId,
            categoryId: _categoryId,
            assigneeId: _assigneeId,
            completedAt: base.completedAt,
            position: base.position,
            createdBy: base.createdBy,
            createdAt: base.createdAt,
          ),
          tagIds: _tagIds,
        );
      }
      final due = saved.dueAt;
      repo.setReminder(
        'task',
        saved.id,
        due == null || _reminderMinutes == null ? null : due.subtract(Duration(minutes: _reminderMinutes!)),
      );
    });
    if (ok) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final t = widget.task!;
    final repo = context.repoRead;
    if (!await confirmDialog(context, title: 'Usunąć zadanie?', message: '„${t.title}” zostanie usunięte.')) return;
    if (!mounted) return;
    if (guardedSync(context, () => repo.deleteTask(t))) {
      Navigator.of(context).pop();
      showSnack(context, 'Usunięto zadanie', actionLabel: S.t.undo, onAction: () => repo.restoreTask(t));
    }
  }

  Future<bool> _confirmDiscard() async {
    if (!_dirty) return true;
    return confirmDialog(
      context,
      title: 'Odrzucić zmiany?',
      confirmLabel: 'Odrzuć',
      message: 'Niezapisane zmiany zostaną utracone.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final readOnly = !repo.canWrite;
    final project = repo.project(_projectId);
    final category = repo.category(_categoryId);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) {
          _dirty = false;
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            icon: const Icon(Icons.close_rounded),
            onPressed: () => Navigator.maybePop(context),
            tooltip: S.t.close,
          ),
          title: Text(_isNew ? S.t.newTask : 'Zadanie'),
          actions: [
            if (!_isNew && !readOnly)
              IconButton(tooltip: S.t.delete, icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
            if (!readOnly)
              Padding(
                padding: const EdgeInsets.only(right: 12, left: 4),
                child: FilledButton(onPressed: _save, child: Text(S.t.save)),
              ),
          ],
        ),
        body: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
            children: [
              TextFormField(
                controller: _title,
                enabled: !readOnly,
                autofocus: _isNew,
                style: context.text.titleLarge,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 300,
                decoration: InputDecoration(
                  hintText: S.t.taskTitle,
                  counterText: '',
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                ),
                validator: (v) => (v?.trim().isEmpty ?? true) ? S.t.required : null,
                onChanged: (_) {
                  if (!_dirty) setState(() => _dirty = true);
                },
              ),
              const SizedBox(height: 8),
              Text(S.t.status, style: context.text.labelMedium?.copyWith(color: p.textMuted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final st in TaskStatus.values)
                    ChoiceChip(
                      label: Text(S.t.taskStatus(st)),
                      avatar: ColorDot(taskStatusColor(st, p), size: 8),
                      selected: _status == st,
                      onSelected: readOnly ? null : (_) => _touch(() => _status = st),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Text(S.t.priority, style: context.text.labelMedium?.copyWith(color: p.textMuted)),
              const SizedBox(height: 8),
              IgnorePointer(
                ignoring: readOnly,
                child: PrioritySelector(value: _priority, onChanged: (v) => _touch(() => _priority = v)),
              ),
              const SizedBox(height: 18),
              DateTimeFields(
                label: S.t.taskStart,
                value: _start,
                enabled: !readOnly,
                onChanged: (d) => _touch(() {
                  _start = d;
                  _dateError = null;
                  // „Do” nie może być przed „od” — przesuwamy je razem
                  if (d != null && (_due == null || _due!.isBefore(d))) {
                    _due = DateTime(d.year, d.month, d.day, _due?.hour ?? 17, _due?.minute ?? 0);
                    if (_due!.isBefore(d)) _due = d;
                  }
                }),
              ),
              const SizedBox(height: 12),
              DateTimeFields(
                label: S.t.dueDate,
                value: _due,
                enabled: !readOnly,
                onChanged: (d) => _touch(() {
                  _due = d;
                  _dateError = null;
                }),
                quickChoices: true,
              ),
              if (_dateError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(_dateError!, style: context.text.bodySmall?.copyWith(color: SynxColors.danger)),
                ),
              if (_due != null) ...[
                const SizedBox(height: 12),
                PickerField(
                  label: S.t.reminder,
                  icon: Icons.notifications_active_outlined,
                  value: reminderLabel(_reminderMinutes),
                  onTap: readOnly
                      ? () {}
                      : () async {
                          final v = await pickReminder(context, _reminderMinutes);
                          if (v != null) _touch(() => _reminderMinutes = v < 0 ? null : v);
                        },
                ),
                const SizedBox(height: 12),
                PickerField(
                  label: 'Powtarzaj',
                  icon: Icons.repeat_rounded,
                  value: _recurrence == null ? 'Nie powtarzaj' : recurrenceOptions[_recurrence],
                  onTap: readOnly
                      ? () {}
                      : () async {
                          final v = await pickOne<String>(
                            context,
                            title: 'Powtarzaj zadanie',
                            selected: _recurrence ?? '',
                            options: [
                              const PickOption('', 'Nie powtarzaj', leading: Icon(Icons.block_rounded)),
                              for (final e in recurrenceOptions.entries)
                                PickOption(e.key, e.value, leading: const Icon(Icons.repeat_rounded)),
                            ],
                          );
                          if (v != null) _touch(() => _recurrence = v.isEmpty ? null : v);
                        },
                ),
                if (_recurrence != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      'Po oznaczeniu jako zrobione SYNX sam utworzy kolejne zadanie z nowym terminem.',
                      style: context.text.bodySmall?.copyWith(color: context.synx.textMuted),
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              PickerField(
                label: S.t.project,
                icon: Icons.folder_outlined,
                value: project?.name,
                onClear: readOnly ? null : () => _touch(() => _projectId = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final id = await pickProject(context, _projectId);
                        if (id != null) _touch(() => _projectId = id.isEmpty ? null : id);
                      },
              ),
              const SizedBox(height: 12),
              PickerField(
                label: S.t.assignee,
                icon: Icons.person_outline_rounded,
                value: _assigneeId == null ? null : repo.memberName(_assigneeId),
                onClear: readOnly ? null : () => _touch(() => _assigneeId = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final id = await pickMember(context, _assigneeId);
                        if (id != null) _touch(() => _assigneeId = id.isEmpty ? null : id);
                      },
              ),
              const SizedBox(height: 12),
              PickerField(
                label: S.t.category,
                icon: Icons.label_outline_rounded,
                value: category?.name,
                onClear: readOnly ? null : () => _touch(() => _categoryId = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final id = await pickCategory(context, CategoryScope.task, _categoryId);
                        if (id != null) _touch(() => _categoryId = id.isEmpty ? null : id);
                      },
              ),
              const SizedBox(height: 18),
              TagEditor(selected: _tagIds, enabled: !readOnly, onChanged: (s) => _touch(() => _tagIds = s)),
              const SizedBox(height: 18),
              TextFormField(
                controller: _desc,
                enabled: !readOnly,
                minLines: 4,
                maxLines: 14,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: S.t.description, alignLabelWithHint: true),
                onChanged: (_) {
                  if (!_dirty) setState(() => _dirty = true);
                },
              ),
              if (!_isNew) ..._details(context, repo, widget.task!),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _details(BuildContext context, Repository repo, Task t) {
    final p = context.synx;
    final events = repo.eventsForTask(t.id);
    return [
      const SizedBox(height: 24),
      Row(
        children: [
          Text('Powiązane wydarzenia', style: context.text.titleSmall),
          const Spacer(),
          if (repo.canWrite)
            TextButton.icon(
              onPressed: () => openEventEditor(context, taskId: t.id, projectId: t.projectId, start: t.dueAt),
              icon: const Icon(Icons.event_available_outlined, size: 18),
              label: const Text('Zaplanuj w kalendarzu'),
            ),
        ],
      ),
      if (events.isEmpty)
        Text(
          'Brak — możesz zarezerwować czas na to zadanie w kalendarzu.',
          style: context.text.bodySmall?.copyWith(color: p.textMuted),
        ),
      for (final e in events) EventTile(event: e, showDate: true),
      const SizedBox(height: 20),
      TaskTimeRow(task: t),
      const SizedBox(height: 24),
      TaskChecklist(task: t),
      const SizedBox(height: 24),
      TaskAttachments(task: t),
      const SizedBox(height: 24),
      TaskComments(task: t),
      const SizedBox(height: 20),
      Text(
        [
          if (t.createdAt != null)
            'Utworzone ${Dates.numeric(t.createdAt!)}${t.createdBy != null ? ' przez ${repo.memberName(t.createdBy)}' : ''}',
          if (t.completedAt != null) 'zakończone ${Dates.numeric(t.completedAt!)} o ${Dates.time(t.completedAt!)}',
        ].join(' · '),
        style: context.text.bodySmall?.copyWith(color: p.textMuted),
      ),
      if (t.isOverdue(DateTime.now()))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text('Termin minął', style: context.text.labelMedium?.copyWith(color: SynxColors.danger)),
        ),
    ];
  }
}
