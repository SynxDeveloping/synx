import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_controller.dart';
import '../../core/auth/secure_session_storage.dart';
import '../../core/config/env.dart';
import '../../core/data/models.dart';
import '../../core/push/desktop_toast.dart';
import '../../core/push/push_controller.dart';
import '../../shared/widgets/premium.dart';
import '../../core/l10n/strings.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../core/utils/ids.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';
import '../../shared/widgets/synx_logo.dart';

class _Section {
  const _Section(this.key, this.title, this.icon, this.builder, {this.subtitle});
  final String key;
  final String title;
  final IconData icon;
  final String? subtitle;
  final Widget Function() builder;
}

final _sections = <_Section>[
  _Section('profile', 'Profil', Icons.person_outline_rounded, () => const _ProfileSection(), subtitle: 'Imię, stanowisko'),
  _Section(
    'account',
    'Konto i bezpieczeństwo',
    Icons.lock_outline_rounded,
    () => const _AccountSection(),
    subtitle: 'Hasło, wylogowanie',
  ),
  _Section('notifications', 'Powiadomienia', Icons.notifications_none_rounded, () => const _NotificationsSection()),
  _Section(
    'appearance',
    'Wygląd',
    Icons.palette_outlined,
    () => const _AppearanceSection(),
    subtitle: 'Motyw, początek tygodnia',
  ),
  _Section('language', 'Język', Icons.translate_rounded, () => const _LanguageSection()),
  _Section('devices', 'Urządzenia i sesje', Icons.devices_outlined, () => const _DevicesSection()),
  _Section('company', 'Firma i moduły', Icons.business_outlined, () => const _CompanySection()),
  _Section('team', 'Zespół i uprawnienia', Icons.group_outlined, () => const _TeamSection()),
  _Section('categories', 'Kategorie i tagi', Icons.label_outline_rounded, () => const _CategoriesSection()),
  _Section('about', 'O aplikacji i aktualizacje', Icons.info_outline_rounded, () => const _AboutSection()),
];

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String _selected = 'profile';

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final wide = isWide(context);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Row(
        children: [
          Avatar(repo.me.name, size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(repo.me.name, style: context.text.titleMedium),
                Text(repo.email, style: context.text.bodySmall?.copyWith(color: p.textMuted)),
                Text(
                  '${repo.workspace?.name ?? ''} · ${repo.myRoleLabel}',
                  style: context.text.labelSmall?.copyWith(color: p.gold),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    Widget tile(_Section s, {required bool selected, required VoidCallback onTap}) => ListTile(
      selected: selected,
      selectedTileColor: p.gold.withValues(alpha: 0.1),
      selectedColor: p.gold,
      leading: Icon(s.icon),
      title: Text(s.title),
      subtitle: s.subtitle == null || wide ? null : Text(s.subtitle!),
      trailing: wide ? null : const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
    );

    final signOut = ListTile(
      leading: const Icon(Icons.logout_rounded, color: SynxColors.danger),
      title: Text(S.t.signOut, style: const TextStyle(color: SynxColors.danger)),
      onTap: () => confirmSignOut(context),
    );

    if (!wide) {
      return ListView(
        padding: const EdgeInsets.only(bottom: 130),
        children: [
          PageTitle(title: S.t.navSettings),
          header,
          for (final s in _sections)
            tile(
              s,
              selected: false,
              onTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: Text(s.title)),
                      body: s.builder(),
                    ),
                  ),
                );
              },
            ),
          const Divider(),
          signOut,
        ],
      );
    }

    final current = _sections.firstWhere((s) => s.key == _selected);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 320,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
            children: [
              PageTitle(title: S.t.navSettings),
              header,
              for (final s in _sections) tile(s, selected: s.key == _selected, onTap: () => setState(() => _selected = s.key)),
              const Divider(),
              signOut,
            ],
          ),
        ),
        VerticalDivider(width: 1, color: p.divider),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 8),
                child: Text(current.title, style: context.text.headlineSmall),
              ),
              Expanded(
                child: ContentWidth(
                  max: 760,
                  child: KeyedSubtree(key: ValueKey(current.key), child: current.builder()),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> confirmSignOut(BuildContext context) async {
  final controller = AppScope.read(context);
  final pending = controller.repo?.store.outbox.length ?? 0;
  final ok = await confirmDialog(
    context,
    title: 'Wylogować się?',
    message: pending > 0
        ? 'Masz $pending niewysłanych zmian. Zostaną zachowane na tym urządzeniu i wysłane po ponownym zalogowaniu.'
        : 'Dane zostaną usunięte z tego urządzenia (pozostają bezpiecznie na serwerze).',
    confirmLabel: S.t.signOut,
  );
  if (ok) await controller.signOut();
}

/// Wspólny układ sekcji ustawień.
class _SectionBody extends StatelessWidget {
  const _SectionBody({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) =>
      ListView(padding: EdgeInsets.fromLTRB(isWide(context) ? 32 : 16, 12, isWide(context) ? 32 : 16, 48), children: children);
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: Text(text, style: context.text.bodyMedium?.copyWith(color: context.synx.textMuted)),
  );
}

// ---------------------------------------------------------------------
// Profil
// ---------------------------------------------------------------------

class _ProfileSection extends StatefulWidget {
  const _ProfileSection();

  @override
  State<_ProfileSection> createState() => _ProfileSectionState();
}

class _ProfileSectionState extends State<_ProfileSection> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _first;
  late final TextEditingController _last;

  @override
  void initState() {
    super.initState();
    final me = context.repoRead.me;
    final parts = (me.fullName ?? '').trim().split(RegExp(r'\s+'));
    _first = TextEditingController(text: me.givenName ?? (parts.isNotEmpty ? parts.first : ''));
    _last = TextEditingController(text: me.familyName ?? (parts.length > 1 ? parts.sublist(1).join(' ') : ''));
  }

  @override
  void dispose() {
    _first.dispose();
    _last.dispose();
    super.dispose();
  }

  void _save() {
    if (!(_form.currentState?.validate() ?? false)) return;
    final repo = context.repoRead;
    if (guardedSync(context, () => repo.updateMyName(firstName: _first.text, lastName: _last.text))) {
      showSnack(context, 'Zapisano');
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    Member? mine;
    for (final m in repo.members) {
      if (m.userId == repo.userId) mine = m;
    }
    final job = mine?.jobTitle ?? repo.me.jobTitle;
    Widget row(IconData icon, String label, String value) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: p.gold),
      title: Text(label, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
      subtitle: Text(value, style: context.text.bodyLarge),
    );
    return _SectionBody(
      children: [
        Center(child: Avatar(repo.me.name, size: 84)),
        const SizedBox(height: 24),
        Form(
          key: _form,
          child: Column(
            children: [
              TextFormField(
                controller: _first,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Imię', counterText: ''),
                validator: (v) => (v?.trim().isEmpty ?? true) ? S.t.required : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _last,
                maxLength: 60,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nazwisko', counterText: ''),
                validator: (v) => (v?.trim().isEmpty ?? true) ? S.t.required : null,
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton(onPressed: _save, child: Text(S.t.save)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        row(Icons.badge_outlined, 'Stanowisko', (job?.isNotEmpty ?? false) ? job! : '—'),
        row(Icons.shield_outlined, 'Rola', repo.myRoleLabel),
        row(Icons.alternate_email_rounded, S.t.email, repo.email),
        const SizedBox(height: 12),
        _Hint(
          repo.canManage
              ? 'Stanowiska nadajesz w sekcji „Zespół i uprawnienia”.'
              : 'Stanowisko nadaje właściciel firmy. Jeśli się nie zgadza, poproś go o zmianę.',
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Konto i bezpieczeństwo
// ---------------------------------------------------------------------

class _AccountSection extends StatefulWidget {
  const _AccountSection();

  @override
  State<_AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<_AccountSection> {
  final _p1 = TextEditingController();
  final _p2 = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _p1.dispose();
    _p2.dispose();
    super.dispose();
  }

  Future<void> _change() async {
    if (_p1.text.length < 8) return showSnack(context, S.t.passwordTooShort, error: true);
    if (_p1.text != _p2.text) return showSnack(context, S.t.passwordsDiffer, error: true);
    setState(() => _busy = true);
    try {
      await AppScope.read(context).client.auth.updateUser(UserAttributes(password: _p1.text));
      _p1.clear();
      _p2.clear();
      if (mounted) showSnack(context, 'Hasło zostało zmienione');
    } on AuthException catch (e) {
      if (mounted) showSnack(context, e.message, error: true);
    } catch (_) {
      if (mounted) showSnack(context, 'Zmiana hasła wymaga połączenia z internetem.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = AppScope.of(context);
    return _SectionBody(
      children: [
        Text('Zmiana hasła', style: context.text.titleSmall),
        const SizedBox(height: 12),
        TextField(
          controller: _p1,
          obscureText: true,
          decoration: InputDecoration(labelText: S.t.newPassword),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _p2,
          obscureText: true,
          decoration: InputDecoration(labelText: S.t.passwordRepeat),
        ),
        const SizedBox(height: 14),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(onPressed: _busy ? null : _change, child: Text(_busy ? 'Zapisywanie…' : 'Zmień hasło')),
        ),
        const SizedBox(height: 32),
        const Divider(),
        const SizedBox(height: 16),
        Text('Bezpieczeństwo', style: context.text.titleSmall),
        const SizedBox(height: 8),
        const _Hint(
          'Sesja logowania jest przechowywana w systemowym sejfie urządzenia. Dane firmy są chronione '
          'regułami dostępu w bazie — każda osoba widzi tylko firmy, do których należy.',
        ),
        OutlinedButton.icon(
          onPressed: () => confirmSignOut(context),
          icon: const Icon(Icons.logout_rounded),
          label: Text(S.t.signOut),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: SynxColors.danger),
          onPressed: () async {
            final ok = await confirmDialog(
              context,
              title: 'Wylogować wszędzie?',
              message: 'Zostaniesz wylogowany na wszystkich telefonach i komputerach.',
              confirmLabel: 'Wyloguj wszędzie',
            );
            if (ok) await controller.signOut(everywhere: true);
          },
          icon: const Icon(Icons.phonelink_erase_rounded),
          label: const Text('Wyloguj ze wszystkich urządzeń'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Powiadomienia
// ---------------------------------------------------------------------

class _NotificationsSection extends StatelessWidget {
  const _NotificationsSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final s = repo.settings;
    Widget sw(String key, String title, String subtitle, IconData icon) => SwitchListTile(
      contentPadding: EdgeInsets.zero,
      secondary: Icon(icon),
      title: Text(title),
      subtitle: Text(subtitle),
      value: s.pref(key),
      onChanged: (v) => repo.updateSettings(prefs: {...s.notificationPrefs, key: v}),
    );
    return _SectionBody(
      children: [
        const _Hint('SYNX sam sprawdza terminy co kilka minut i tworzy powiadomienia. Wybierz, o czym chcesz wiedzieć.'),
        sw('deadlines', 'Zbliżające się terminy', 'Zadania z terminem w ciągu 24 godzin i nowe przypisania', Icons.alarm_rounded),
        sw('overdue', 'Zaległe zadania', 'Gdy termin zadania minie', Icons.error_outline_rounded),
        sw('events', 'Nadchodzące wydarzenia', 'Godzinę przed Twoimi wydarzeniami', Icons.event_rounded),
        sw('projects', 'Zmiany w projektach', 'Gdy ktoś zmieni status projektu', Icons.folder_outlined),
        const SizedBox(height: 16),
        const _PushTile(),
      ],
    );
  }
}

/// Powiadomienia na tym urządzeniu (także przy zamkniętej aplikacji).
class _PushTile extends StatefulWidget {
  const _PushTile();

  @override
  State<_PushTile> createState() => _PushTileState();
}

class _PushTileState extends State<_PushTile> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final push = AppScope.of(context).push;
    final p = context.synx;
    if (push == null) return const SizedBox.shrink();
    final state = push.state;
    final (icon, title, text) = switch (state) {
      PushState.on => (Icons.notifications_active_rounded, 'Powiadomienia na tym urządzeniu: włączone', DesktopToastInfo.text),
      PushState.off => (
        Icons.notifications_off_outlined,
        'Powiadomienia na tym urządzeniu: wyłączone',
        'Włącz, aby dostawać powiadomienia także przy zamkniętej aplikacji.',
      ),
      PushState.denied => (
        Icons.block_rounded,
        'Powiadomienia zablokowane',
        'Zezwól na powiadomienia dla SYNX w ustawieniach telefonu lub przeglądarki, a potem wróć tutaj.',
      ),
      PushState.needsHomeScreen => (
        Icons.add_to_home_screen_rounded,
        'Dodaj SYNX do ekranu początkowego',
        'Na iPhonie powiadomienia działają tylko z ikony na ekranie: w Safari stuknij Udostępnij → '
            '„Do ekranu początkowego”, otwórz SYNX z ikony i wróć tutaj.',
      ),
      PushState.notConfigured => (
        Icons.cloud_off_rounded,
        'Powiadomienia push jeszcze nieaktywne',
        'Właściciel musi dokończyć konfigurację powiadomień. Do tego czasu widzisz je w aplikacji (dzwonek).',
      ),
      PushState.unsupported => (
        Icons.notifications_none_rounded,
        'To urządzenie nie obsługuje powiadomień push',
        'Powiadomienia zobaczysz w aplikacji (dzwonek).',
      ),
    };
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: state == PushState.on ? p.gold : p.textMuted),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: context.text.titleSmall)),
              ],
            ),
            const SizedBox(height: 8),
            Text(text, style: context.text.bodySmall?.copyWith(color: p.textMuted)),
            if (state == PushState.off) ...[
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        setState(() => _busy = true);
                        final result = await push.enable();
                        if (!mounted) return;
                        setState(() => _busy = false);
                        showSnack(
                          this.context,
                          result == PushState.on ? 'Powiadomienia włączone' : 'Nie udało się włączyć powiadomień',
                          error: result != PushState.on,
                        );
                      },
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Text('Włącz powiadomienia'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

abstract final class DesktopToastInfo {
  static String get text => DesktopToast.available
      ? 'Powiadomienia pokazują się w rogu ekranu, gdy SYNX jest otwarty (także zminimalizowany).'
      : 'Dostaniesz powiadomienie o nowych zadaniach, komentarzach i terminach — także przy zamkniętej aplikacji.';
}

// ---------------------------------------------------------------------
// Wygląd i język
// ---------------------------------------------------------------------

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final s = repo.settings;
    return _SectionBody(
      children: [
        Text('Motyw', style: context.text.titleSmall),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (value, label, icon) in const [
              ('dark', 'Ciemny', Icons.dark_mode_outlined),
              ('light', 'Jasny', Icons.light_mode_outlined),
              ('system', 'Systemowy', Icons.settings_suggest_outlined),
            ])
              ChoiceChip(
                avatar: Icon(icon, size: 18),
                label: Text(label),
                selected: s.theme == value,
                onSelected: (_) => repo.updateSettings(theme: value),
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text('Pierwszy dzień tygodnia', style: context.text.titleSmall),
        const SizedBox(height: 10),
        SegmentedButton<int>(
          showSelectedIcon: false,
          segments: const [
            ButtonSegment(value: 1, label: Text('Poniedziałek')),
            ButtonSegment(value: 0, label: Text('Niedziela')),
          ],
          selected: {s.weekStartsOn == 0 ? 0 : 1},
          onSelectionChanged: (v) => repo.updateSettings(weekStartsOn: v.first),
        ),
      ],
    );
  }
}

class _LanguageSection extends StatelessWidget {
  const _LanguageSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    return _SectionBody(
      children: [
        for (final e in AppStrings.supportedLocales.entries)
          RadioListTile<String>(
            contentPadding: EdgeInsets.zero,
            value: e.key,
            groupValue: repo.settings.locale,
            title: Text(e.value),
            onChanged: (v) => repo.updateSettings(locale: v),
          ),
        const ListTile(
          contentPadding: EdgeInsets.zero,
          enabled: false,
          leading: Icon(Icons.schedule_rounded),
          title: Text('English, Deutsch…'),
          subtitle: Text('Kolejne języki pojawią się w przyszłych wersjach'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Urządzenia
// ---------------------------------------------------------------------

class _DevicesSection extends StatefulWidget {
  const _DevicesSection();

  @override
  State<_DevicesSection> createState() => _DevicesSectionState();
}

class _DevicesSectionState extends State<_DevicesSection> {
  String? _thisDevice;

  @override
  void initState() {
    super.initState();
    deviceId(newId).then((id) {
      if (mounted) setState(() => _thisDevice = id);
    });
  }

  IconData _icon(String platform) => switch (platform) {
    'android' || 'ios' => Icons.smartphone_rounded,
    'windows' || 'macos' => Icons.laptop_windows_rounded,
    _ => Icons.devices_other_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    return _SectionBody(
      children: [
        const _Hint('Urządzenia, na których zalogowano się na Twoje konto SYNX.'),
        for (final d in repo.devices)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Icon(_icon(d.platform), color: d.id == _thisDevice ? p.gold : null),
              title: Text(d.deviceName ?? d.platform),
              subtitle: Text(
                [
                  if (d.id == _thisDevice) 'To urządzenie',
                  if (d.lastSeenAt != null) 'aktywne ${Dates.ago(d.lastSeenAt!)}',
                  if (d.appVersion != null) 'wersja ${d.appVersion}',
                ].join(' · '),
              ),
              trailing: d.id == _thisDevice
                  ? null
                  : IconButton(
                      tooltip: 'Usuń z listy',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => repo.removeDevice(d),
                    ),
            ),
          ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: SynxColors.danger),
          onPressed: () async {
            final controller = AppScope.read(context);
            final ok = await confirmDialog(context, title: 'Wylogować wszędzie?', confirmLabel: 'Wyloguj wszędzie');
            if (ok) await controller.signOut(everywhere: true);
          },
          icon: const Icon(Icons.phonelink_erase_rounded),
          label: const Text('Wyloguj ze wszystkich urządzeń'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Firma i moduły
// ---------------------------------------------------------------------

const _moduleInfo = <String, (String, IconData)>{
  'calendar': ('Kalendarz', Icons.calendar_month_outlined),
  'tasks': ('Zadania', Icons.check_circle_outline_rounded),
  'projects': ('Projekty', Icons.folder_outlined),
  'notes': ('Notatki', Icons.sticky_note_2_outlined),
  'notifications': ('Powiadomienia', Icons.notifications_none_rounded),
};

const _futureModules = <(String, String, IconData)>[
  ('CRM', 'Klienci, kontakty, historia współpracy, sprzedaż', Icons.handshake_outlined),
  ('Finanse', 'Przychody, wydatki, koszty projektów, podsumowania', Icons.account_balance_wallet_outlined),
  ('Dokumenty', 'Umowy, faktury i pliki firmy w jednym miejscu', Icons.folder_copy_outlined),
  ('Analityka', 'Raporty, wykresy i efektywność', Icons.insights_rounded),
  ('SYNX AI', 'Asystent: podsumowania dnia, planowanie, wyszukiwanie', Icons.auto_awesome_outlined),
];

class _CompanySection extends StatelessWidget {
  const _CompanySection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final ws = repo.workspace;
    final enabled = repo.enabledModules;
    return _SectionBody(
      children: [
        Card(
          child: ListTile(
            leading: Icon(Icons.business_rounded, color: p.gold),
            title: Text(ws?.name ?? '—'),
            subtitle: Text('Twoja rola: ${repo.myRoleLabel}'),
            trailing: repo.canManage
                ? IconButton(
                    tooltip: 'Zmień nazwę',
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () async {
                      final name = await promptText(context, title: 'Nazwa firmy', initial: ws?.name);
                      if (name != null && name.isNotEmpty && context.mounted) {
                        guardedSync(context, () => repo.renameWorkspace(name));
                      }
                    },
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (repo.workspaces.length > 1)
              OutlinedButton.icon(
                icon: const Icon(Icons.swap_horiz_rounded),
                label: const Text('Przełącz firmę'),
                onPressed: () async {
                  final id = await pickOne<String>(
                    context,
                    title: 'Wybierz firmę',
                    selected: repo.workspaceId,
                    options: [
                      for (final w in repo.workspaces) PickOption(w.id, w.name, leading: const Icon(Icons.business_rounded)),
                    ],
                  );
                  if (id != null) repo.setActiveWorkspace(id);
                },
              ),
            if (repo.isOwner && repo.config('signup_mode') == 'own_workspace')
              OutlinedButton.icon(
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('Utwórz nową firmę'),
                onPressed: () async {
                  final name = await promptText(context, title: 'Nowa firma', hint: 'np. SYNX Developing');
                  if (name == null || name.isEmpty || !context.mounted) return;
                  if (await guarded(context, () => repo.createWorkspace(name)) && context.mounted) {
                    showSnack(context, 'Utworzono firmę „$name”');
                  }
                },
              ),
          ],
        ),
        const SizedBox(height: 28),
        Text('Moduły', style: context.text.titleSmall),
        const SizedBox(height: 4),
        _Hint(
          repo.canManage
              ? 'Wyłączony moduł znika z menu u wszystkich członków firmy. Dane zostają zachowane.'
              : 'Modułami zarządza właściciel lub administrator.',
        ),
        for (final e in _moduleInfo.entries)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: Icon(e.value.$2),
            title: Text(e.value.$1),
            value: enabled.contains(e.key),
            onChanged: repo.canManage ? (v) => guardedSync(context, () => repo.setModuleEnabled(e.key, v)) : null,
          ),
        const SizedBox(height: 24),
        Text('Wkrótce', style: context.text.titleSmall),
        const SizedBox(height: 8),
        for (final m in _futureModules)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(m.$3, color: p.textMuted),
            title: Text(m.$1),
            subtitle: Text(m.$2),
            trailing: const Pill(label: 'Wkrótce', color: SynxColors.textSecondary),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Zespół
// ---------------------------------------------------------------------

/// Formularz: stanowisko i rola (zatwierdzenie nowej osoby lub zmiana).
Future<void> showMemberDetailsDialog(BuildContext context, Member m) async {
  final repo = context.repoRead;
  final job = TextEditingController(text: m.jobTitle ?? '');
  var role = m.role;
  final formKey = GlobalKey<FormState>();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(m.approved ? 'Stanowisko i rola' : 'Zatwierdź nową osobę'),
        content: SizedBox(
          width: 440,
          child: Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Avatar(m.name, size: 40),
                    title: Text(m.hasName ? m.displayName! : 'Bez imienia i nazwiska'),
                    subtitle: Text(m.email ?? '', style: ctx.text.labelMedium?.copyWith(color: ctx.synx.gold)),
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: job,
                    autofocus: true,
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Stanowisko', hintText: 'np. Kierownik budowy', counterText: ''),
                    validator: (v) => (v?.trim().isEmpty ?? true) ? 'Wpisz stanowisko' : null,
                  ),
                  if (m.role != WorkspaceRole.owner) ...[
                    const SizedBox(height: 12),
                    for (final r in [WorkspaceRole.admin, WorkspaceRole.member, WorkspaceRole.viewer])
                      RadioListTile<WorkspaceRole>(
                        contentPadding: EdgeInsets.zero,
                        value: r,
                        groupValue: role,
                        onChanged: (v) => setS(() => role = v!),
                        title: Text(S.t.role(r)),
                        subtitle: Text(S.t.roleDescription(r)),
                      ),
                  ],
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t.cancel)),
          FilledButton(
            onPressed: () {
              if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, true);
            },
            child: Text(m.approved ? S.t.save : 'Zatwierdź'),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  final done = await guarded(context, () => repo.setMemberDetails(m, jobTitle: job.text, role: role));
  if (done && context.mounted) showSnack(context, m.approved ? 'Zapisano' : 'Zatwierdzono: ${m.name}');
}

class _TeamSection extends StatelessWidget {
  const _TeamSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final pending = repo.canManage ? repo.pendingMembers : const <Member>[];
    return _SectionBody(
      children: [
        _Hint(
          repo.canManage
              ? 'Nowe osoby same wpisują imię i nazwisko przy rejestracji. Dostęp do danych dostają dopiero, '
                    'gdy je zatwierdzisz i nadasz stanowisko.'
              : 'Role: właściciel, współwłaściciel i administrator zarządzają zespołem, pracownicy pracują na danych, obserwatorzy tylko przeglądają.',
        ),
        if (pending.isNotEmpty) ...[
          Row(
            children: [
              Text('Czekają na zatwierdzenie', style: context.text.titleSmall),
              const SizedBox(width: 8),
              CountPill(pending.length),
            ],
          ),
          const SizedBox(height: 8),
          for (final m in pending)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: const GlowIcon(Icons.hourglass_top_rounded, size: 38, iconSize: 18),
                title: Text(m.hasName ? m.displayName! : (m.email ?? 'Nowa osoba')),
                subtitle: Text(m.hasName ? '${m.email ?? ''} · czeka na zatwierdzenie' : 'Czeka na zatwierdzenie'),
                trailing: Wrap(
                  spacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: 'Odrzuć',
                      icon: const Icon(Icons.close_rounded, color: SynxColors.danger),
                      onPressed: () async {
                        final ok = await confirmDialog(
                          context,
                          title: 'Odrzucić ${m.email ?? 'tę osobę'}?',
                          message: 'Konto nie dostanie dostępu do firmy.',
                        );
                        if (ok && context.mounted) guardedSync(context, () => repo.removeMember(m));
                      },
                    ),
                    FilledButton(onPressed: () => showMemberDetailsDialog(context, m), child: const Text('Zatwierdź')),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 20),
          Text('Zespół', style: context.text.titleSmall),
          const SizedBox(height: 8),
        ],
        for (final m in repo.members)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: Avatar(m.name, size: 38),
              title: Text(m.userId == repo.userId ? '${m.name} (Ty)' : m.name),
              subtitle: Text(
                [
                  if (m.jobTitle != null) m.jobTitle!,
                  repo.roleLabel(m.userId, m.role),
                  if (repo.canManage && m.email != null) m.email!,
                ].join(' · '),
                style: context.text.bodySmall?.copyWith(color: p.textMuted),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (m.role == WorkspaceRole.owner) Pill(label: repo.roleLabel(m.userId, m.role), color: SynxColors.gold),
                  if ((repo.canManage && (m.role != WorkspaceRole.owner || repo.isOwner)) ||
                      (m.userId == repo.userId && m.role != WorkspaceRole.owner))
                    PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'edit') {
                          await showMemberDetailsDialog(context, m);
                        } else if (v == 'remove') {
                          final self = m.userId == repo.userId;
                          final ok = await confirmDialog(
                            context,
                            title: self ? 'Opuścić firmę?' : 'Usunąć ${m.name}?',
                            message: self ? 'Stracisz dostęp do danych tej firmy.' : 'Ta osoba straci dostęp do danych firmy.',
                          );
                          if (ok && context.mounted) guardedSync(context, () => repo.removeMember(m));
                        } else {
                          guardedSync(context, () => repo.changeMemberRole(m, WorkspaceRole.parse(v)));
                        }
                      },
                      itemBuilder: (_) => [
                        if (repo.canManage && (m.role != WorkspaceRole.owner || repo.isOwner))
                          const PopupMenuItem(value: 'edit', child: Text('Stanowisko i rola')),
                        if (repo.canManage && m.role != WorkspaceRole.owner)
                          for (final r in [WorkspaceRole.admin, WorkspaceRole.member, WorkspaceRole.viewer])
                            CheckedPopupMenuItem(value: r.db, checked: m.role == r, child: Text(S.t.role(r))),
                        if (m.role != WorkspaceRole.owner && (repo.canManage || m.userId == repo.userId))
                          PopupMenuItem(
                            value: 'remove',
                            child: Text(
                              m.userId == repo.userId ? 'Opuść firmę' : 'Usuń z firmy',
                              style: const TextStyle(color: SynxColors.danger),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Kategorie i tagi
// ---------------------------------------------------------------------

class _CategoriesSection extends StatelessWidget {
  const _CategoriesSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    return _SectionBody(
      children: [
        for (final scope in CategoryScope.values) ...[
          Row(
            children: [
              Expanded(child: Text('Kategorie: ${S.t.categoryScope(scope)}', style: context.text.titleSmall)),
              if (repo.canWrite)
                TextButton.icon(
                  onPressed: () => showCategoryDialog(context, scope),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: Text(S.t.add),
                ),
            ],
          ),
          if (repo.categories(scope).isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('Brak', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
            ),
          for (final c in repo.categories(scope))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: ColorDot(SynxColors.fromHex(c.color), size: 14),
              title: Text(c.name),
              trailing: repo.canWrite
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.edit_outlined, size: 20),
                          tooltip: S.t.edit,
                          onPressed: () => showCategoryDialog(context, scope, existing: c),
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, size: 20),
                          tooltip: S.t.delete,
                          onPressed: () async {
                            if (await confirmDialog(
                                  context,
                                  title: 'Usunąć kategorię „${c.name}”?',
                                  message: 'Elementy pozostaną, ale bez kategorii.',
                                ) &&
                                context.mounted) {
                              guardedSync(context, () => repo.deleteCategory(c.id));
                            }
                          },
                        ),
                      ],
                    )
                  : null,
            ),
          const SizedBox(height: 16),
        ],
        Text(S.t.tags, style: context.text.titleSmall),
        const SizedBox(height: 10),
        if (repo.tags.isEmpty)
          Text('Tagi dodasz w formularzu zadania lub notatki.', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in repo.tags)
              TagChip(
                t,
                onDeleted: repo.canWrite
                    ? () async {
                        if (await confirmDialog(context, title: 'Usunąć tag #${t.name}?') && context.mounted) {
                          guardedSync(context, () => repo.deleteTag(t.id));
                        }
                      }
                    : null,
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// O aplikacji / aktualizacje / synchronizacja
// ---------------------------------------------------------------------

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final latest = repo.config('latest_version');
    final minVersion = repo.config('min_version');
    final url = repo.config('download_url');
    final notes = repo.config('release_notes');
    final hasUpdate = latest != null && compareVersions(latest, AppInfo.version) > 0;
    final mustUpdate = minVersion != null && compareVersions(minVersion, AppInfo.version) > 0;
    final sync = repo.sync;
    final statusText = switch (sync.status) {
      SyncStatus.offline => 'Brak połączenia',
      SyncStatus.syncing => 'Synchronizacja…',
      SyncStatus.idle => 'Zsynchronizowano${sync.lastSyncedAt != null ? ' ${Dates.ago(sync.lastSyncedAt!)}' : ''}',
    };

    return _SectionBody(
      children: [
        const Center(child: SynxLogo(size: 48, vertical: true)),
        const SizedBox(height: 12),
        Center(
          child: Text('Wersja ${AppInfo.version}', style: context.text.bodyMedium?.copyWith(color: p.textMuted)),
        ),
        const SizedBox(height: 24),
        Card(
          child: ListTile(
            leading: Icon(
              hasUpdate ? Icons.system_update_rounded : Icons.verified_outlined,
              color: hasUpdate ? p.gold : SynxColors.success,
            ),
            title: Text(
              mustUpdate
                  ? 'Wymagana aktualizacja do $latest'
                  : (hasUpdate ? 'Dostępna nowa wersja $latest' : 'Masz najnowszą wersję'),
            ),
            subtitle: hasUpdate && notes != null ? Text(notes) : null,
            trailing: hasUpdate && url != null && url.isNotEmpty
                ? FilledButton(
                    onPressed: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
                    child: const Text('Pobierz'),
                  )
                : null,
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: ListTile(
            leading: Icon(sync.isOffline ? Icons.cloud_off_rounded : Icons.cloud_done_outlined),
            title: Text(statusText),
            subtitle: Text(
              repo.store.outbox.isEmpty
                  ? 'Wszystkie zmiany zapisane na serwerze'
                  : '${repo.store.outbox.length} zmian czeka na wysłanie',
            ),
            trailing: TextButton(onPressed: () => sync.syncNow(), child: const Text('Synchronizuj')),
          ),
        ),
        if (sync.errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Ostatnie odrzucone zmiany', style: context.text.titleSmall),
          for (final e in sync.errors.reversed.take(5))
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.error_outline_rounded, color: SynxColors.danger),
              title: Text(e.message),
              subtitle: Text('${e.table} · ${Dates.ago(e.at)}'),
            ),
        ],
        const SizedBox(height: 16),
        _Hint('Środowisko: ${Env.environment} · ${Uri.tryParse(Env.supabaseUrl)?.host ?? ''}'),
      ],
    );
  }
}
