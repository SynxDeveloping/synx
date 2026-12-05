import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/sync/sync_service.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../core/utils/dates.dart';
import 'premium.dart';

// ---------------------------------------------------------------------
// Układ
// ---------------------------------------------------------------------

/// Szeroki ekran (komputer, tablet poziomo) — inny układ niż na telefonie.
bool isWide(BuildContext context) => MediaQuery.sizeOf(context).width >= 900;
bool isMedium(BuildContext context) => MediaQuery.sizeOf(context).width >= 600;

/// Ogranicza szerokość treści na dużych ekranach.
class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.max = 1200});
  final Widget child;
  final double max;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: max),
      child: child,
    ),
  );
}

double pagePadding(BuildContext context) => isWide(context) ? 32 : 16;

// ---------------------------------------------------------------------
// Karty i nagłówki
// ---------------------------------------------------------------------

class SynxCard extends StatelessWidget {
  const SynxCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(18),
    this.onTap,
    this.highlight = false,
    this.color,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final bool highlight;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      PremiumSurface(padding: padding, onTap: onTap, highlight: highlight, color: color, child: child);
}

class SectionHeader extends StatelessWidget {
  const SectionHeader(this.title, {super.key, this.action, this.onAction, this.count, this.icon});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  final int? count;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          if (icon != null) ...[GlowIcon(icon!, size: 32, iconSize: 17), const SizedBox(width: 12)],
          Flexible(
            child: Text(
              title,
              style: context.text.titleMedium?.copyWith(fontFamily: 'Manrope', fontWeight: FontWeight.w700, letterSpacing: 0.1),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (count != null) ...[const SizedBox(width: 8), CountPill(count!)],
          const Spacer(),
          if (action != null)
            TextButton(
              onPressed: onAction,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [Text(action!), const SizedBox(width: 2), const Icon(Icons.chevron_right_rounded, size: 18)],
              ),
            ),
        ],
      ),
    );
  }
}

class CountPill extends StatelessWidget {
  const CountPill(this.count, {super.key, this.accent = false});
  final int count;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent ? null : p.panel,
        gradient: accent ? SynxGradients.goldSoft : null,
        borderRadius: BorderRadius.circular(999),
        boxShadow: accent ? [BoxShadow(color: p.gold.withValues(alpha: 0.35), blurRadius: 10, spreadRadius: -2)] : null,
      ),
      child: Text(
        '$count',
        style: context.text.labelSmall?.copyWith(
          color: accent ? SynxColors.background : p.textMuted,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.compact = false,
  });
  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 24, vertical: compact ? 20 : 48),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            GlowIcon(icon, size: compact ? 52 : 72),
            SizedBox(height: compact ? 14 : 20),
            Text(
              title,
              style: context.text.titleMedium?.copyWith(fontFamily: 'Manrope', fontWeight: FontWeight.w700),
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 360),
                child: Text(
                  message!,
                  style: context.text.bodyMedium?.copyWith(color: p.textMuted),
                  textAlign: TextAlign.center,
                ),
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              GoldButton(onPressed: onAction, icon: Icons.add_rounded, label: actionLabel!, height: 46),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------
// Odznaki i drobne elementy
// ---------------------------------------------------------------------

Color priorityColor(Priority p) => switch (p) {
  Priority.low => SynxColors.textSecondary,
  Priority.medium => SynxColors.info,
  Priority.high => SynxColors.warning,
  Priority.urgent => SynxColors.danger,
};

Color taskStatusColor(TaskStatus s, SynxPalette p) => switch (s) {
  TaskStatus.todo => p.textMuted,
  TaskStatus.inProgress => SynxColors.info,
  TaskStatus.done => SynxColors.success,
};

Color projectStatusColor(ProjectStatus s) => switch (s) {
  ProjectStatus.planned => SynxColors.textSecondary,
  ProjectStatus.active => SynxColors.gold,
  ProjectStatus.onHold => SynxColors.warning,
  ProjectStatus.completed => SynxColors.success,
  ProjectStatus.cancelled => SynxColors.danger,
};

