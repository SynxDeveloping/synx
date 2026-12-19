import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../navigation.dart';
import '../tasks/task_tile.dart';
import 'event_tile.dart';

enum CalView { day, week, month }

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key});

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  CalView _view = CalView.month;
  DateTime _focus = Dates.dayStart(DateTime.now());
  DateTime _selected = Dates.dayStart(DateTime.now());
  bool _searching = false;
  String _query = '';
  Timer? _clock;

  @override
  void initState() {
    super.initState();
    // Odświeżanie linii "teraz" w widoku dnia/tygodnia
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _view != CalView.month) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  int get _weekStartsOn => context.repoRead.settings.weekStartsOn;

  void _shift(int dir) {
    setState(() {
      switch (_view) {
        case CalView.day:
          _focus = Dates.addDays(_focus, dir);
          _selected = _focus;
        case CalView.week:
          _focus = Dates.addDays(_focus, 7 * dir);
          _selected = Dates.addDays(_selected, 7 * dir);
        case CalView.month:
          _focus = Dates.addMonths(DateTime(_focus.year, _focus.month, 1), dir);
          _selected = _focus;
      }
    });
  }

  void _today() => setState(() {
    _focus = Dates.dayStart(DateTime.now());
    _selected = _focus;
  });

  String _title() {
    switch (_view) {
      case CalView.day:
        return Dates.capitalize(Dates.weekdayLong(_focus));
      case CalView.week:
        final s = Dates.weekStart(_focus, startsOn: _weekStartsOn);
        final e = Dates.addDays(s, 6);
        return s.month == e.month
            ? '${s.day}–${e.day} ${Dates.months[s.month - 1]} ${s.year}'
            : '${s.day} ${Dates.monthsShort[s.month - 1]} – ${e.day} ${Dates.monthsShort[e.month - 1]} ${e.year}';
      case CalView.month:
        return Dates.monthYear(_focus);
    }
  }

  void _newEventAt(DateTime start) {
    if (!context.repoRead.canWrite) return;
    openEventEditor(context, start: start);
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final wide = isWide(context);
    final pad = pagePadding(context);

    final viewSelector = SegmentedButton<CalView>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: CalView.day, label: Text(S.t.day)),
        ButtonSegment(value: CalView.week, label: Text(S.t.week)),
        ButtonSegment(value: CalView.month, label: Text(S.t.month)),
      ],
      selected: {_view},
      onSelectionChanged: (s) => setState(() {
        _view = s.first;
        _focus = _selected;
      }),
    );

    final header = Padding(
      padding: EdgeInsets.fromLTRB(pad, wide ? 28 : 12, pad - 4, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _searching ? 'Szukaj wydarzeń' : _title(),
                  style: wide ? context.text.headlineMedium : context.text.headlineSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              IconButton(
                tooltip: S.t.search,
                icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
                onPressed: () => setState(() {
                  _searching = !_searching;
                  _query = '';
                }),
              ),
              if (wide && repo.canWrite) ...[
                const SizedBox(width: 4),
                FilledButton.icon(
                  onPressed: () => openEventEditor(context, start: _selected.copyWith(hour: 9)),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: Text(S.t.newEvent),
                ),
              ],
            ],
          ),
          if (_searching)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: TextField(
                autofocus: true,
                decoration: const InputDecoration(hintText: 'Nazwa, miejsce lub opis…', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (v) => setState(() => _query = v),
              ),
            )
          else ...[
            const SizedBox(height: 10),
            Row(
              children: [
                IconButton(tooltip: 'Poprzedni', icon: const Icon(Icons.chevron_left_rounded), onPressed: () => _shift(-1)),
                IconButton(tooltip: 'Następny', icon: const Icon(Icons.chevron_right_rounded), onPressed: () => _shift(1)),
                TextButton(onPressed: _today, child: Text(S.t.today)),
                const Spacer(),
                if (wide) viewSelector,
              ],
            ),
            if (!wide) ...[const SizedBox(height: 6), SizedBox(width: double.infinity, child: viewSelector)],
          ],
        ],
      ),
    );

    final Widget body;
    if (_searching) {
      body = _SearchResults(query: _query);
    } else {
      final view = switch (_view) {
        CalView.month => _MonthView(
          focus: _focus,
          selected: _selected,
          weekStartsOn: repo.settings.weekStartsOn,
          onSelect: (d) => setState(() => _selected = d),
          onOpenDay: (d) => setState(() {
            _selected = d;
            _focus = d;
            _view = CalView.day;
          }),
        ),
        CalView.week =>
          wide
              ? _WeekGrid(
                  start: Dates.weekStart(_focus, startsOn: repo.settings.weekStartsOn),
                  onTapSlot: _newEventAt,
                )
              : _WeekAgenda(start: Dates.weekStart(_focus, startsOn: repo.settings.weekStartsOn)),
        CalView.day => _DayTimeline(key: ValueKey(_focus), day: _focus, onTapSlot: _newEventAt),
      };
      body = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v.abs() > 300) _shift(v < 0 ? 1 : -1);
        },
        child: view,
      );
    }

    if (_view == CalView.month && !_searching) {
      final agenda = _DayAgenda(day: _selected, repo: repo);
      return Column(
        children: [
          header,
          Expanded(
            child: wide
                ? Padding(
                    padding: EdgeInsets.fromLTRB(pad, 0, pad, 16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: body),
                        const SizedBox(width: 20),
                        SizedBox(
                          width: 360,
                          child: SynxCard(padding: const EdgeInsets.all(12), child: agenda),
                        ),
                      ],
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.only(bottom: 100),
                    children: [
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: pad),
                        child: SizedBox(height: 360, child: body),
                      ),
                      const SizedBox(height: 8),
                      Padding(
                        padding: EdgeInsets.symmetric(horizontal: pad - 8),
                        child: agenda,
                      ),
                    ],
                  ),
          ),
        ],
      );
    }
    return Column(
      children: [
        header,
        Expanded(child: body),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Widok miesiąca
// ---------------------------------------------------------------------

class _MonthView extends StatelessWidget {
  const _MonthView({
    required this.focus,
    required this.selected,
    required this.weekStartsOn,
    required this.onSelect,
    required this.onOpenDay,
  });
  final DateTime focus;
  final DateTime selected;
  final int weekStartsOn;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<DateTime> onOpenDay;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final wide = isWide(context);
    final first = DateTime(focus.year, focus.month, 1);
    final gridStart = Dates.weekStart(first, startsOn: weekStartsOn);
    final days = List.generate(42, (i) => Dates.addDays(gridStart, i));
    final names = List.generate(7, (i) => Dates.weekdaysShort[(weekStartsOn + 6 + i) % 7]);
    final tasksByDay = <DateTime, int>{};
    for (final t in repo.tasks) {
      if (t.isDone || t.dueAt == null) continue;
      for (final d in days) {
        if (t.coversDay(d)) tasksByDay[d] = (tasksByDay[d] ?? 0) + 1;
      }
    }

    return Column(
      children: [
        Row(
          children: [
            for (final n in names)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    n,
                    textAlign: TextAlign.center,
                    style: context.text.labelSmall?.copyWith(color: p.textMuted),
                  ),
                ),
              ),
          ],
        ),
        Expanded(
          child: Column(
            children: [
              for (var w = 0; w < 6; w++)
                Expanded(
                  child: Row(
                    children: [
                      for (var d = 0; d < 7; d++)
                        Expanded(
                          child: _DayCell(
                            day: days[w * 7 + d],
                            inMonth: days[w * 7 + d].month == focus.month,
                            selected: Dates.sameDay(days[w * 7 + d], selected),
                            events: repo.eventsOn(days[w * 7 + d]),
                            taskCount: tasksByDay[days[w * 7 + d]] ?? 0,
                            showLabels: wide,
                            onTap: () => onSelect(days[w * 7 + d]),
                            onDoubleTap: () => onOpenDay(days[w * 7 + d]),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.inMonth,
    required this.selected,
    required this.events,
    required this.taskCount,
    required this.showLabels,
    required this.onTap,
    required this.onDoubleTap,
  });

  final DateTime day;
  final bool inMonth;
  final bool selected;
  final List<CalendarEvent> events;
  final int taskCount;
  final bool showLabels;
  final VoidCallback onTap;
  final VoidCallback onDoubleTap;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final today = Dates.isToday(day);
    return Padding(
      padding: const EdgeInsets.all(2),
      child: Material(
        color: selected ? p.gold.withValues(alpha: 0.12) : (showLabels ? p.card : Colors.transparent),
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          onDoubleTap: onDoubleTap,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: selected ? p.gold : (showLabels ? p.divider : Colors.transparent)),
            ),
            padding: const EdgeInsets.all(4),
            child: Column(
              crossAxisAlignment: showLabels ? CrossAxisAlignment.start : CrossAxisAlignment.center,
              children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: today ? BoxDecoration(color: p.gold, shape: BoxShape.circle) : null,
                  child: Text(
                    '${day.day}',
                    style: context.text.labelMedium?.copyWith(
                      color: today ? SynxColors.background : (inMonth ? p.text : p.textMuted.withValues(alpha: 0.5)),
                      fontWeight: today ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ),
                if (showLabels) ...[
                  for (final e in events.take(3))
                    Container(
                      margin: const EdgeInsets.only(top: 2),
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                      decoration: BoxDecoration(
                        color: eventColor(context, e).withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        e.allDay ? e.title : '${Dates.time(e.startsAt)} ${e.title}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.labelSmall?.copyWith(fontSize: 10.5, color: p.text),
                      ),
                    ),
                  if (events.length > 3)
                    Text('+${events.length - 3}', style: context.text.labelSmall?.copyWith(fontSize: 10, color: p.textMuted)),
                  const Spacer(),
                  if (taskCount > 0)
                    Row(
                      children: [
                        Icon(Icons.check_circle_outline_rounded, size: 11, color: p.textMuted),
                        const SizedBox(width: 2),
                        Text('$taskCount', style: context.text.labelSmall?.copyWith(fontSize: 10, color: p.textMuted)),
                      ],
                    ),
                ] else ...[
                  const SizedBox(height: 3),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final e in events.take(3))
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 1),
                          child: ColorDot(eventColor(context, e), size: 5),
                        ),
                      if (taskCount > 0)
                        Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: ColorDot(p.textMuted, size: 5)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Lista wydarzeń i zadań wybranego dnia.
class _DayAgenda extends StatelessWidget {
  const _DayAgenda({required this.day, required this.repo});
  final DateTime day;
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final events = repo.eventsOn(day);
    final tasks = repo.tasks.where((t) => t.coversDay(day)).toList()..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
    final content = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 0, 4),
        child: Row(
          children: [
            Expanded(child: Text(Dates.capitalize(Dates.weekdayLong(day)), style: context.text.titleSmall)),
            if (repo.canWrite)
              IconButton(
                tooltip: S.t.newEvent,
                icon: const Icon(Icons.add_rounded),
                onPressed: () => openEventEditor(context, start: day.copyWith(hour: 9)),
              ),
          ],
        ),
      ),
      if (events.isEmpty && tasks.isEmpty)
        const EmptyState(
          compact: true,
          icon: Icons.event_available_outlined,
          title: 'Wolny dzień',
          message: 'Brak wydarzeń i terminów.',
        ),
      for (final e in events) EventTile(event: e),
      if (tasks.isNotEmpty) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
          child: Text('Terminy zadań', style: context.text.labelMedium?.copyWith(color: context.synx.textMuted)),
        ),
        for (final t in tasks) TaskTile(task: t, dense: true),
      ],
    ];
    return isWide(context)
        ? ListView(children: content)
        : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: content);
  }
}

// ---------------------------------------------------------------------
// Widok tygodnia
// ---------------------------------------------------------------------

/// Telefon: lista dni tygodnia z wydarzeniami.
class _WeekAgenda extends StatelessWidget {
  const _WeekAgenda({required this.start});
  final DateTime start;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 100),
      children: [
        for (var i = 0; i < 7; i++) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
            child: Row(
              children: [
                Text(
                  Dates.capitalize(Dates.weekdayLong(Dates.addDays(start, i))),
                  style: context.text.titleSmall?.copyWith(
                    color: Dates.isToday(Dates.addDays(start, i)) ? context.synx.gold : null,
                  ),
                ),
                const Spacer(),
                if (repo.canWrite)
                  IconButton(
                    icon: const Icon(Icons.add_rounded, size: 20),
                    tooltip: S.t.newEvent,
                    onPressed: () => openEventEditor(context, start: Dates.addDays(start, i).copyWith(hour: 9)),
                  ),
              ],
            ),
          ),
          ...() {
            final day = Dates.addDays(start, i);
            final ev = repo.eventsOn(day);
            final tasks = repo.tasks.where((t) => !t.isDone && t.coversDay(day)).toList();
            if (ev.isEmpty && tasks.isEmpty) {
              return [
                Padding(
                  padding: const EdgeInsets.only(left: 8, bottom: 4),
                  child: Text('—', style: context.text.bodySmall?.copyWith(color: context.synx.textMuted)),
                ),
              ];
            }
            return [for (final e in ev) EventTile(event: e), for (final t in tasks) TaskTile(task: t, dense: true)];
          }(),
        ],
      ],
    );
  }
}

