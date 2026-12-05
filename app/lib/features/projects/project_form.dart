import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';

/// Tworzenie i edycja projektu.
class ProjectForm extends StatefulWidget {
  const ProjectForm({super.key, this.project});
  final Project? project;

  @override
  State<ProjectForm> createState() => _ProjectFormState();
}

class _ProjectFormState extends State<ProjectForm> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _desc;
  late ProjectStatus _status;
  late Priority _priority;
  DateTime? _start;
  DateTime? _due;
  String? _categoryId;
  late bool _auto;
  late double _progress;
  String? _dateError;

  bool get _isNew => widget.project == null;

  @override
  void initState() {
    super.initState();
    final pr = widget.project;
    _name = TextEditingController(text: pr?.name ?? '');
    _desc = TextEditingController(text: pr?.description ?? '');
    _status = pr?.status ?? ProjectStatus.planned;
    _priority = pr?.priority ?? Priority.medium;
    _start = pr?.startDate ?? (pr == null ? Dates.dayStart(DateTime.now()) : null);
    _due = pr?.dueDate;
    _categoryId = pr?.categoryId;
    _auto = pr?.autoProgress ?? true;
    _progress = (pr?.progress ?? 0).toDouble();
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    if (_start != null && _due != null && _due!.isBefore(_start!)) {
      setState(() => _dateError = 'Termin zakończenia nie może być przed rozpoczęciem');
      return;
    }
    final repo = context.repoRead;
    final desc = _desc.text.trim().isEmpty ? null : _desc.text.trim();
    final ok = guardedSync(context, () {
      if (_isNew) {
        repo.newProject(
          name: _name.text,
          description: desc,
          status: _status,
          priority: _priority,
          startDate: _start,
          dueDate: _due,
          categoryId: _categoryId,
          autoProgress: _auto,
          progress: _progress.round(),
        );
      } else {
        final b = widget.project!;
        repo.saveProject(
          Project(
            id: b.id,
            workspaceId: b.workspaceId,
            name: _name.text.trim(),
            description: desc,
            status: _status,
            priority: _priority,
            startDate: _start,
            dueDate: _due,
            categoryId: _categoryId,
            autoProgress: _auto,
            progress: _auto ? b.progress : _progress.round(),
            createdBy: b.createdBy,
            createdAt: b.createdAt,
          ),
        );
      }
    });
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context), tooltip: S.t.close),
        title: Text(_isNew ? S.t.newProject : 'Edytuj projekt'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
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
              controller: _name,
              autofocus: _isNew,
              style: context.text.titleLarge,
              maxLength: 160,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                hintText: S.t.projectName,
                counterText: '',
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
              validator: (v) => (v?.trim().isEmpty ?? true) ? S.t.required : null,
            ),
            const SizedBox(height: 8),
            Text(S.t.status, style: context.text.labelMedium?.copyWith(color: p.textMuted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in ProjectStatus.values)
                  ChoiceChip(
                    label: Text(S.t.projectStatus(s)),
                    avatar: ColorDot(projectStatusColor(s), size: 8),
                    selected: _status == s,
                    onSelected: (_) => setState(() => _status = s),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Text(S.t.priority, style: context.text.labelMedium?.copyWith(color: p.textMuted)),
            const SizedBox(height: 8),
            PrioritySelector(value: _priority, onChanged: (v) => setState(() => _priority = v)),
            const SizedBox(height: 18),
            DateTimeFields(
              label: S.t.startDate,
              value: _start,
              dateOnly: true,
              onChanged: (d) => setState(() {
                _start = d == null ? null : Dates.dayStart(d);
                _dateError = null;
              }),
            ),
            const SizedBox(height: 12),
            DateTimeFields(
              label: S.t.endDate,
              value: _due,
              dateOnly: true,
              onChanged: (d) => setState(() {
                _due = d == null ? null : Dates.dayStart(d);
                _dateError = null;
              }),
            ),
            if (_dateError != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_dateError!, style: context.text.bodySmall?.copyWith(color: Theme.of(context).colorScheme.error)),
              ),
            const SizedBox(height: 12),
            PickerField(
              label: S.t.category,
              icon: Icons.label_outline_rounded,
              value: repo.category(_categoryId)?.name,
              onClear: () => setState(() => _categoryId = null),
              onTap: () async {
                final id = await pickCategory(context, CategoryScope.project, _categoryId);
                if (id != null) setState(() => _categoryId = id.isEmpty ? null : id);
              },
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(S.t.autoProgress),
              subtitle: const Text('Postęp = procent zakończonych zadań projektu'),
              value: _auto,
              onChanged: (v) => setState(() => _auto = v),
            ),
            if (!_auto) ...[
              Text('${S.t.progress}: ${_progress.round()}%', style: context.text.labelLarge),
              Slider(
                value: _progress,
                min: 0,
                max: 100,
                divisions: 20,
                label: '${_progress.round()}%',
                onChanged: (v) => setState(() => _progress = v),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _desc,
              minLines: 4,
              maxLines: 14,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: S.t.description, alignLabelWithHint: true),
            ),
          ],
        ),
      ),
    );
  }
}
