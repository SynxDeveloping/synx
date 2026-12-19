import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import '../../shared/widgets/synx_logo.dart';
import '../calendar/event_tile.dart';
import '../navigation.dart';
import '../notifications/notifications_page.dart';
import '../search/search_page.dart';
import '../shell/home_shell.dart';
import '../tasks/task_tile.dart';
import '../time/work_timer.dart';

/// Główny ekran: co trzeba dziś zrobić i co dzieje się w firmie.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final wide = isWide(context);
    final pad = pagePadding(context);

    final left = <Widget>[_TodayCard(repo: repo), const SizedBox(height: 16), _DeadlinesCard(repo: repo)];
    final right = <Widget>[
      _EventsCard(repo: repo),
      const SizedBox(height: 16),
      _NotificationsCard(repo: repo),
      const SizedBox(height: 16),
      _StatsCard(repo: repo),
      const SizedBox(height: 16),
      _ActivityCard(repo: repo),
    ];

    return RefreshIndicator(
      color: context.synx.gold,
      onRefresh: repo.refresh,
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: ContentWidth(child: _Header(repo: repo)),
          ),
          SliverToBoxAdapter(
            child: ContentWidth(
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: pad),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FadeSlideIn(index: 1, child: _SummaryRow(repo: repo)),
                    const SizedBox(height: 16),
                    FadeSlideIn(index: 2, child: _QuickActions(repo: repo)),
                    const SizedBox(height: 16),
                    const FadeSlideIn(index: 3, child: WorkTimerCard()),
                    const SizedBox(height: 20),
                    if (wide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            flex: 3,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: left),
                          ),
                          const SizedBox(width: 20),
                          Expanded(
                            flex: 2,
                            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: right),
                          ),
                        ],
                      )
                    else ...[
                      ...left,
                      const SizedBox(height: 16),
                      ...right,
                    ],
                    const SizedBox(height: 96),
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