class Pill extends StatelessWidget {
  const Pill({super.key, required this.label, required this.color, this.icon, this.filled = false});
  final String label;
  final Color color;
  final IconData? icon;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: filled ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[Icon(icon, size: 13, color: color), const SizedBox(width: 4)],
          Text(
            label,
            style: context.text.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600),
          ),
        ],
      ),
    );
  }
}

class PriorityPill extends StatelessWidget {
  const PriorityPill(this.priority, {super.key});
  final Priority priority;

  @override
  Widget build(BuildContext context) => Pill(
    label: S.t.priorityLabel(priority),
    color: priorityColor(priority),
    icon: priority == Priority.urgent ? Icons.priority_high_rounded : Icons.flag_outlined,
  );
}

class ColorDot extends StatelessWidget {
  const ColorDot(this.color, {super.key, this.size = 10});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

class TagChip extends StatelessWidget {
  const TagChip(this.tag, {super.key, this.onDeleted});
  final Tag tag;
  final VoidCallback? onDeleted;

  @override
  Widget build(BuildContext context) {
    final c = SynxColors.fromHex(tag.color);
    return Container(
      padding: EdgeInsets.only(left: 8, right: onDeleted == null ? 9 : 2, top: 3, bottom: 3),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: c.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('#${tag.name}', style: context.text.labelSmall?.copyWith(color: c)),
          if (onDeleted != null)
            InkWell(
              onTap: onDeleted,
              borderRadius: BorderRadius.circular(99),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(Icons.close_rounded, size: 14, color: c),
              ),
            ),
        ],
      ),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 32});
  final String name;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final parts = name.trim().split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.length == 1 ? parts.first.substring(0, 1) : parts.first.substring(0, 1) + parts.last.substring(0, 1))
              .toUpperCase();
    // Złoty pierścień + ciemne wnętrze z inicjałami w złocie
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size > 40 ? 2 : 1.4),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SynxGradients.gold,
        boxShadow: [BoxShadow(color: p.gold.withValues(alpha: 0.25), blurRadius: size * 0.4, spreadRadius: -size * 0.1)],
      ),
      child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(shape: BoxShape.circle, color: p.card),
        child: GoldText(
          initials,
          style: TextStyle(fontFamily: 'Manrope', fontWeight: FontWeight.w800, fontSize: size * 0.36, height: 1),
        ),
      ),
    );
  }
}

class GoldProgress extends StatelessWidget {
  const GoldProgress(this.value, {super.key, this.height = 6});
  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 800),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) => Container(
        height: height,
        decoration: BoxDecoration(color: p.panel, borderRadius: BorderRadius.circular(height)),
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height),
              gradient: v >= 1 ? const LinearGradient(colors: [Color(0xFF8FD3A8), SynxColors.success]) : SynxGradients.goldSoft,
              boxShadow: [
                BoxShadow(color: (v >= 1 ? SynxColors.success : p.gold).withValues(alpha: 0.45), blurRadius: 8, spreadRadius: -1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Termin z kolorem: czerwony gdy minął, złoty gdy dziś.
class DueLabel extends StatelessWidget {
  const DueLabel(this.due, {super.key, this.done = false, this.withTime = true});
  final DateTime due;
  final bool done;
  final bool withTime;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final now = DateTime.now();
    final overdue = !done && due.isBefore(now) && !(Dates.isToday(due) && due.hour == 0 && due.minute == 0);
    final today = Dates.isToday(due);
    final color = done ? p.textMuted : (overdue ? SynxColors.danger : (today ? p.gold : p.textMuted));
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(overdue ? Icons.error_outline_rounded : Icons.schedule_rounded, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          Dates.relative(due, withTime: withTime),
          style: context.text.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Pasek stanu synchronizacji
// ---------------------------------------------------------------------

class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final offline = repo.sync.status == SyncStatus.offline;
    final pending = repo.store.outbox.length;
    final p = context.synx;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      child: offline
          ? Container(
              width: double.infinity,
              color: SynxColors.warning.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off_rounded, size: 16, color: SynxColors.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      pending > 0
                          ? '${S.t.offline} (${plural(pending, '1 zmiana', '$pending zmiany', '$pending zmian')} w kolejce)'
                          : S.t.offline,
                      style: context.text.labelMedium?.copyWith(color: p.text),
                    ),
                  ),
                  TextButton(onPressed: () => repo.sync.syncNow(), child: Text(S.t.retry)),
                ],
              ),
            )
          : const SizedBox(width: double.infinity),
    );
  }
}

