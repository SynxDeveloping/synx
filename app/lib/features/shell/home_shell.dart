import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_controller.dart';
import '../../core/l10n/strings.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import '../../shared/widgets/synx_logo.dart';
import '../calendar/calendar_page.dart';
import '../dashboard/dashboard_page.dart';
import '../navigation.dart';
import '../finance/finance_page.dart';
import '../notes/notes_page.dart';
import '../notifications/notifications_page.dart';
import '../projects/projects_page.dart';
import '../search/search_page.dart';
import '../settings/settings_page.dart';
import '../tasks/tasks_page.dart';

/// Moduł widoczny w nawigacji. Nowy moduł (np. CRM) = nowy wpis tutaj
/// + klucz w tabeli workspace_modules.
class NavModule {
  const NavModule(
    this.key,
    this.label,
    this.icon,
    this.selectedIcon,
    this.builder, {
    this.alwaysOn = false,
    this.managersOnly = false,
  });
  final String key;
  final String Function() label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget Function() builder;
  final bool alwaysOn;

  /// Tylko właściciel / współwłaściciel / administrator (np. Finanse).
  final bool managersOnly;
}

final navModules = <NavModule>[
  NavModule(
    'dashboard',
    () => S.t.navDashboard,
    Icons.space_dashboard_outlined,
    Icons.space_dashboard_rounded,
    () => const DashboardPage(),
    alwaysOn: true,
  ),
  NavModule(
    'calendar',
    () => S.t.navCalendar,
    Icons.calendar_month_outlined,
    Icons.calendar_month_rounded,
    () => const CalendarPage(),
  ),
  NavModule('tasks', () => S.t.navTasks, Icons.check_circle_outline_rounded, Icons.check_circle_rounded, () => const TasksPage()),
  NavModule('projects', () => S.t.navProjects, Icons.folder_outlined, Icons.folder_rounded, () => const ProjectsPage()),
  NavModule('notes', () => S.t.navNotes, Icons.sticky_note_2_outlined, Icons.sticky_note_2_rounded, () => const NotesPage()),
  NavModule(
    'finance',
    () => 'Finanse',
    Icons.account_balance_wallet_outlined,
    Icons.account_balance_wallet_rounded,
    () => const FinancePage(),
    managersOnly: true,
  ),
  NavModule(
    'notifications',
    () => S.t.navNotifications,
    Icons.notifications_none_rounded,
    Icons.notifications_rounded,
    () => const NotificationsPage(),
  ),
  NavModule(
    'settings',
    () => S.t.navSettings,
    Icons.settings_outlined,
    Icons.settings_rounded,
    () => const SettingsPage(),
    alwaysOn: true,
  ),
];

/// Pozwala modułom przełączać zakładki (np. „Zobacz wszystkie" na Dashboardzie).
class ShellNav extends InheritedWidget {
  const ShellNav({super.key, required this.goTo, required super.child});
  final void Function(String key) goTo;

  static void go(BuildContext context, String key) => context.getInheritedWidgetOfExactType<ShellNav>()?.goTo(key);