class _Header extends StatelessWidget {
  const _Header({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final now = DateTime.now();
    final wide = isWide(context);
    final today = repo.tasksToday;
    final doneToday = repo.tasks.where((t) => t.isDone && t.completedAt != null && Dates.isToday(t.completedAt!)).length;
    final total = today.length + doneToday;
    final ratio = total == 0 ? 0.0 : doneToday / total;
    final events = repo.eventsOn(now).length;

    Widget chip(IconData icon, String text) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: p.gold),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.text.labelSmall?.copyWith(color: p.text),
            ),
          ),
        ],
      ),
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(pagePadding(context), wide ? 28 : 10, pagePadding(context), 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!wide)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Row(
                children: [
                  const SynxLogo(size: 24),
                  const Spacer(),
                  IconButton(
                    tooltip: S.t.search,
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchPage(), fullscreenDialog: true)),
                    icon: const Icon(Icons.search_rounded),
                  ),
                  IconButton(
                    tooltip: S.t.navNotifications,
                    onPressed: () => ShellNav.go(context, 'notifications'),
                    icon: Badge(
                      isLabelVisible: repo.unreadCount > 0,
                      backgroundColor: p.gold,
                      textColor: SynxColors.background,
                      label: Text('${repo.unreadCount}'),
                      child: const Icon(Icons.notifications_none_rounded),
                    ),
                  ),
                  const SizedBox(width: 4),
                  GestureDetector(onTap: () => ShellNav.go(context, 'settings'), child: Avatar(repo.me.name, size: 36)),
                ],
              ),
            ),
          FadeSlideIn(
            child: PremiumSurface(
              glow: true,
              radius: 26,
              padding: EdgeInsets.all(wide ? 28 : 20),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          Dates.capitalize(Dates.weekdayLong(now)).toUpperCase(),
                          style: context.text.labelSmall?.copyWith(
                            color: p.gold,
                            letterSpacing: 1.6,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '${Dates.greeting(now)},',
                          style: (wide ? context.text.headlineSmall : context.text.titleLarge)?.copyWith(
                            color: p.textMuted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        GoldText(
                          repo.me.firstName,
                          maxLines: 1,
                          style: (wide ? context.text.displaySmall : context.text.headlineMedium)?.copyWith(
                            letterSpacing: -0.6,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            chip(
                              Icons.check_circle_outline_rounded,
                              '${today.length} ${plural(today.length, 'zadanie', 'zadania', 'zadań')} na dziś',
                            ),
                            chip(Icons.event_rounded, '$events ${plural(events, 'wydarzenie', 'wydarzenia', 'wydarzeń')}'),
                            if (repo.workspace != null) chip(Icons.business_rounded, repo.workspace!.name),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  ProgressRing(
                    value: ratio,
                    size: wide ? 128 : 100,
                    stroke: wide ? 11 : 9,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        GoldText(
                          '${(ratio * 100).round()}%',
                          style: (wide ? context.text.headlineMedium : context.text.headlineSmall)?.copyWith(height: 1),
                        ),
                        const SizedBox(height: 2),
                        Text(total == 0 ? 'wolny dzień' : 'dnia', style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryRow extends StatelessWidget {
  const _SummaryRow({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final todayEvents = repo.eventsOn(DateTime.now()).length;
    final activeProjects = repo.projects.where((p) => p.status == ProjectStatus.active).length;
    final items = [
      _Stat(Icons.today_rounded, '${repo.tasksToday.length}', 'Zadania na dziś', () => ShellNav.go(context, 'tasks')),
      _Stat(
        Icons.error_outline_rounded,
        '${repo.overdueTasks.length}',
        'Zaległe',
        () => ShellNav.go(context, 'tasks'),
        alert: repo.overdueTasks.isNotEmpty,
      ),
      _Stat(
        Icons.event_rounded,
        '$todayEvents',
        plural(todayEvents, 'Wydarzenie dziś', 'Wydarzenia dziś', 'Wydarzeń dziś'),
        () => ShellNav.go(context, 'calendar'),
      ),
      _Stat(Icons.folder_open_rounded, '$activeProjects', 'Aktywne projekty', () => ShellNav.go(context, 'projects')),
    ];
    return LayoutBuilder(
      builder: (context, c) {
        final cols = c.maxWidth >= 720 ? 4 : 2;
        final w = (c.maxWidth - 12 * (cols - 1)) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            for (final s in items)
              SizedBox(
                width: w,
                child: _StatCard(stat: s),
              ),
          ],
        );
      },
    );
  }
}

class _Stat {
  _Stat(this.icon, this.value, this.label, this.onTap, {this.alert = false});
  final IconData icon;
  final String value;
  final String label;
  final VoidCallback onTap;
  final bool alert;
}

class _StatCard extends StatelessWidget {
  const _StatCard({required this.stat});
  final _Stat stat;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final color = stat.alert ? SynxColors.danger : p.gold;
    return SynxCard(
      onTap: stat.onTap,
      highlight: stat.alert,
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Row(
        children: [
          GlowIcon(stat.icon, color: color, size: 42),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                stat.alert
                    ? Text(stat.value, style: context.text.headlineMedium?.copyWith(height: 1.05, color: SynxColors.danger))
                    : GoldText(stat.value, style: context.text.headlineMedium?.copyWith(height: 1.05)),
                const SizedBox(height: 2),
                Text(
                  stat.label,
                  style: context.text.labelSmall?.copyWith(color: p.textMuted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActions extends StatelessWidget {
  const _QuickActions({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    if (!repo.canWrite) return const SizedBox.shrink();
    Widget action(IconData icon, String label, VoidCallback onTap) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: PremiumSurface(
          radius: 18,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              GlowIcon(icon, size: 38, iconSize: 19),
              const SizedBox(height: 8),
              Text(label, style: context.text.labelMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 0),
      child: Row(
        children: [
          action(Icons.add_task_rounded, 'Zadanie', () => openTaskEditor(context)),
          action(Icons.event_available_outlined, 'Wydarzenie', () => openEventEditor(context)),
          action(Icons.note_add_outlined, 'Notatka', () => openNoteEditor(context)),
          action(Icons.create_new_folder_outlined, 'Projekt', () => openProjectForm(context)),
        ],
      ),
    );
  }
}

class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final overdue = repo.overdueTasks;
    final today = repo.tasksToday;
    final doneToday = repo.tasks.where((t) => t.isDone && t.completedAt != null && Dates.isToday(t.completedAt!)).toList();
    final total = today.length + doneToday.length;
    return SynxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Twój dzień',
            icon: Icons.wb_sunny_outlined,
            action: 'Wszystkie',
            onAction: () => ShellNav.go(context, 'tasks'),
          ),
          if (total > 0) ...[
            Row(
              children: [
                Expanded(child: GoldProgress(total == 0 ? 0 : doneToday.length / total)),
                const SizedBox(width: 12),
                Text('${doneToday.length}/$total', style: context.text.labelMedium?.copyWith(color: context.synx.textMuted)),
              ],
            ),
            const SizedBox(height: 10),
          ],
          if (overdue.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 4, bottom: 2),
              child: Text('Zaległe', style: context.text.labelMedium?.copyWith(color: SynxColors.danger)),
            ),
            for (final t in overdue.take(5)) TaskTile(task: t, dense: true),
            if (overdue.length > 5)
              Padding(
                padding: const EdgeInsets.only(left: 8, bottom: 6),
                child: Text('i ${overdue.length - 5} więcej…', style: context.text.labelSmall),
              ),
            const Divider(height: 20),
          ],
          if (today.isEmpty && overdue.isEmpty)
            EmptyState(
              compact: true,
              icon: Icons.task_alt_rounded,
              title: doneToday.isEmpty ? 'Brak zadań na dziś' : 'Wszystko zrobione!',
              message: doneToday.isEmpty ? 'Dodaj zadanie z terminem na dziś.' : 'Dzisiejsze zadania są zakończone.',
              actionLabel: repo.canWrite ? S.t.newTask : null,
              onAction: () => openTaskEditor(context, dueAt: DateTime.now().copyWith(hour: 17, minute: 0)),
            )
          else
            for (final t in today) TaskTile(task: t, dense: true),
          for (final t in doneToday.take(3)) TaskTile(task: t, dense: true),
        ],
      ),
    );
  }
}

class _DeadlinesCard extends StatelessWidget {
  const _DeadlinesCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final tomorrow = Dates.dayEnd(now);
    final until = tomorrow.add(const Duration(days: 7));
    final tasks =
        repo.tasks.where((t) => !t.isDone && t.dueAt != null && !t.dueAt!.isBefore(tomorrow) && t.dueAt!.isBefore(until)).toList()
          ..sort((a, b) => a.dueAt!.compareTo(b.dueAt!));
    final projects = repo.projects
        .where(
          (p) =>
              p.status.isOpen &&
              p.dueDate != null &&
              !p.dueDate!.isBefore(Dates.dayStart(now)) &&
              p.dueDate!.isBefore(now.add(const Duration(days: 21))),
        )
        .toList();
    return SynxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Zbliżające się terminy', icon: Icons.flag_outlined),
          if (tasks.isEmpty && projects.isEmpty)
            const EmptyState(
              compact: true,
              icon: Icons.event_available_rounded,
              title: 'Spokojny tydzień',
              message: 'Brak terminów w najbliższych 7 dniach.',
            ),
          for (final p in projects)
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 8),
              leading: Icon(Icons.folder_rounded, color: context.synx.gold),
              title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('Termin projektu: ${Dates.relative(p.dueDate!, withTime: false)} · ${repo.projectProgress(p)}%'),
              onTap: () => openProjectDetail(context, p),
            ),
          for (final t in tasks.take(8)) TaskTile(task: t, dense: true),
        ],
      ),
    );
  }
}

