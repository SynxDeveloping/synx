import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import '../navigation.dart';

/// Centrum powiadomień: terminy, zaległe zadania, wydarzenia, przypomnienia,
/// przypisania i zmiany w projektach (tworzone automatycznie przez serwer).
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  bool _unreadOnly = false;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final all = repo.notifications.where((n) => !_unreadOnly || !n.isRead).toList();
    final today = all.where((n) => Dates.isToday(n.createdAt)).toList();
    final earlier = all.where((n) => !Dates.isToday(n.createdAt)).toList();

    return ContentWidth(
      max: 900,
      child: RefreshIndicator(
        color: p.gold,
        onRefresh: repo.refresh,
        child: ListView(
          padding: const EdgeInsets.only(bottom: 100),
          children: [
            PageTitle(
              title: S.t.navNotifications,
              subtitle: repo.unreadCount == 0 ? 'Wszystko przeczytane' : '${repo.unreadCount} nieprzeczytanych',
              actions: [
                PopupMenuButton<String>(
                  tooltip: 'Opcje',
                  onSelected: (v) {
                    if (v == 'read') repo.markAllRead();
                    if (v == 'clear') repo.clearReadNotifications();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'read', child: Text('Oznacz wszystkie jako przeczytane')),
                    PopupMenuItem(value: 'clear', child: Text('Usuń przeczytane')),
                  ],
                ),
              ],
            ),
            Padding(
              padding: EdgeInsets.symmetric(horizontal: pagePadding(context)),
              child: Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    label: Text(S.t.all),
                    selected: !_unreadOnly,
                    onSelected: (_) => setState(() => _unreadOnly = false),
                  ),
                  ChoiceChip(
                    label: const Text('Nieprzeczytane'),
                    selected: _unreadOnly,
                    onSelected: (_) => setState(() => _unreadOnly = true),
                  ),
                  if (repo.unreadCount > 0)
                    TextButton.icon(
                      onPressed: repo.markAllRead,
                      icon: const Icon(Icons.done_all_rounded, size: 18),
                      label: const Text('Przeczytane'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            if (all.isEmpty)
              const EmptyState(
                icon: Icons.notifications_off_outlined,
                title: 'Brak powiadomień',
                message: 'Tu pojawią się przypomnienia o terminach, spotkaniach i zmianach w projektach.',
              ),
            if (today.isNotEmpty) _group(context, S.t.today, today),
            if (earlier.isNotEmpty) _group(context, 'Wcześniej', earlier),
          ],
        ),
      ),
    );
  }

  Widget _group(BuildContext context, String title, List<AppNotification> items) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: pagePadding(context)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 6),
            child: Text(title, style: context.text.labelMedium?.copyWith(color: context.synx.gold)),
          ),
          for (final n in items)
            Dismissible(
              key: ValueKey('n-${n.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete_outline_rounded, color: SynxColors.danger),
              ),
              onDismissed: (_) => context.repoRead.deleteNotification(n),
              child: Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: PremiumSurface(
                  radius: 16,
                  highlight: !n.isRead && n.isImportant,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: NotificationTile(notification: n),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

IconData notificationIcon(String type) => switch (type) {
  'task.due_soon' => Icons.alarm_rounded,
  'task.overdue' => Icons.error_outline_rounded,
  'task.assigned' => Icons.assignment_ind_outlined,
  'event.upcoming' => Icons.event_rounded,
  'reminder' => Icons.notifications_active_outlined,
  'project.status' => Icons.folder_outlined,
  'team.added' => Icons.group_add_outlined,
  _ => Icons.notifications_none_rounded,
};

class NotificationTile extends StatelessWidget {
  const NotificationTile({super.key, required this.notification, this.dense = false});
  final AppNotification notification;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final n = notification;
    final color = n.type == 'task.overdue' ? SynxColors.danger : (n.isImportant ? SynxColors.warning : p.gold);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () {
        context.repoRead.markRead(n);
        openEntity(context, n.entityType, n.entityId);
      },
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 8 : 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                color: color.withValues(alpha: n.isRead ? 0.06 : 0.14),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(notificationIcon(n.type), size: 18, color: n.isRead ? p.textMuted : color),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    n.title,
                    style: context.text.bodyMedium?.copyWith(
                      fontWeight: n.isRead ? FontWeight.w400 : FontWeight.w600,
                      color: n.isRead ? p.textMuted : p.text,
                    ),
                  ),
                  if (n.body != null && !dense) ...[
                    const SizedBox(height: 2),
                    Text(n.body!, style: context.text.bodySmall?.copyWith(color: p.textMuted)),
                  ],
                  const SizedBox(height: 2),
                  Text(Dates.ago(n.createdAt), style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                ],
              ),
            ),
            if (!n.isRead) Padding(padding: const EdgeInsets.only(top: 6, left: 8), child: ColorDot(p.gold, size: 8)),
          ],
        ),
      ),
    );
  }
}