const _hourHeight = 56.0;

/// Komputer: siatka godzin × 7 dni.
class _WeekGrid extends StatefulWidget {
  const _WeekGrid({required this.start, required this.onTapSlot});
  final DateTime start;
  final ValueChanged<DateTime> onTapSlot;

  @override
  State<_WeekGrid> createState() => _WeekGridState();
}

class _WeekGridState extends State<_WeekGrid> {
  // Kontroler trzymany w stanie — synchronizacja nie resetuje przewinięcia.
  final _scroll = ScrollController(initialScrollOffset: _hourHeight * 7);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.start;
    final onTapSlot = widget.onTapSlot;
    final p = context.synx;
    final repo = context.repo;
    final days = List.generate(7, (i) => Dates.addDays(start, i));
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 12),
      child: Column(
        children: [
          Row(
            children: [
              const SizedBox(width: 56),
              for (final d in days)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Column(
                      children: [
                        Text(Dates.weekdaysShort[d.weekday - 1], style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                        const SizedBox(height: 2),
                        Container(
                          width: 30,
                          height: 30,
                          alignment: Alignment.center,
                          decoration: Dates.isToday(d) ? BoxDecoration(color: p.gold, shape: BoxShape.circle) : null,
                          child: Text(
                            '${d.day}',
                            style: context.text.labelLarge?.copyWith(color: Dates.isToday(d) ? SynxColors.background : p.text),
                          ),
                        ),
                        for (final e in repo.eventsOn(d).where((e) => e.allDay).take(2))
                          Container(
                            margin: const EdgeInsets.only(top: 3, left: 2, right: 2),
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                            width: double.infinity,
                            decoration: BoxDecoration(
                              color: eventColor(context, e).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: InkWell(
                              onTap: () => openEventEditor(context, event: e),
                              child: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.labelSmall),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          Divider(color: p.divider),
          Expanded(
            child: SingleChildScrollView(
              controller: _scroll,
              child: SizedBox(
                height: _hourHeight * 24,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _HourLabels(),
                    for (final d in days)
                      Expanded(
                        child: _DayColumn(day: d, onTapSlot: onTapSlot),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HourLabels extends StatelessWidget {
  const _HourLabels();

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 56,
      child: Stack(
        children: [
          for (var h = 1; h < 24; h++)
            Positioned(
              top: h * _hourHeight - 8,
              right: 8,
              child: Text('${Dates.two(h)}:00', style: context.text.labelSmall?.copyWith(color: context.synx.textMuted)),
            ),
        ],
      ),
    );
  }
}

/// Kolumna jednego dnia z wydarzeniami ułożonymi wg godzin (nakładające się obok siebie).
class _DayColumn extends StatelessWidget {
  const _DayColumn({required this.day, required this.onTapSlot});
  final DateTime day;
  final ValueChanged<DateTime> onTapSlot;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final repo = context.repo;
    final dayStart = Dates.dayStart(day);
    final dayEnd = Dates.dayEnd(day);
    // Bloki: wydarzenia z godziną + zadania „od–do” w obrębie jednego dnia
    final blocks = <_Block>[
      for (final e in repo.eventsOn(day).where((e) => !e.allDay))
        _Block(
          id: 'e:${e.id}',
          start: e.startsAt,
          end: e.endsAt,
          title: e.title,
          color: eventColor(context, e),
          onTap: () => openEventEditor(context, event: e),
        ),
      for (final t in repo.tasks.where((t) => t.hasTimeBlock && Dates.sameDay(t.startAt!, day)))
        _Block(
          id: 't:${t.id}',
          start: t.startAt!,
          end: t.dueAt!,
          title: t.title,
          color: t.isDone ? p.textMuted : p.gold,
          onTap: () => openTaskEditor(context, task: t),
          task: true,
          done: t.isDone,
        ),
    ]..sort((a, b) => a.start.compareTo(b.start));

    // Układ kolumn dla nakładających się bloków
    final columnOf = <String, int>{};
    final clusterWidth = <String, int>{};
    var cluster = <_Block>[];
    var clusterEnd = DateTime(0);
    void closeCluster() {
      final colEnds = <DateTime>[];
      for (final e in cluster) {
        var placed = false;
        for (var c = 0; c < colEnds.length; c++) {
          if (!e.start.isBefore(colEnds[c])) {
            columnOf[e.id] = c;
            colEnds[c] = e.end;
            placed = true;
            break;
          }
        }
        if (!placed) {
          columnOf[e.id] = colEnds.length;
          colEnds.add(e.end);
        }
      }
      for (final e in cluster) {
        clusterWidth[e.id] = colEnds.length;
      }
      cluster = [];
    }

    for (final e in blocks) {
      if (cluster.isNotEmpty && !e.start.isBefore(clusterEnd)) closeCluster();
      cluster.add(e);
      if (e.end.isAfter(clusterEnd)) clusterEnd = e.end;
    }
    if (cluster.isNotEmpty) closeCluster();

    final now = DateTime.now();
    return LayoutBuilder(
      builder: (context, c) {
        final w = c.maxWidth;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            final minutes = (d.localPosition.dy / _hourHeight * 60).floor();
            final rounded = (minutes ~/ 30) * 30;
            onTapSlot(dayStart.add(Duration(minutes: rounded)));
          },
          child: Stack(
            children: [
              for (var h = 0; h < 24; h++)
                Positioned(
                  top: h * _hourHeight,
                  left: 0,
                  right: 0,
                  child: Divider(height: 1, color: p.divider.withValues(alpha: 0.6)),
                ),
              Positioned(top: 0, bottom: 0, left: 0, child: VerticalDivider(width: 1, color: p.divider)),
              for (final e in blocks)
                () {
                  final s = e.start.isBefore(dayStart) ? dayStart : e.start;
                  final en = e.end.isAfter(dayEnd) ? dayEnd : e.end;
                  final top = s.difference(dayStart).inMinutes / 60 * _hourHeight;
                  final height = (en.difference(s).inMinutes / 60 * _hourHeight).clamp(22.0, _hourHeight * 24);
                  final cols = clusterWidth[e.id] ?? 1;
                  final col = columnOf[e.id] ?? 0;
                  final color = e.color;
                  final label = height > 36 ? '${e.title}\n${Dates.time(e.start)}–${Dates.time(e.end)}' : e.title;
                  return Positioned(
                    top: top + 1,
                    height: height - 2,
                    left: 3 + (w - 6) / cols * col,
                    width: (w - 6) / cols - 2,
                    child: Material(
                      color: color.withValues(alpha: e.task ? 0.12 : 0.18),
                      borderRadius: BorderRadius.circular(6),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(6),
                        onTap: e.onTap,
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(6),
                            border: e.task
                                ? Border.all(color: color.withValues(alpha: 0.7), width: 1.2)
                                : Border(left: BorderSide(color: color, width: 3)),
                          ),
                          padding: const EdgeInsets.fromLTRB(6, 3, 4, 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (e.task)
                                Padding(
                                  padding: const EdgeInsets.only(right: 4, top: 1),
                                  child: Icon(
                                    e.done ? Icons.check_circle_rounded : Icons.task_alt_rounded,
                                    size: 12,
                                    color: color,
                                  ),
                                ),
                              Expanded(
                                child: Text(
                                  label,
                                  style: context.text.labelSmall?.copyWith(
                                    color: p.text,
                                    decoration: e.done ? TextDecoration.lineThrough : null,
                                  ),
                                  overflow: TextOverflow.fade,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }(),
              if (Dates.sameDay(now, day))
                Positioned(
                  top: now.difference(dayStart).inMinutes / 60 * _hourHeight,
                  left: 0,
                  right: 0,
                  child: Row(
                    children: [
                      const ColorDot(SynxColors.danger, size: 8),
                      Expanded(child: Container(height: 1.5, color: SynxColors.danger)),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------
// Widok dnia
// ---------------------------------------------------------------------

class _DayTimeline extends StatefulWidget {
  const _DayTimeline({super.key, required this.day, required this.onTapSlot});
  final DateTime day;
  final ValueChanged<DateTime> onTapSlot;

  @override
  State<_DayTimeline> createState() => _DayTimelineState();
}

class _DayTimelineState extends State<_DayTimeline> {
  ScrollController? _scroll;

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final day = widget.day;
    final onTapSlot = widget.onTapSlot;
    final repo = context.repo;
    final pad = pagePadding(context);
    final allDay = repo.eventsOn(day).where((e) => e.allDay).toList();
    // Zadania z godzinami w obrębie dnia są na osi czasu jako bloki
    final tasks = repo.tasks.where((t) => t.coversDay(day) && !t.hasTimeBlock).toList();
    final initial = DateTime.now().hour >= 2 && Dates.isToday(day) ? (DateTime.now().hour - 1) * _hourHeight : _hourHeight * 7;
    return ContentWidth(
      max: 900,
      child: CustomScrollView(
        controller: _scroll ??= ScrollController(initialScrollOffset: allDay.isEmpty && tasks.isEmpty ? initial : 0),
        slivers: [
          if (allDay.isNotEmpty || tasks.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: pad - 8),
              sliver: SliverList.list(
                children: [
                  for (final e in allDay) EventTile(event: e),
                  for (final t in tasks) TaskTile(task: t, dense: true),
                  const Divider(height: 20),
                ],
              ),
            ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pad, 0, pad, 100),
            sliver: SliverToBoxAdapter(
              child: SizedBox(
                height: _hourHeight * 24,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const _HourLabels(),
                    Expanded(
                      child: _DayColumn(day: day, onTapSlot: onTapSlot),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Wyszukiwanie wydarzeń
// ---------------------------------------------------------------------

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.query});
  final String query;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final q = query.trim().toLowerCase();
    if (q.length < 2) {
      return const EmptyState(icon: Icons.manage_search_rounded, title: 'Wpisz co najmniej 2 znaki');
    }
    final results =
        repo.events
            .where(
              (e) =>
                  e.title.toLowerCase().contains(q) ||
                  (e.location?.toLowerCase().contains(q) ?? false) ||
                  (e.description?.toLowerCase().contains(q) ?? false),
            )
            .toList()
          ..sort((a, b) => b.startsAt.compareTo(a.startsAt));
    if (results.isEmpty) return const EmptyState(icon: Icons.search_off_rounded, title: 'Nic nie znaleziono');
    return ContentWidth(
      child: ListView(
        padding: EdgeInsets.fromLTRB(pagePadding(context) - 8, 0, pagePadding(context) - 8, 100),
        children: [for (final e in results) EventTile(event: e, showDate: true)],
      ),
    );
  }
}

/// Element na osi godzin: wydarzenie albo zadanie od–do.
class _Block {
  const _Block({
    required this.id,
    required this.start,
    required this.end,
    required this.title,
    required this.color,
    required this.onTap,
    this.task = false,
    this.done = false,
  });
  final String id;
  final DateTime start;
  final DateTime end;
  final String title;
  final Color color;
  final VoidCallback onTap;
  final bool task;
  final bool done;
}