class _EventsCard extends StatelessWidget {
  const _EventsCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final events = repo.upcomingEvents(days: 7);
    return SynxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Nadchodzące wydarzenia',
            icon: Icons.event_outlined,
            action: 'Kalendarz',
            onAction: () => ShellNav.go(context, 'calendar'),
          ),
          if (events.isEmpty)
            EmptyState(
              compact: true,
              icon: Icons.event_busy_outlined,
              title: 'Brak wydarzeń',
              message: 'Nic nie zaplanowano na najbliższy tydzień.',
              actionLabel: repo.canWrite ? S.t.newEvent : null,
              onAction: () => openEventEditor(context),
            ),
          for (final e in events.take(6)) EventTile(event: e, showDate: true),
        ],
      ),
    );
  }
}

class _NotificationsCard extends StatelessWidget {
  const _NotificationsCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final unread = repo.notifications.where((n) => !n.isRead).toList()
      ..sort((a, b) {
        if (a.isImportant != b.isImportant) return a.isImportant ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      });
    if (unread.isEmpty) return const SizedBox.shrink();
    return SynxCard(
      highlight: unread.any((n) => n.isImportant),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            'Ważne powiadomienia',
            icon: Icons.notifications_active_outlined,
            count: unread.length,
            action: 'Wszystkie',
            onAction: () => ShellNav.go(context, 'notifications'),
          ),
          for (final n in unread.take(4)) NotificationTile(notification: n, dense: true),
        ],
      ),
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final all = repo.tasks;
    final done = all.where((t) => t.isDone).length;
    final rate = all.isEmpty ? 0.0 : done / all.length;
    final open = repo.openTasks;
    final byPriority = {for (final pr in Priority.values.reversed) pr: open.where((t) => t.priority == pr).length};
    final maxCount = byPriority.values.fold<int>(1, (m, v) => v > m ? v : m);

    Widget metric(String value, String label) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(value, style: context.text.titleLarge),
          Text(label, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
        ],
      ),
    );

    return SynxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Statystyki', icon: Icons.insights_rounded),
          Row(
            children: [
              metric('${repo.doneThisWeek}', 'zakończone w tym tygodniu'),
              metric('${(rate * 100).round()}%', 'wszystkich zadań wykonanych'),
            ],
          ),
          const SizedBox(height: 18),
          Text('Otwarte zadania wg priorytetu', style: context.text.labelMedium?.copyWith(color: p.textMuted)),
          const SizedBox(height: 10),
          for (final e in byPriority.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(width: 64, child: Text(S.t.priorityLabel(e.key), style: context.text.labelSmall)),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: e.value / maxCount,
                        minHeight: 8,
                        backgroundColor: p.panel,
                        valueColor: AlwaysStoppedAnimation(priorityColor(e.key)),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 32,
                    child: Text('${e.value}', textAlign: TextAlign.end, style: context.text.labelSmall),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _ActivityCard extends StatelessWidget {
  const _ActivityCard({required this.repo});
  final Repository repo;

  @override
  Widget build(BuildContext context) {
    final items = repo.activity(limit: 8);
    return SynxCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Ostatnia aktywność', icon: Icons.history_rounded),
          if (items.isEmpty)
            const EmptyState(compact: true, icon: Icons.history_toggle_off_rounded, title: 'Jeszcze nic się nie wydarzyło'),
          for (final a in items) ActivityTile(activity: a),
        ],
      ),
    );
  }
}