// ---------------------------------------------------------------------
// Komunikaty i okna
// ---------------------------------------------------------------------

void showSnack(BuildContext context, String message, {String? actionLabel, VoidCallback? onAction, bool error = false}) {
  final m = ScaffoldMessenger.maybeOf(context);
  if (m == null) return;
  m.hideCurrentSnackBar();
  m.showSnackBar(
    SnackBar(
      content: Row(
        children: [
          Icon(
            error ? Icons.error_outline_rounded : Icons.check_circle_outline_rounded,
            size: 18,
            color: error ? SynxColors.danger : SynxColors.gold,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
      action: actionLabel == null ? null : SnackBarAction(label: actionLabel, onPressed: onAction ?? () {}),
      duration: Duration(seconds: actionLabel == null ? 3 : 5),
      width: isWide(context) ? 480 : null,
    ),
  );
}

/// Wykonuje akcję i pokazuje czytelny komunikat, jeśli się nie uda.
Future<bool> guarded(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } on SynxException catch (e) {
    if (context.mounted) showSnack(context, e.message, error: true);
  } catch (e) {
    if (context.mounted) showSnack(context, 'Wystąpił błąd: $e', error: true);
  }
  return false;
}

bool guardedSync(BuildContext context, void Function() action) {
  try {
    action();
    return true;
  } on SynxException catch (e) {
    showSnack(context, e.message, error: true);
  } catch (e) {
    showSnack(context, 'Wystąpił błąd: $e', error: true);
  }
  return false;
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  String? message,
  String? confirmLabel,
  bool destructive = true,
}) async {
  final res = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message, style: ctx.text.bodyMedium?.copyWith(color: ctx.synx.textMuted)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(S.t.cancel)),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: SynxColors.danger, foregroundColor: Colors.white) : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel ?? S.t.delete),
        ),
      ],
    ),
  );
  return res ?? false;
}

Future<String?> promptText(BuildContext context, {required String title, String? initial, String? hint, String? label}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 400,
        child: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: InputDecoration(hintText: hint, labelText: label),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(S.t.cancel)),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: Text(S.t.save)),
      ],
    ),
  );
}

/// Ekran formularza/szczegółów na tle z poświatami (przezroczysty Scaffold i pasek).
Widget premiumPage(BuildContext context, Widget child) {
  final theme = Theme.of(context);
  return AmbientBackground(
    intensity: 0.7,
    child: Theme(
      data: theme.copyWith(
        scaffoldBackgroundColor: Colors.transparent,
        appBarTheme: theme.appBarTheme.copyWith(backgroundColor: Colors.transparent),
      ),
      child: child,
    ),
  );
}

/// Otwiera formularz: na telefonie jako pełny ekran, na komputerze jako okno.
Future<T?> openForm<T>(BuildContext context, Widget form) {
  if (isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 820),
          child: ClipRRect(borderRadius: BorderRadius.circular(SynxTheme.radius + 4), child: premiumPage(ctx, form)),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(builder: (ctx) => premiumPage(ctx, form), fullscreenDialog: true));
}

/// Otwiera szczegóły: na telefonie nowy ekran, na komputerze szerokie okno.
Future<T?> openDetail<T>(BuildContext context, Widget page) {
  if (isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => Dialog(
        insetPadding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760, maxHeight: 900),
          child: ClipRRect(borderRadius: BorderRadius.circular(SynxTheme.radius + 4), child: premiumPage(ctx, page)),
        ),
      ),
    );
  }
  return Navigator.of(context).push<T>(MaterialPageRoute(builder: (ctx) => premiumPage(ctx, page)));
}

/// Wybór z listy (arkusz od dołu na telefonie, okno na komputerze).
class PickOption<T> {
  const PickOption(this.value, this.label, {this.leading, this.subtitle});
  final T value;
  final String label;
  final Widget? leading;
  final String? subtitle;
}

