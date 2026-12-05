import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import '../navigation.dart';
import 'task_tile.dart';

enum TaskTab { today, overdue, upcoming, all, done }

enum TaskSort { due, priority, created, title }

/// Filtry listy zadań.
class TaskFilter {
  Set<Priority> priorities = {};
  String? categoryId;
  String? projectId;
  String? assigneeId; // 'none' = bez osoby
  String? tagId;
  String query = '';

  bool get isActive => priorities.isNotEmpty || categoryId != null || projectId != null || assigneeId != null || tagId != null;
  int get count => (priorities.isNotEmpty ? 1 : 0) + [categoryId, projectId, assigneeId, tagId].where((e) => e != null).length;

  void clear() {
    priorities = {};
    categoryId = projectId = assigneeId = tagId = null;
  }

  bool matches(Task t, Repository repo) {
    if (priorities.isNotEmpty && !priorities.contains(t.priority)) return false;
    if (categoryId != null && t.categoryId != categoryId) return false;
    if (projectId != null && t.projectId != projectId) return false;
    if (assigneeId == 'none' && t.assigneeId != null) return false;
    if (assigneeId != null && assigneeId != 'none' && t.assigneeId != assigneeId) return false;
    if (tagId != null && !repo.taskTagIds(t.id).contains(tagId)) return false;
    if (query.trim().isNotEmpty) {
      final q = query.trim().toLowerCase();
      if (!t.title.toLowerCase().contains(q) && !(t.description?.toLowerCase().contains(q) ?? false)) return false;
    }
    return true;
  }
}