class ActivityTile extends StatelessWidget {
  const ActivityTile({super.key, required this.activity});
  final Activity activity;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final who = activity.actorId == null ? 'System' : repo.memberName(activity.actorId);
    final icon = switch (activity.action) {
      'created' => Icons.add_circle_outline_rounded,
      'deleted' => Icons.delete_outline_rounded,
      'completed' => Icons.task_alt_rounded,
      'status_changed' => Icons.swap_horiz_rounded,
      _ => Icons.edit_outlined,
    };
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: activity.action == 'deleted' ? null : () => openEntity(context, activity.entityType, activity.entityId),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: activity.action == 'completed' ? SynxColors.success : p.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: RichText(
                text: TextSpan(
                  style: context.text.bodyMedium?.copyWith(color: p.textMuted),
                  children: [
                    TextSpan(
                      text: who,
                      style: TextStyle(color: p.text, fontWeight: FontWeight.w600),
                    ),
                    TextSpan(text: ' ${S.t.activityAction(activity.action)} ${S.t.entityType(activity.entityType)} '),
                    TextSpan(
                      text: activity.summary ?? '',
                      style: TextStyle(color: p.text),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(Dates.ago(activity.createdAt), style: context.text.labelSmall?.copyWith(color: p.textMuted)),
          ],
        ),
      ),
    );
  }
}
