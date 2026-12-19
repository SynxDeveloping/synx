import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';
import '../../shared/widgets/premium.dart';

/// Ewidencja godzin: miesiąc, dni, suma. Właściciel / administrator widzi cały zespół.
class TimesheetPage extends StatefulWidget {
  const TimesheetPage({super.key});

  @override
  State<TimesheetPage> createState() => _TimesheetPageState();
}

const _everyone = '*';

class _TimesheetPageState extends State<TimesheetPage> {
  late DateTime _month;
  String? _person; // null = ja, '*' = wszyscy, inaczej id osoby

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
  }

  Future<void> _pickPerson(Repository repo) async {
    final v = await pickOne<String>(
      context,
      title: 'Czyje godziny pokazać?',
      selected: _person ?? repo.userId,
      options: [
        const PickOption(_everyone, 'Cały zespół', leading: Icon(Icons.groups_outlined)),
        for (final m in repo.members)
          PickOption(
            m.userId,
            m.userId == repo.userId ? '${m.name} (Ty)' : m.name,
            leading: Avatar(m.name, size: 30),
            subtitle: m.jobTitle,
          ),
      ],
    );
    if (v != null) setState(() => _person = v == repo.userId ? null : v);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final now = DateTime.now();
    final from = _month;
    final to = DateTime(_month.year, _month.month + 1);
    final who = _person == _everyone ? null : (_person ?? repo.userId);
    final entries = repo.timeEntriesFor(userId: who, from: from, to: to);

    // Suma w miesiącu (wpisy przez północ dzielone na dni)
    Duration inMonth(TimeEntry e) {
      var sum = Duration.zero;
      for (
        var d = Dates.dayStart(e.startedAt.isBefore(from) ? from : e.startedAt);
        d.isBefore(to) && !d.isAfter(e.endedAt ?? now);
        d = Dates.addDays(d, 1)
      ) {
        sum += e.durationOn(d, now);
      }
      return sum;
    }

    final total = entries.fold(Duration.zero, (s, e) => s + inMonth(e));
    final byDay = <DateTime, List<TimeEntry>>{};
    for (final e in entries) {
      byDay.putIfAbsent(Dates.dayStart(e.startedAt), () => []).add(e);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    final perPerson = <String, Duration>{};
    if (_person == _everyone) {
      for (final e in entries) {
        perPerson[e.userId] = (perPerson[e.userId] ?? Duration.zero) + inMonth(e);
      }
    }
    final personLabel = _person == _everyone ? 'Cały zespół' : (_person == null ? 'Moje godziny' : repo.memberName(_person));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Czas pracy'),
        actions: [
          if (repo.canManage)
            TextButton.icon(
              onPressed: () => _pickPerson(repo),
              icon: const Icon(Icons.person_search_outlined),
              label: Text(personLabel),
            ),
        ],
      ),
      floatingActionButton: repo.canManage
          ? FloatingActionButton.extended(
              onPressed: () => showTimeEntryEditor(context, forUserId: _person == _everyone ? null : _person),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Dodaj ręcznie'),
            )
          : null,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 120),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Poprzedni miesiąc',
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                icon: const Icon(Icons.chevron_left_rounded),
              ),
              Expanded(
                child: Text(Dates.monthYear(_month), textAlign: TextAlign.center, style: context.text.titleMedium),
              ),
              IconButton(
                tooltip: 'Następny miesiąc',
                onPressed: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                icon: const Icon(Icons.chevron_right_rounded),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SynxCard(
            child: Row(
              children: [
                const GlowIcon(Icons.schedule_rounded, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Razem w miesiącu', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
                      Text(formatDuration(total), style: context.text.headlineSmall?.copyWith(color: p.gold)),
                      Text(
                        '${days.length} ${days.length == 1 ? 'dzień' : 'dni'} pracy · $personLabel',
                        style: context.text.bodySmall?.copyWith(color: p.textMuted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (perPerson.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Według osób', style: context.text.titleSmall),
            const SizedBox(height: 6),
            for (final e in (perPerson.entries.toList()..sort((a, b) => b.value.compareTo(a.value))))
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(repo.memberName(e.key), size: 34),
                title: Text(repo.memberName(e.key).isEmpty ? 'Użytkownik' : repo.memberName(e.key)),
                trailing: Text(formatDuration(e.value), style: context.text.titleSmall?.copyWith(color: p.gold)),
                onTap: () => setState(() => _person = e.key == repo.userId ? null : e.key),
              ),
          ],
          const SizedBox(height: 16),
          if (days.isEmpty)
            const EmptyState(
              icon: Icons.timer_off_outlined,
              title: 'Brak godzin w tym miesiącu',
              message: 'Godziny liczą się po kliknięciu „Zaczynam” na ekranie głównym.',
              compact: true,
            ),
          for (final day in days) ...[
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 6),
              child: Row(
                children: [
                  Expanded(child: Text(Dates.weekdayLong(day), style: context.text.titleSmall)),
                  Text(
                    formatDuration(byDay[day]!.fold(Duration.zero, (s, e) => s + e.durationOn(day, now))),
                    style: context.text.labelLarge?.copyWith(color: p.gold),
                  ),
                ],
              ),
            ),
            for (final e in byDay[day]!) _EntryTile(entry: e, showPerson: _person == _everyone),
          ],
        ],
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.showPerson});
  final TimeEntry entry;
  final bool showPerson;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final task = entry.taskId == null ? null : repo.task(entry.taskId!);
    final range =
        '${Dates.time(entry.startedAt)} – ${entry.endedAt == null ? 'trwa' : Dates.time(entry.endedAt!)}'
        '${entry.endedAt != null && !Dates.sameDay(entry.startedAt, entry.endedAt!) ? ' (następnego dnia)' : ''}';
    return Card(
      margin: const EdgeInsets.only(bottom: 6),
      child: ListTile(
        leading: Icon(entry.isRunning ? Icons.timelapse_rounded : Icons.check_circle_outline_rounded, color: p.gold),
        title: Text(range),
        subtitle: Text(
          [
            if (showPerson) repo.memberName(entry.userId),
            if (task != null) task.title,
            if (entry.note != null) entry.note!,
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(formatDuration(entry.duration()), style: context.text.labelLarge),
        onTap: repo.canEditTime(entry) && !entry.isRunning ? () => showTimeEntryEditor(context, entry: entry) : null,
      ),
    );
  }
}

/// Dodanie lub poprawka wpisu czasu pracy.
Future<void> showTimeEntryEditor(BuildContext context, {TimeEntry? entry, String? forUserId}) async {
  final repo = context.repoRead;
  var person = entry?.userId ?? forUserId ?? repo.userId;
  final now = DateTime.now();
  var day = Dates.dayStart(entry?.startedAt ?? now);
  var start = TimeOfDay.fromDateTime(entry?.startedAt ?? DateTime(now.year, now.month, now.day, 8));
  var end = TimeOfDay.fromDateTime(entry?.endedAt ?? DateTime(now.year, now.month, now.day, 16));
  String? taskId = entry?.taskId;
  final note = TextEditingController(text: entry?.note ?? '');

  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final task = taskId == null ? null : repo.task(taskId!);
        final s = DateTime(day.year, day.month, day.day, start.hour, start.minute);
        var e = DateTime(day.year, day.month, day.day, end.hour, end.minute);
        if (!e.isAfter(s)) e = e.add(const Duration(days: 1)); // praca przez północ
        return AlertDialog(
          title: Text(entry == null ? 'Dodaj godziny' : 'Popraw godziny'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PickerField(
                    label: 'Pracownik',
                    icon: Icons.person_outline_rounded,
                    value: repo.memberName(person),
                    onTap: entry != null
                        ? () {}
                        : () async {
                            final id = await pickMember(ctx, person);
                            if (id != null && id.isNotEmpty) setS(() => person = id);
                          },
                  ),
                  const SizedBox(height: 12),
                  PickerField(
                    label: 'Dzień',
                    icon: Icons.calendar_today_outlined,
                    value: Dates.weekdayLong(day),
                    onTap: () async {
                      final d = await pickDate(ctx, initial: day);
                      if (d != null) setS(() => day = Dates.dayStart(d));
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: PickerField(
                          label: 'Od',
                          icon: Icons.login_rounded,
                          value: start.format(ctx),
                          onTap: () async {
                            final t = await pickTime(ctx, initial: start);
                            if (t != null) setS(() => start = t);
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: PickerField(
                          label: 'Do',
                          icon: Icons.logout_rounded,
                          value: end.format(ctx),
                          onTap: () async {
                            final t = await pickTime(ctx, initial: end);
                            if (t != null) setS(() => end = t);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'Razem: ${formatDuration(e.difference(s))}${Dates.sameDay(s, e) ? '' : ' (do następnego dnia)'}',
                      style: ctx.text.bodySmall?.copyWith(color: ctx.synx.gold),
                    ),
                  ),
                  const SizedBox(height: 12),
                  PickerField(
                    label: 'Zadanie (opcjonalnie)',
                    icon: Icons.task_alt_rounded,
                    value: task?.title,
                    onClear: () => setS(() => taskId = null),
                    onTap: () async {
                      final id = await pickOne<String>(
                        ctx,
                        title: 'Przy jakim zadaniu?',
                        selected: taskId ?? '',
                        options: [
                          const PickOption('', 'Bez zadania', leading: Icon(Icons.remove_circle_outline)),
                          for (final t in repo.tasks.where((t) => !t.isDone || t.id == taskId))
                            PickOption(t.id, t.title, leading: const Icon(Icons.task_alt_rounded)),
                        ],
                      );
                      if (id != null) setS(() => taskId = id.isEmpty ? null : id);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: note,
                    maxLength: 500,
                    decoration: const InputDecoration(labelText: 'Notatka (opcjonalnie)', counterText: ''),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (entry != null)
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: const Text('Usuń', style: TextStyle(color: SynxColors.danger)),
              ),
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Anuluj')),
            FilledButton(onPressed: () => Navigator.pop(ctx, 'save'), child: const Text('Zapisz')),
          ],
        );
      },
    ),
  );
  if (!context.mounted || result == null) return;
  if (result == 'delete') {
    if (await confirmDialog(context, title: 'Usunąć ten wpis?') && context.mounted) {
      guardedSync(context, () => repo.deleteTimeEntry(entry!));
    }
    return;
  }
  final s = DateTime(day.year, day.month, day.day, start.hour, start.minute);
  var e = DateTime(day.year, day.month, day.day, end.hour, end.minute);
  if (!e.isAfter(s)) e = e.add(const Duration(days: 1));
  if (guardedSync(
    context,
    () => repo.saveTimeEntry(id: entry?.id, forUserId: person, start: s, end: e, taskId: taskId, note: note.text),
  )) {
    showSnack(context, 'Zapisano ${formatDuration(e.difference(s))}');
  }
}
