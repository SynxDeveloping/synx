import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import 'common.dart';

/// Data + godzina z szybkimi wyborami (Dziś, Jutro, Za tydzień).
class DateTimeFields extends StatelessWidget {
  const DateTimeFields({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.enabled = true,
    this.quickChoices = false,
    this.allowClear = true,
    this.dateOnly = false,
  });

  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool enabled;
  final bool quickChoices;
  final bool allowClear;
  final bool dateOnly;

  @override
  Widget build(BuildContext context) {
    final v = value;
    final hasTime = v != null && !(v.hour == 0 && v.minute == 0);

    Future<void> pickD() async {
      final d = await pickDate(context, initial: v);
      if (d == null) return;
      onChanged(DateTime(d.year, d.month, d.day, v?.hour ?? (dateOnly ? 0 : 17), v?.minute ?? 0));
    }

    Future<void> pickT() async {
      final t = await pickTime(context, initial: v == null ? null : TimeOfDay.fromDateTime(v));
      if (t == null) return;
      final base = v ?? DateTime.now();
      onChanged(DateTime(base.year, base.month, base.day, t.hour, t.minute));
    }

    DateTime at(int addDays, [int hour = 17]) {
      final n = DateTime.now();
      return DateTime(n.year, n.month, n.day + addDays, v?.hour ?? hour, v?.minute ?? 0);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              flex: 3,
              child: PickerField(
                label: label,
                icon: Icons.event_outlined,
                value: v == null ? null : Dates.capitalize(Dates.weekdayLong(v)),
                onTap: enabled ? pickD : () {},
                onClear: enabled && allowClear && v != null ? () => onChanged(null) : null,
              ),
            ),
            if (!dateOnly) ...[
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: PickerField(
                  label: 'Godzina',
                  icon: Icons.schedule_rounded,
                  value: v == null ? null : (hasTime ? Dates.time(v) : 'bez godziny'),
                  onTap: enabled ? pickT : () {},
                ),
              ),
            ],
          ],
        ),
        if (quickChoices && enabled) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ActionChip(label: Text(S.t.today), onPressed: () => onChanged(at(0))),
              ActionChip(label: Text(S.t.tomorrow), onPressed: () => onChanged(at(1, 9))),
              ActionChip(label: const Text('Za tydzień'), onPressed: () => onChanged(at(7, 9))),
            ],
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Przypomnienia
// ---------------------------------------------------------------------

const reminderOptions = <int, String>{
  0: 'W momencie terminu',
  15: '15 minut przed',
  60: '1 godzinę przed',
  1440: '1 dzień przed',
};

String? reminderLabel(int? minutes) {
  if (minutes == null) return null;
  return reminderOptions[minutes] ?? '$minutes min przed';
}

/// Zwraca minuty przed terminem, -1 = brak przypomnienia, null = anulowano.
Future<int?> pickReminder(BuildContext context, int? current) => pickOne<int>(
  context,
  title: S.t.reminder,
  selected: current ?? -1,
  options: [
    const PickOption(-1, 'Bez przypomnienia', leading: Icon(Icons.notifications_off_outlined)),
    for (final e in reminderOptions.entries) PickOption(e.key, e.value, leading: const Icon(Icons.notifications_active_outlined)),
  ],
);

// ---------------------------------------------------------------------
// Projekt, osoba, kategoria — zwracają id; '' = wyczyść; null = anulowano
// ---------------------------------------------------------------------

Future<String?> pickProject(BuildContext context, String? current) {
  final repo = context.repoRead;
  return pickOne<String>(
    context,
    title: S.t.project,
    selected: current ?? '',
    options: [
      PickOption('', S.t.noProject, leading: const Icon(Icons.folder_off_outlined)),
      for (final p in repo.projects.where((p) => p.status.isOpen || p.id == current))
        PickOption(
          p.id,
          p.name,
          leading: Icon(Icons.folder_rounded, color: projectStatusColor(p.status)),
          subtitle: S.t.projectStatus(p.status),
        ),
    ],
  );
}

Future<String?> pickMember(BuildContext context, String? current) {
  final repo = context.repoRead;
  return pickOne<String>(
    context,
    title: S.t.assignee,
    selected: current ?? '',
    options: [
      PickOption('', S.t.nobody, leading: const Icon(Icons.person_off_outlined)),
      for (final m in repo.members)
        PickOption(
          m.userId,
          m.userId == repo.userId ? '${m.name} (Ty)' : m.name,
          leading: Avatar(m.name, size: 30),
          subtitle: repo.roleLabel(m.userId, m.role),
        ),
    ],
  );
}