class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  TaskTab _tab = TaskTab.today;
  TaskSort _sort = TaskSort.due;
  bool _kanban = false;
  bool _searching = false;
  final _filter = TaskFilter();
  final _quick = TextEditingController();
  final _search = TextEditingController();

  @override
  void dispose() {
    _quick.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Task> _forTab(Repository repo, TaskTab tab) {
    final now = DateTime.now();
    final start = Dates.dayStart(now), end = Dates.dayEnd(now);
    final list = repo.tasks.where((t) => _filter.matches(t, repo));
    return switch (tab) {
      TaskTab.today => list.where((t) => !t.isDone && t.dueAt != null && !t.dueAt!.isBefore(start) && t.dueAt!.isBefore(end)),
      TaskTab.overdue => list.where((t) => !t.isDone && t.dueAt != null && t.dueAt!.isBefore(start)),
      TaskTab.upcoming => list.where((t) => !t.isDone && (t.dueAt == null || !t.dueAt!.isBefore(end))),
      TaskTab.all => list.where((t) => !t.isDone),
      TaskTab.done => list.where((t) => t.isDone),
    }.toList();
  }

  List<Task> _sorted(List<Task> list) {
    int cmpDue(Task a, Task b) {
      if (a.dueAt == null && b.dueAt == null) return 0;
      if (a.dueAt == null) return 1;
      if (b.dueAt == null) return -1;
      return a.dueAt!.compareTo(b.dueAt!);
    }

    list.sort((a, b) {
      switch (_sort) {
        case TaskSort.due:
          final c = cmpDue(a, b);
          return c != 0 ? c : b.priority.weight.compareTo(a.priority.weight);
        case TaskSort.priority:
          final c = b.priority.weight.compareTo(a.priority.weight);
          return c != 0 ? c : cmpDue(a, b);
        case TaskSort.created:
          return (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000));
        case TaskSort.title:
          return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      }
    });
    if (_tab == TaskTab.done) {
      list.sort((a, b) => (b.completedAt ?? DateTime(2000)).compareTo(a.completedAt ?? DateTime(2000)));
    }
    return list;
  }

  void _quickAdd(Repository repo) {
    final title = _quick.text.trim();
    if (title.isEmpty) return;
    final due = switch (_tab) {
      TaskTab.today || TaskTab.overdue => DateTime.now().copyWith(hour: 17, minute: 0, second: 0, millisecond: 0, microsecond: 0),
      _ => null,
    };
    if (guardedSync(context, () {
      repo.newTask(
        title: title,
        dueAt: due,
        projectId: _filter.projectId,
        categoryId: _filter.categoryId,
        priority: _filter.priorities.length == 1 ? _filter.priorities.first : Priority.medium,
      );
    })) {
      _quick.clear();
      showSnack(context, 'Dodano zadanie „$title”');
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final counts = {for (final t in TaskTab.values) t: _forTab(repo, t).length};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ContentWidth(
          max: _kanban ? 1600 : 1200,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageTitle(
                title: S.t.navTasks,
                subtitle:
                    '${repo.openTasks.length} ${plural(repo.openTasks.length, 'otwarte zadanie', 'otwarte zadania', 'otwartych zadań')}',
                actions: [
                  IconButton(
                    tooltip: S.t.search,
                    icon: Icon(_searching ? Icons.search_off_rounded : Icons.search_rounded),
                    onPressed: () => setState(() {
                      _searching = !_searching;
                      if (!_searching) {
                        _search.clear();
                        _filter.query = '';
                      }
                    }),
                  ),
                  IconButton(
                    tooltip: 'Filtry',
                    onPressed: () => _openFilters(context, repo),
                    icon: Badge(
                      isLabelVisible: _filter.isActive,
                      label: Text('${_filter.count}'),
                      backgroundColor: p.gold,
                      textColor: SynxColors.background,
                      child: const Icon(Icons.tune_rounded),
                    ),
                  ),
                  PopupMenuButton<TaskSort>(
                    tooltip: 'Sortowanie',
                    icon: const Icon(Icons.sort_rounded),
                    initialValue: _sort,
                    onSelected: (s) => setState(() => _sort = s),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: TaskSort.due, child: Text('Według terminu')),
                      PopupMenuItem(value: TaskSort.priority, child: Text('Według priorytetu')),
                      PopupMenuItem(value: TaskSort.created, child: Text('Najnowsze')),
                      PopupMenuItem(value: TaskSort.title, child: Text('Alfabetycznie')),
                    ],
                  ),
                  const SizedBox(width: 4),
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: false, icon: const Icon(Icons.view_list_rounded, size: 18), tooltip: S.t.list),
                      ButtonSegment(value: true, icon: const Icon(Icons.view_kanban_outlined, size: 18), tooltip: S.t.kanban),
                    ],
                    selected: {_kanban},
                    onSelectionChanged: (s) => setState(() => _kanban = s.first),
                  ),
                ],
              ),
              if (_searching)
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 12),
                  child: TextField(
                    controller: _search,
                    autofocus: true,
                    decoration: const InputDecoration(hintText: 'Szukaj w zadaniach…', prefixIcon: Icon(Icons.search_rounded)),
                    onChanged: (v) => setState(() => _filter.query = v),
                  ),
                ),
              const ReadOnlyNotice(),
              if (repo.canWrite)
                Padding(
                  padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 12),
                  child: TextField(
                    controller: _quick,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _quickAdd(repo),
                    decoration: InputDecoration(
                      hintText: 'Szybko dodaj zadanie i naciśnij Enter…',
                      prefixIcon: Icon(Icons.add_rounded, color: p.gold),
                      suffixIcon: IconButton(
                        tooltip: 'Więcej opcji',
                        icon: const Icon(Icons.open_in_full_rounded, size: 18),
                        onPressed: () => openTaskEditor(context, projectId: _filter.projectId),
                      ),
                    ),
                  ),
                ),
              if (_filter.isActive) _ActiveFilters(filter: _filter, onChanged: () => setState(() {})),
              if (!_kanban)
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.symmetric(horizontal: pagePadding(context)),
                    children: [
                      for (final t in TaskTab.values)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            selected: _tab == t,
                            onSelected: (_) => setState(() => _tab = t),
                            label: Text('${_tabLabel(t)}  ${counts[t]}'),
                            labelStyle: context.text.labelMedium?.copyWith(
                              color: _tab == t
                                  ? p.gold
                                  : (t == TaskTab.overdue && counts[t]! > 0 ? SynxColors.danger : p.textMuted),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _kanban
              ? _KanbanBoard(tasks: _sorted(repo.tasks.where((t) => _filter.matches(t, repo)).toList()))
              : ContentWidth(child: _buildList(context, repo)),
        ),
      ],
    );
  }

  String _tabLabel(TaskTab t) => switch (t) {
    TaskTab.today => S.t.today,
    TaskTab.overdue => S.t.overdue,
    TaskTab.upcoming => S.t.upcoming,
    TaskTab.all => S.t.all,
    TaskTab.done => S.t.completed,
  };

  Widget _buildList(BuildContext context, Repository repo) {
    final list = _sorted(_forTab(repo, _tab));
    if (list.isEmpty) {
      final (icon, title, msg) = switch (_tab) {
        TaskTab.today => (Icons.wb_sunny_outlined, 'Nic na dziś', 'Dodaj zadanie z dzisiejszym terminem.'),
        TaskTab.overdue => (Icons.verified_outlined, 'Brak zaległości', 'Świetnie — wszystko na czas.'),
        TaskTab.upcoming => (Icons.event_note_outlined, 'Brak nadchodzących zadań', null),
        TaskTab.all => (Icons.checklist_rounded, 'Brak otwartych zadań', 'Dodaj pierwsze zadanie.'),
        TaskTab.done => (Icons.task_alt_rounded, 'Brak zakończonych zadań', null),
      };
      return ListView(
        children: [
          EmptyState(
            icon: icon,
            title: _filter.isActive || _filter.query.isNotEmpty ? 'Brak zadań dla wybranych filtrów' : title,
            message: _filter.isActive ? null : msg,
            actionLabel: repo.canWrite && _tab != TaskTab.done && _tab != TaskTab.overdue ? S.t.newTask : null,
            onAction: () => openTaskEditor(context),
          ),
        ],
      );
    }

    // Grupowanie po dniach dla zakładek z terminami
    final grouped = _tab == TaskTab.upcoming || _tab == TaskTab.all;
    final children = <Widget>[];
    String? lastGroup;
    for (final t in list) {
      if (grouped && _sort == TaskSort.due) {
        final g = t.dueAt == null ? 'Bez terminu' : Dates.capitalize(Dates.relative(t.dueAt!, withTime: false));
        if (g != lastGroup) {
          children.add(
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 14, 8, 4),
              child: Text(g, style: context.text.labelMedium?.copyWith(color: context.synx.gold)),
            ),
          );
          lastGroup = g;
        }
      }
      children.add(_SwipeableTask(task: t));
    }
    return ListView(padding: EdgeInsets.fromLTRB(pagePadding(context), 4, pagePadding(context), 110), children: children);
  }

  Future<void> _openFilters(BuildContext context, Repository repo) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _FilterSheet(filter: _filter, repo: repo),
    );
    if (mounted) setState(() {});
  }
}