  @override
  bool updateShouldNotify(ShellNav oldWidget) => false;
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  String _current = 'dashboard';
  final Map<String, Widget> _pages = {};
  StreamSubscription<SyncError>? _errors;
  bool _collapsed = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _errors ??= context.repoRead.sync.errorStream.listen((e) {
      if (mounted) showSnack(context, e.message, error: true);
    });
  }

  @override
  void dispose() {
    _errors?.cancel();
    super.dispose();
  }

  List<NavModule> _visible(Set<String> enabled, bool manager) =>
      navModules.where((m) => (m.alwaysOn || enabled.contains(m.key)) && (!m.managersOnly || manager)).toList();

  void _goTo(String key) {
    if (key == _current) return;
    setState(() => _current = key);
  }

  Widget _page(NavModule m) => _pages.putIfAbsent(m.key, m.builder);

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final modules = _visible(repo.enabledModules, repo.canManage);
    if (!modules.any((m) => m.key == _current)) _current = 'dashboard';
    final wide = isWide(context);
    final current = modules.firstWhere((m) => m.key == _current);

    final body = IndexedStack(index: modules.indexOf(current), children: [for (final m in modules) _page(m)]);

    return ShellNav(
      goTo: _goTo,
      child: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyK, control: true): () => _openSearch(context),
          const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () => _openSearch(context),
          const SingleActivator(LogicalKeyboardKey.keyN, control: true): () => openTaskEditor(context),
          const SingleActivator(LogicalKeyboardKey.keyN, meta: true): () => openTaskEditor(context),
        },
        child: Focus(autofocus: true, child: wide ? _desktop(context, modules, body) : _mobile(context, modules, body)),
      ),
    );
  }

  void _openSearch(BuildContext context) =>
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SearchPage(), fullscreenDialog: true));

  // -------------------------------------------------------------------
  // Komputer: boczny pasek
  // -------------------------------------------------------------------

  Widget _desktop(BuildContext context, List<NavModule> modules, Widget body) {
    final p = context.synx;
    final repo = context.repo;
    final collapsed = _collapsed || MediaQuery.sizeOf(context).width < 1100;
    final width = collapsed ? 80.0 : 256.0;

    Widget item(NavModule m) {
      final selected = m.key == _current;
      final badge = m.key == 'notifications' ? repo.unreadCount : 0;
      final tile = Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        child: InkWell(
          borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
          onTap: () => _goTo(m.key),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
              gradient: selected
                  ? LinearGradient(colors: [p.gold.withValues(alpha: 0.20), p.gold.withValues(alpha: 0.03)])
                  : null,
              border: Border(left: BorderSide(color: selected ? p.gold : Colors.transparent, width: 3)),
              boxShadow: selected ? [BoxShadow(color: p.gold.withValues(alpha: 0.10), blurRadius: 18, spreadRadius: -4)] : null,
            ),
            padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 14, vertical: 11),
            child: Row(
              mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
              children: [
                Badge(
                  isLabelVisible: badge > 0 && collapsed,
                  backgroundColor: p.gold,
                  textColor: SynxColors.background,
                  label: Text('$badge'),
                  child: Icon(selected ? m.selectedIcon : m.icon, color: selected ? p.gold : p.textMuted, size: 22),
                ),
                if (!collapsed) ...[
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(m.label(), style: context.text.labelLarge?.copyWith(color: selected ? p.text : p.textMuted)),
                  ),
                  if (badge > 0) CountPill(badge, accent: true),
                ],
              ],
            ),
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: collapsed ? Tooltip(message: m.label(), child: tile) : tile,
      );
    }

    final main = modules.where((m) => m.key != 'settings').toList();
    final settings = modules.firstWhere((m) => m.key == 'settings');

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              width: width,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [p.card.withValues(alpha: 0.92), p.background.withValues(alpha: 0.88)],
                ),
                border: Border(right: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
              ),
              child: SafeArea(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: collapsed ? 12 : 16, vertical: 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: EdgeInsets.only(left: collapsed ? 0 : 6, bottom: 22),
                        child: Row(
                          mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
                          children: [
                            SynxLogo(size: 30, showWordmark: !collapsed),
                            if (!collapsed && MediaQuery.sizeOf(context).width >= 1100)
                              IconButton(
                                tooltip: 'Zwiń menu',
                                icon: const Icon(Icons.keyboard_double_arrow_left_rounded, size: 20),
                                onPressed: () => setState(() => _collapsed = true),
                              ),
                          ],
                        ),
                      ),
                      if (_collapsed && MediaQuery.sizeOf(context).width >= 1100)
                        IconButton(
                          tooltip: 'Rozwiń menu',
                          icon: const Icon(Icons.keyboard_double_arrow_right_rounded, size: 20),
                          onPressed: () => setState(() => _collapsed = false),
                        ),
                      _WorkspaceSwitcher(collapsed: collapsed),
                      const SizedBox(height: 14),
                      _SearchButton(collapsed: collapsed, onTap: () => _openSearch(context)),
                      const SizedBox(height: 18),
                      Expanded(child: ListView(children: [for (final m in main) item(m)])),
                      if (repo.canWrite) ...[
                        collapsed
                            ? IconButton.filled(
                                onPressed: () => showQuickAdd(context),
                                icon: const Icon(Icons.add_rounded),
                                tooltip: 'Dodaj nowe',
                              )
                            : FilledButton.icon(
                                onPressed: () => showQuickAdd(context),
                                icon: const Icon(Icons.add_rounded, size: 20),
                                label: const Text('Dodaj nowe'),
                              ),
                        const SizedBox(height: 14),
                      ],
                      item(settings),
                      const SizedBox(height: 8),
                      _UserTile(collapsed: collapsed, onTap: () => _goTo('settings')),
                    ],
                  ),
                ),
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  const SyncBanner(),
                  Expanded(child: body),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // -------------------------------------------------------------------
  // Telefon: dolny pasek + „Więcej"
  // -------------------------------------------------------------------

  Widget _mobile(BuildContext context, List<NavModule> modules, Widget body) {
    final repo = context.repo;
    final barKeys = ['dashboard', 'calendar', 'tasks', 'projects'].where((k) => modules.any((m) => m.key == k)).toList();
    final bar = [for (final k in barKeys) modules.firstWhere((m) => m.key == k)];
    final inMore = !barKeys.contains(_current);
    final selectedIndex = inMore ? bar.length : barKeys.indexOf(_current);
    final unread = repo.unreadCount;

    return AmbientBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        extendBody: true,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              const SyncBanner(),
              Expanded(child: body),
            ],
          ),
        ),
        floatingActionButton: repo.canWrite && _current != 'settings'
            ? Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: GoldFab(onPressed: () => showQuickAdd(context), tooltip: 'Dodaj nowe'),
              )
            : null,
        bottomNavigationBar: _FloatingNavBar(
          selectedIndex: selectedIndex,
          items: [
            for (final m in bar) _NavItem(m.icon, m.selectedIcon, m.label()),
            _NavItem(Icons.grid_view_rounded, Icons.grid_view_rounded, S.t.more, badge: unread),
          ],
          onSelected: (i) {
            if (i < bar.length) {
              _goTo(bar[i].key);
            } else {
              _showMore(context, modules);
            }
          },
        ),
      ),
    );
  }

  Future<void> _showMore(BuildContext context, List<NavModule> modules) async {
    final repo = context.repoRead;
    final rest = modules.where((m) => !['dashboard', 'calendar', 'tasks', 'projects'].contains(m.key)).toList();
    final key = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) {
        final p = ctx.synx;
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Row(
                  children: [
                    Avatar(repo.me.name, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(repo.me.name, style: ctx.text.titleSmall),
                          Text(repo.workspace?.name ?? '', style: ctx.text.bodySmall?.copyWith(color: p.textMuted)),
                        ],
                      ),
                    ),
                    if (repo.workspaces.length > 1)
                      TextButton(onPressed: () => Navigator.pop(ctx, '_switch'), child: const Text('Zmień firmę')),
                  ],
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.search_rounded),
                title: Text(S.t.search),
                onTap: () => Navigator.pop(ctx, '_search'),
              ),
              for (final m in rest)
                ListTile(
                  leading: Icon(m.key == _current ? m.selectedIcon : m.icon, color: m.key == _current ? p.gold : null),
                  title: Text(m.label()),
                  trailing: m.key == 'notifications' && repo.unreadCount > 0 ? CountPill(repo.unreadCount, accent: true) : null,
                  onTap: () => Navigator.pop(ctx, m.key),
                ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
    if (!context.mounted || key == null) return;
    if (key == '_search') return _openSearch(context);
    if (key == '_switch') return _pickWorkspace(context);
    _goTo(key);
  }
}