Future<String?> pickCategory(BuildContext context, CategoryScope scope, String? current) async {
  final repo = context.repoRead;
  final id = await pickOne<String>(
    context,
    title: S.t.category,
    selected: current ?? '',
    options: [
      PickOption('', S.t.none, leading: const Icon(Icons.label_off_outlined)),
      for (final c in repo.categories(scope)) PickOption(c.id, c.name, leading: ColorDot(SynxColors.fromHex(c.color), size: 14)),
      if (repo.canWrite) const PickOption('_new', 'Nowa kategoria…', leading: Icon(Icons.add_rounded)),
    ],
  );
  if (id != '_new' || !context.mounted) return id;
  final created = await showCategoryDialog(context, scope);
  return created?.id;
}

/// Okno tworzenia / edycji kategorii.
Future<Category?> showCategoryDialog(BuildContext context, CategoryScope scope, {Category? existing}) async {
  final repo = context.repoRead;
  final name = TextEditingController(text: existing?.name);
  var color = existing == null ? SynxColors.choices.first : SynxColors.fromHex(existing.color);
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(existing == null ? 'Nowa kategoria' : 'Edytuj kategorię'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Nazwa', counterText: ''),
              ),
              const SizedBox(height: 16),
              ColorChoice(value: color, onChanged: (c) => setS(() => color = c)),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, name.text.trim().isNotEmpty), child: Text(S.t.save)),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return null;
  Category? result;
  guardedSync(context, () {
    result = repo.saveCategory(id: existing?.id, scope: scope, name: name.text, color: SynxColors.toHex(color));
  });
  return result;
}

class ColorChoice extends StatelessWidget {
  const ColorChoice({super.key, required this.value, required this.onChanged});
  final Color value;
  final ValueChanged<Color> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 10,
      runSpacing: 10,
      children: [
        for (final c in SynxColors.choices)
          InkResponse(
            onTap: () => onChanged(c),
            radius: 20,
            child: Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: c,
                shape: BoxShape.circle,
                border: Border.all(color: c.toARGB32() == value.toARGB32() ? context.synx.text : Colors.transparent, width: 2.5),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Tagi
// ---------------------------------------------------------------------

class TagEditor extends StatelessWidget {
  const TagEditor({super.key, required this.selected, required this.onChanged, this.enabled = true});
  final Set<String> selected;
  final ValueChanged<Set<String>> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final tags = repo.tags.where((t) => selected.contains(t.id)).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(S.t.tags, style: context.text.labelMedium?.copyWith(color: context.synx.textMuted)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            for (final t in tags) TagChip(t, onDeleted: enabled ? () => onChanged({...selected}..remove(t.id)) : null),
            if (enabled)
              ActionChip(
                avatar: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Tag'),
                onPressed: () async {
                  final res = await _pickTags(context, selected);
                  if (res != null) onChanged(res);
                },
              ),
            if (!enabled && tags.isEmpty) Text(S.t.none, style: context.text.bodySmall),
          ],
        ),
      ],
    );
  }

  Future<Set<String>?> _pickTags(BuildContext context, Set<String> current) {
    final repo = context.repoRead;
    final sel = {...current};
    final ctrl = TextEditingController();
    return showDialog<Set<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) {
          final all = context.repoRead.tags;
          void addNew() {
            final name = ctrl.text.trim().replaceAll('#', '');
            if (name.isEmpty) return;
            guardedSync(ctx, () {
              final t = repo.saveTag(
                name: name,
                color: SynxColors.choices[all.length % SynxColors.choices.length].let(SynxColors.toHex),
              );
              setS(() {
                sel.add(t.id);
                ctrl.clear();
              });
            });
          }

          return AlertDialog(
            title: Text(S.t.tags),
            content: SizedBox(
              width: 420,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: ctrl,
                    decoration: InputDecoration(
                      hintText: 'Nowy tag…',
                      prefixText: '#',
                      suffixIcon: IconButton(icon: const Icon(Icons.add_rounded), onPressed: addNew),
                    ),
                    onSubmitted: (_) => addNew(),
                  ),
                  const SizedBox(height: 14),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final t in all)
                            FilterChip(
                              label: Text('#${t.name}'),
                              selected: sel.contains(t.id),
                              onSelected: (v) => setS(() => v ? sel.add(t.id) : sel.remove(t.id)),
                            ),
                          if (all.isEmpty) Text('Nie masz jeszcze tagów — wpisz nazwę powyżej.', style: ctx.text.bodySmall),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.t.cancel)),
              FilledButton(onPressed: () => Navigator.pop(ctx, sel), child: const Text('Gotowe')),
            ],
          );
        },
      ),
    );
  }
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
