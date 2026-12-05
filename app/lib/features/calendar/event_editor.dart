import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';
import '../navigation.dart';

/// Tworzenie i edycja wydarzenia w kalendarzu.
class EventEditor extends StatefulWidget {
  const EventEditor({super.key, this.event, this.initialStart, this.initialProjectId, this.initialTaskId});
  final CalendarEvent? event;
  final DateTime? initialStart;
  final String? initialProjectId;
  final String? initialTaskId;

  @override
  State<EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<EventEditor> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _desc;
  late final TextEditingController _location;
  late DateTime _start;
  late DateTime _end;
  late bool _allDay;
  late bool _important;
  String? _categoryId;
  String? _projectId;
  String? _taskId;
  int? _reminderMinutes;
  bool _dirty = false;
  String? _dateError;

  bool get _isNew => widget.event == null;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    _title = TextEditingController(text: e?.title ?? '');
    _desc = TextEditingController(text: e?.description ?? '');
    _location = TextEditingController(text: e?.location ?? '');
    final now = DateTime.now();
    final defaultStart = widget.initialStart ?? DateTime(now.year, now.month, now.day, now.hour + 1);
    final start =
        e?.startsAt ??
        (defaultStart.hour == 0 && defaultStart.minute == 0 && widget.initialStart != null
            ? defaultStart.copyWith(hour: 9)
            : defaultStart);
    _start = start;
    _end = e?.endsAt ?? start.add(const Duration(hours: 1));
    _allDay = e?.allDay ?? false;
    _important = e?.isImportant ?? false;
    _categoryId = e?.categoryId;
    _projectId = e?.projectId ?? widget.initialProjectId;
    _taskId = e?.taskId ?? widget.initialTaskId;
    if (e == null && widget.initialTaskId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final t = context.repoRead.task(widget.initialTaskId!);
        if (t != null && mounted && _title.text.isEmpty) setState(() => _title.text = t.title);
      });
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || e == null) return;
      final r = context.repoRead.reminderFor('event', e.id);
      if (r != null) setState(() => _reminderMinutes = e.startsAt.difference(r.remindAt).inMinutes);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _desc.dispose();
    _location.dispose();
    super.dispose();
  }

  void _touch(VoidCallback f) => setState(() {
    f();
    _dirty = true;
    _dateError = null;
  });

  void _setStart(DateTime? d) {
    if (d == null) return;
    final duration = _end.difference(_start);
    _touch(() {
      _start = d;
      _end = d.add(duration.isNegative ? const Duration(hours: 1) : duration);
    });
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    var start = _start, end = _end;
    if (_allDay) {
      start = Dates.dayStart(_start);
      end = Dates.dayStart(_end).add(const Duration(hours: 23, minutes: 59));
    }
    if (end.isBefore(start)) {
      setState(() => _dateError = 'Koniec nie może być przed początkiem');
      return;
    }
    final repo = context.repoRead;
    final ok = guardedSync(context, () {
      final desc = _desc.text.trim().isEmpty ? null : _desc.text.trim();
      final loc = _location.text.trim().isEmpty ? null : _location.text.trim();
      final CalendarEvent saved;
      if (_isNew) {
        saved = repo.newEvent(
          title: _title.text,
          startsAt: start,
          endsAt: end,
          description: desc,
          location: loc,
          allDay: _allDay,
          isImportant: _important,
          categoryId: _categoryId,
          projectId: _projectId,
          taskId: _taskId,
        );
      } else {
        final b = widget.event!;
        saved = repo.saveEvent(
          CalendarEvent(
            id: b.id,
            workspaceId: b.workspaceId,
            title: _title.text.trim(),
            startsAt: start,
            endsAt: end,
            description: desc,
            location: loc,
            allDay: _allDay,
            isImportant: _important,
            categoryId: _categoryId,
            projectId: _projectId,
            taskId: _taskId,
            createdBy: b.createdBy,
            createdAt: b.createdAt,
          ),
        );
      }
      repo.setReminder('event', saved.id, _reminderMinutes == null ? null : start.subtract(Duration(minutes: _reminderMinutes!)));
    });
    if (ok) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final e = widget.event!;
    final repo = context.repoRead;
    if (!await confirmDialog(context, title: 'Usunąć wydarzenie?', message: '„${e.title}” zniknie z kalendarza.')) return;
    if (!mounted) return;
    if (guardedSync(context, () => repo.deleteEvent(e))) {
      Navigator.of(context).pop();
      showSnack(context, 'Usunięto wydarzenie', actionLabel: S.t.undo, onAction: () => repo.restoreEvent(e));
    }
  }

  Future<String?> _pickTask() {
    final repo = context.repoRead;
    final open = repo.tasks.where((t) => !t.isDone || t.id == _taskId).toList()
      ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return pickOne<String>(
      context,
      title: S.t.linkedTask,
      selected: _taskId ?? '',
      options: [
        PickOption('', S.t.none, leading: const Icon(Icons.link_off_rounded)),
        for (final t in open.take(80))
          PickOption(
            t.id,
            t.title,
            leading: Icon(Icons.check_circle_outline_rounded, color: priorityColor(t.priority)),
            subtitle: t.dueAt == null ? null : Dates.relative(t.dueAt!),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final readOnly = !repo.canWrite;
    final linkedTask = _taskId == null ? null : repo.task(_taskId!);

    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        final discard = await confirmDialog(context, title: 'Odrzucić zmiany?', confirmLabel: 'Odrzuć');
        if (discard && context.mounted) {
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
          title: Text(_isNew ? S.t.newEvent : 'Wydarzenie'),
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
                autofocus: _isNew && widget.initialTaskId == null,
                style: context.text.titleLarge,
                maxLength: 300,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  hintText: S.t.eventTitle,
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
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(S.t.allDay),
                secondary: const Icon(Icons.wb_sunny_outlined),
                value: _allDay,
                onChanged: readOnly ? null : (v) => _touch(() => _allDay = v),
              ),
              const SizedBox(height: 8),
              DateTimeFields(
                label: S.t.start,
                value: _start,
                enabled: !readOnly,
                allowClear: false,
                dateOnly: _allDay,
                onChanged: _setStart,
              ),
              const SizedBox(height: 12),
              DateTimeFields(
                label: S.t.end,
                value: _end,
                enabled: !readOnly,
                allowClear: false,
                dateOnly: _allDay,
                onChanged: (d) {
                  if (d != null) _touch(() => _end = d);
                },
              ),
              if (_dateError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(_dateError!, style: context.text.bodySmall?.copyWith(color: SynxColors.danger)),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _location,
                enabled: !readOnly,
                maxLength: 300,
                decoration: InputDecoration(
                  labelText: S.t.location,
                  prefixIcon: const Icon(Icons.place_outlined),
                  counterText: '',
                ),
                onChanged: (_) {
                  if (!_dirty) setState(() => _dirty = true);
                },
              ),
              const SizedBox(height: 12),
              PickerField(
                label: S.t.reminder,
                icon: Icons.notifications_active_outlined,
                value: reminderLabel(_reminderMinutes),
                onClear: readOnly ? null : () => _touch(() => _reminderMinutes = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final v = await pickReminder(context, _reminderMinutes);
                        if (v != null) _touch(() => _reminderMinutes = v < 0 ? null : v);
                      },
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(S.t.important),
                subtitle: const Text('Wyróżnione w kalendarzu i na Dashboardzie'),
                secondary: Icon(Icons.star_outline_rounded, color: _important ? SynxColors.warning : null),
                value: _important,
                onChanged: readOnly ? null : (v) => _touch(() => _important = v),
              ),
              const SizedBox(height: 8),
              PickerField(
                label: S.t.category,
                icon: Icons.label_outline_rounded,
                value: repo.category(_categoryId)?.name,
                onClear: readOnly ? null : () => _touch(() => _categoryId = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final id = await pickCategory(context, CategoryScope.event, _categoryId);
                        if (id != null) _touch(() => _categoryId = id.isEmpty ? null : id);
                      },
              ),
              const SizedBox(height: 12),
              PickerField(
                label: S.t.project,
                icon: Icons.folder_outlined,
                value: repo.project(_projectId)?.name,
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
                label: S.t.linkedTask,
                icon: Icons.link_rounded,
                value: linkedTask?.title,
                onClear: readOnly ? null : () => _touch(() => _taskId = null),
                onTap: readOnly
                    ? () {}
                    : () async {
                        final id = await _pickTask();
                        if (id != null) _touch(() => _taskId = id.isEmpty ? null : id);
                      },
              ),
              if (linkedTask != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => openTaskEditor(context, task: linkedTask),
                    icon: const Icon(Icons.open_in_new_rounded, size: 16),
                    label: const Text('Otwórz zadanie'),
                  ),
                ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _desc,
                enabled: !readOnly,
                minLines: 3,
                maxLines: 12,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: S.t.description, alignLabelWithHint: true),
                onChanged: (_) {
                  if (!_dirty) setState(() => _dirty = true);
                },
              ),
              if (!_isNew && widget.event!.createdBy != null) ...[
                const SizedBox(height: 16),
                Text(
                  'Dodane przez ${repo.memberName(widget.event!.createdBy)}',
                  style: context.text.bodySmall?.copyWith(color: p.textMuted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