/// Zadanie z gestami: w prawo = wykonane, w lewo = usuń (z cofnięciem).
class _SwipeableTask extends StatelessWidget {
  const _SwipeableTask({required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final repo = context.repoRead;
    final card = Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: PremiumSurface(
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: TaskTile(task: task),
      ),
    );
    if (!context.repo.canWrite) return card;
    return Dismissible(
      key: ValueKey('task-${task.id}-${task.status.db}'),
      background: _swipeBg(
        context,
        Alignment.centerLeft,
        task.isDone ? Icons.undo_rounded : Icons.check_rounded,
        task.isDone ? 'Przywróć' : 'Wykonane',
        SynxColors.success,
      ),
      secondaryBackground: _swipeBg(context, Alignment.centerRight, Icons.delete_outline_rounded, S.t.delete, SynxColors.danger),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          guardedSync(context, () => repo.toggleTaskDone(task));
          return false;
        }
        return true;
      },
      onDismissed: (_) {
        if (guardedSync(context, () => repo.deleteTask(task))) {
          showSnack(context, 'Usunięto „${task.title}”', actionLabel: S.t.undo, onAction: () => repo.restoreTask(task));
        }
      },
      child: card,
    );
  }

  Widget _swipeBg(BuildContext context, Alignment align, IconData icon, String label, Color color) {
    return Container(
      alignment: align,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(SynxTheme.radiusSmall)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 8),
          Text(label, style: context.text.labelLarge?.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.filter, required this.onChanged});
  final TaskFilter filter;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final chips = <Widget>[
      for (final pr in filter.priorities)
        InputChip(
          label: Text(S.t.priorityLabel(pr)),
          onDeleted: () {
            filter.priorities.remove(pr);
            onChanged();
          },
        ),
      if (filter.projectId != null)
        InputChip(
          avatar: const Icon(Icons.folder_outlined, size: 16),
          label: Text(repo.project(filter.projectId)?.name ?? 'Projekt'),
          onDeleted: () {
            filter.projectId = null;
            onChanged();
          },
        ),
      if (filter.categoryId != null)
        InputChip(
          label: Text(repo.category(filter.categoryId)?.name ?? 'Kategoria'),
          onDeleted: () {
            filter.categoryId = null;
            onChanged();
          },
        ),
      if (filter.assigneeId != null)
        InputChip(
          avatar: const Icon(Icons.person_outline_rounded, size: 16),
          label: Text(filter.assigneeId == 'none' ? 'Bez osoby' : repo.memberName(filter.assigneeId)),
          onDeleted: () {
            filter.assigneeId = null;
            onChanged();
          },
        ),
      if (filter.tagId != null)
        InputChip(
          label: Text('#${repo.tag(filter.tagId!)?.name ?? ''}'),
          onDeleted: () {
            filter.tagId = null;
            onChanged();
          },
        ),
      TextButton(
        onPressed: () {
          filter.clear();
          onChanged();
        },
        child: const Text('Wyczyść'),
      ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 8),
      child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: chips),
    );
  }
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.repo});
  final TaskFilter filter;
  final Repository repo;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  @override
  Widget build(BuildContext context) {
    final f = widget.filter;
    final repo = widget.repo;
    Widget section(String title, List<Widget> chips) => Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.text.labelLarge?.copyWith(color: context.synx.textMuted)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: chips),
        ],
      ),
    );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.8),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text('Filtry', style: context.text.titleLarge)),
                  TextButton(onPressed: () => setState(f.clear), child: const Text('Wyczyść')),
                ],
              ),
              const SizedBox(height: 12),
              section(S.t.priority, [
                for (final pr in Priority.values)
                  FilterChip(
                    label: Text(S.t.priorityLabel(pr)),
                    avatar: ColorDot(priorityColor(pr), size: 8),
                    selected: f.priorities.contains(pr),
                    onSelected: (v) => setState(() => v ? f.priorities.add(pr) : f.priorities.remove(pr)),
                  ),
              ]),
              section(S.t.assignee, [
                ChoiceChip(
                  label: const Text('Moje'),
                  selected: f.assigneeId == repo.userId,
                  onSelected: (v) => setState(() => f.assigneeId = v ? repo.userId : null),
                ),
                ChoiceChip(
                  label: const Text('Bez osoby'),
                  selected: f.assigneeId == 'none',
                  onSelected: (v) => setState(() => f.assigneeId = v ? 'none' : null),
                ),
                for (final m in repo.members.where((m) => m.userId != repo.userId))
                  ChoiceChip(
                    label: Text(m.name),
                    selected: f.assigneeId == m.userId,
                    onSelected: (v) => setState(() => f.assigneeId = v ? m.userId : null),
                  ),
              ]),
              if (repo.projects.isNotEmpty)
                section(S.t.project, [
                  for (final pr in repo.projects.where((p) => p.status.isOpen))
                    ChoiceChip(
                      label: Text(pr.name),
                      selected: f.projectId == pr.id,
                      onSelected: (v) => setState(() => f.projectId = v ? pr.id : null),
                    ),
                ]),
              if (repo.categories(CategoryScope.task).isNotEmpty)
                section(S.t.category, [
                  for (final c in repo.categories(CategoryScope.task))
                    ChoiceChip(
                      avatar: ColorDot(SynxColors.fromHex(c.color), size: 8),
                      label: Text(c.name),
                      selected: f.categoryId == c.id,
                      onSelected: (v) => setState(() => f.categoryId = v ? c.id : null),
                    ),
                ]),
              if (repo.tags.isNotEmpty)
                section(S.t.tags, [
                  for (final t in repo.tags)
                    ChoiceChip(
                      label: Text('#${t.name}'),
                      selected: f.tagId == t.id,
                      onSelected: (v) => setState(() => f.tagId = v ? t.id : null),
                    ),
                ]),
              FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Pokaż zadania')),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Kanban