Future<void> _pickWorkspace(BuildContext context) async {
  final repo = context.repoRead;
  final id = await pickOne<String>(
    context,
    title: 'Wybierz firmę',
    selected: repo.workspaceId,
    options: [
      for (final w in repo.workspaces)
        PickOption(
          w.id,
          w.name,
          leading: const Icon(Icons.business_rounded),
          subtitle: w.ownerId == repo.userId ? 'Twoja firma' : null,
        ),
    ],
  );
  if (id != null) repo.setActiveWorkspace(id);
}

class _WorkspaceSwitcher extends StatelessWidget {
  const _WorkspaceSwitcher({required this.collapsed});
  final bool collapsed;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final name = repo.workspace?.name ?? 'Synchronizacja…';
    if (collapsed) {
      return Tooltip(
        message: name,
        child: IconButton(
          onPressed: repo.workspaces.length > 1 ? () => _pickWorkspace(context) : null,
          icon: Icon(Icons.business_rounded, color: p.gold),
        ),
      );
    }
    return Material(
      color: p.panel,
      borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
      child: InkWell(
        borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        onTap: repo.workspaces.length > 1 ? () => _pickWorkspace(context) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.gold.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  name.isEmpty ? '?' : name.substring(0, 1).toUpperCase(),
                  style: TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w700, color: p.gold),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, style: context.text.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                    Text(repo.myRoleLabel, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                  ],
                ),
              ),
              if (repo.workspaces.length > 1) Icon(Icons.unfold_more_rounded, size: 18, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchButton extends StatelessWidget {
  const _SearchButton({required this.collapsed, required this.onTap});
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    if (collapsed) {
      return IconButton(onPressed: onTap, icon: const Icon(Icons.search_rounded), tooltip: 'Szukaj (Ctrl+K)');
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(color: p.divider),
          borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        ),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 18, color: p.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text('Szukaj…', style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(6)),
              child: Text('Ctrl K', style: context.text.labelSmall?.copyWith(color: p.textMuted)),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserTile extends StatelessWidget {
  const _UserTile({required this.collapsed, required this.onTap});
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final syncing = repo.sync.status == SyncStatus.syncing;
    final offline = repo.sync.status == SyncStatus.offline;
    final dot = ColorDot(offline ? SynxColors.warning : (syncing ? SynxColors.info : SynxColors.success), size: 8);
    if (collapsed) {
      return Tooltip(
        message: repo.me.name,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: Center(child: Avatar(repo.me.name, size: 36)),
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Row(
          children: [
            Avatar(repo.me.name, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(repo.me.name, style: context.text.labelLarge, maxLines: 1, overflow: TextOverflow.ellipsis),
                  Row(
                    children: [
                      dot,
                      const SizedBox(width: 6),
                      Text(
                        offline ? 'Offline' : (syncing ? 'Synchronizacja…' : 'Zsynchronizowano'),
                        style: context.text.labelSmall?.copyWith(color: p.textMuted),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem {
  const _NavItem(this.icon, this.selectedIcon, this.label, {this.badge = 0});
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badge;
}

/// Pływający, szklany pasek nawigacji ze złotym wskaźnikiem wybranej zakładki.
class _FloatingNavBar extends StatelessWidget {
  const _FloatingNavBar({required this.selectedIndex, required this.items, required this.onSelected});
  final int selectedIndex;
  final List<_NavItem> items;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.5), blurRadius: 30, offset: const Offset(0, 10))],
          ),
          child: GlassPanel(
            radius: 26,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: _NavButton(item: items[i], selected: i == selectedIndex, onTap: () => onSelected(i), gold: p.gold),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap, required this.gold});
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final Color gold;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
          height: 56,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: selected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [gold.withValues(alpha: 0.22), gold.withValues(alpha: 0.06)],
                  )
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge(
                isLabelVisible: item.badge > 0,
                backgroundColor: gold,
                textColor: SynxColors.background,
                label: Text('${item.badge}'),
                child: AnimatedScale(
                  scale: selected ? 1.12 : 1,
                  duration: const Duration(milliseconds: 260),
                  child: Icon(selected ? item.selectedIcon : item.icon, size: 23, color: selected ? gold : p.textMuted),
                ),
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall?.copyWith(
                  fontSize: 10.5,
                  color: selected ? gold : p.textMuted,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