Future<T?> pickOne<T>(BuildContext context, {required String title, required List<PickOption<T>> options, T? selected}) {
  Widget list(BuildContext ctx) => ListView(
    shrinkWrap: true,
    padding: const EdgeInsets.only(bottom: 16),
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
        child: Text(title, style: ctx.text.titleMedium),
      ),
      for (final o in options)
        ListTile(
          leading: o.leading,
          title: Text(o.label),
          subtitle: o.subtitle == null ? null : Text(o.subtitle!),
          trailing: o.value == selected ? Icon(Icons.check_rounded, color: ctx.synx.gold) : null,
          onTap: () => Navigator.pop(ctx, o.value),
        ),
    ],
  );
  if (isWide(context)) {
    return showDialog<T>(
      context: context,
      builder: (ctx) => Dialog(
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420, maxHeight: 560), child: list(ctx)),
      ),
    );
  }
  return showModalBottomSheet<T>(context: context, isScrollControlled: true, builder: list);
}

// ---------------------------------------------------------------------
// Wybór daty i godziny
// ---------------------------------------------------------------------

Future<DateTime?> pickDate(BuildContext context, {DateTime? initial, DateTime? first}) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: initial ?? now,
    firstDate: first ?? DateTime(now.year - 5),
    lastDate: DateTime(now.year + 10),
    locale: const Locale('pl'),
  );
}

Future<TimeOfDay?> pickTime(BuildContext context, {TimeOfDay? initial}) => showTimePicker(
  context: context,
  initialTime: initial ?? const TimeOfDay(hour: 9, minute: 0),
  builder: (ctx, child) => MediaQuery(data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true), child: child!),
);

/// Pole formularza wyglądające jak input, otwierające wybór po kliknięciu.
class PickerField extends StatelessWidget {
  const PickerField({super.key, required this.label, required this.value, required this.onTap, this.icon, this.onClear});
  final String label;
  final String? value;
  final VoidCallback onTap;
  final IconData? icon;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: icon == null ? null : Icon(icon, size: 20),
          suffixIcon: value != null && onClear != null
              ? IconButton(icon: const Icon(Icons.close_rounded, size: 18), onPressed: onClear, tooltip: 'Wyczyść')
              : const Icon(Icons.expand_more_rounded),
        ),
        isEmpty: value == null,
        child: Text(
          value ?? '',
          style: context.text.bodyLarge?.copyWith(color: p.text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    );
  }
}

/// Wybór priorytetu jako cztery przyciski.
class PrioritySelector extends StatelessWidget {
  const PrioritySelector({super.key, required this.value, required this.onChanged});
  final Priority value;
  final ValueChanged<Priority> onChanged;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final pr in Priority.values)
          ChoiceChip(
            label: Text(S.t.priorityLabel(pr)),
            avatar: ColorDot(priorityColor(pr), size: 8),
            selected: value == pr,
            onSelected: (_) => onChanged(pr),
          ),
      ],
    );
  }
}

class PageTitle extends StatelessWidget {
  const PageTitle({super.key, required this.title, this.subtitle, this.actions = const []});
  final String title;
  final String? subtitle;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final wide = isWide(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(pagePadding(context), wide ? 32 : 14, pagePadding(context) - 4, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: FadeSlideIn(
              offset: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: (wide ? context.text.headlineMedium : context.text.headlineSmall)?.copyWith(letterSpacing: -0.4),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const GoldAccentLine(),
                      if (subtitle != null) ...[
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            subtitle!,
                            style: context.text.bodyMedium?.copyWith(color: p.textMuted),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

/// Obramowanie wizualne "tylko do odczytu".
class ReadOnlyNotice extends StatelessWidget {
  const ReadOnlyNotice({super.key});

  @override
  Widget build(BuildContext context) {
    if (context.repo.canWrite) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(color: context.synx.panel, borderRadius: BorderRadius.circular(SynxTheme.radiusSmall)),
      child: Row(
        children: [
          Icon(Icons.visibility_outlined, size: 18, color: context.synx.textMuted),
          const SizedBox(width: 10),
          Expanded(child: Text(S.t.readOnly, style: context.text.labelMedium)),
        ],
      ),
    );
  }
}