// ---------------------------------------------------------------------

class _KanbanBoard extends StatelessWidget {
  const _KanbanBoard({required this.tasks});
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
    final wide = isWide(context);
    final columns = [
      for (final s in TaskStatus.values)
        _KanbanColumn(
          status: s,
          tasks: tasks.where((t) => t.status == s).toList()..sort((a, b) => a.position.compareTo(b.position)),
        ),
    ];
    if (wide) {
      return Padding(
        padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < columns.length; i++) ...[if (i > 0) const SizedBox(width: 16), Expanded(child: columns[i])],
          ],
        ),
      );
    }
    final w = MediaQuery.sizeOf(context).width * 0.82;
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
      children: [
        for (final c in columns)
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SizedBox(width: w, child: c),
          ),
      ],
    );
  }
}

class _KanbanColumn extends StatelessWidget {
  const _KanbanColumn({required this.status, required this.tasks});
  final TaskStatus status;
  final List<Task> tasks;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final repo = context.repoRead;
    final canWrite = context.repo.canWrite;
    final color = taskStatusColor(status, p);

    return DragTarget<Task>(
      onWillAcceptWithDetails: (d) => canWrite && d.data.status != status,
      onAcceptWithDetails: (d) {
        final maxPos = tasks.fold<double>(0, (m, t) => t.position > m ? t.position : m);
        guardedSync(context, () => repo.setTaskStatus(d.data, status, position: maxPos + 1));
      },
      builder: (context, candidate, _) {
        final hovering = candidate.isNotEmpty;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          decoration: BoxDecoration(
            color: hovering ? p.gold.withValues(alpha: 0.06) : p.card,
            borderRadius: BorderRadius.circular(SynxTheme.radius),
            border: Border.all(color: hovering ? p.gold : p.divider),
          ),
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 2, 4, 10),
                child: Row(
                  children: [
                    ColorDot(color),
                    const SizedBox(width: 8),
                    Text(S.t.taskStatus(status), style: context.text.titleSmall),
                    const SizedBox(width: 8),
                    CountPill(tasks.length),
                    const Spacer(),
                    if (canWrite && status != TaskStatus.done)
                      IconButton(
                        tooltip: S.t.newTask,
                        icon: const Icon(Icons.add_rounded, size: 20),
                        onPressed: () => openTaskEditor(context, status: status),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: tasks.isEmpty
                    ? Center(
                        child: Text(
                          canWrite ? 'Przeciągnij tutaj zadanie' : 'Brak zadań',
                          style: context.text.bodySmall?.copyWith(color: p.textMuted),
                        ),
                      )
                    : ListView.separated(
                        itemCount: tasks.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, i) => _KanbanCard(task: tasks[i], draggable: canWrite),
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _KanbanCard extends StatelessWidget {
  const _KanbanCard({required this.task, required this.draggable});
  final Task task;
  final bool draggable;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final card = Container(
      decoration: BoxDecoration(
        color: p.panel,
        borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        border: Border(left: BorderSide(color: priorityColor(task.priority), width: 3)),
      ),
      child: TaskTile(task: task, dense: true),
    );
    if (!draggable) return card;
    final feedback = Material(
      color: Colors.transparent,
      child: SizedBox(width: 300, child: Opacity(opacity: 0.92, child: card)),
    );
    final child = Opacity(opacity: 1, child: card);
    return isWide(context)
        ? Draggable<Task>(
            data: task,
            feedback: feedback,
            childWhenDragging: Opacity(opacity: 0.35, child: card),
            child: child,
          )
        : LongPressDraggable<Task>(
            data: task,
            feedback: feedback,
            childWhenDragging: Opacity(opacity: 0.35, child: card),
            child: child,
          );
  }
}
