import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';

/// Finanse firmy: przychody, wydatki, koszty projektów i podsumowania.
/// Widoczne tylko dla właściciela, współwłaściciela i administratora.
class FinancePage extends StatefulWidget {
  const FinancePage({super.key});

  @override
  State<FinancePage> createState() => _FinancePageState();
}

enum _Range { month, year }

enum _View { list, categories, projects }

class _FinancePageState extends State<FinancePage> {
  late DateTime _month;
  _Range _range = _Range.month;
  _View _view = _View.list;

  @override
  void initState() {
    super.initState();
    final n = DateTime.now();
    _month = DateTime(n.year, n.month);
  }

  void _shift(int dir) => setState(() {
    _month = _range == _Range.month ? DateTime(_month.year, _month.month + dir) : DateTime(_month.year + dir, _month.month);
  });

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final pad = pagePadding(context);

    if (!repo.canManage) {
      return const Center(
        child: EmptyState(
          icon: Icons.lock_outline_rounded,
          title: 'Finanse są dostępne dla właściciela',
          message: 'Przychody i wydatki firmy widzą tylko właściciel, współwłaściciel i administrator.',
        ),
      );
    }

    final from = _range == _Range.month ? _month : DateTime(_month.year);
    final to = _range == _Range.month ? DateTime(_month.year, _month.month + 1) : DateTime(_month.year + 1);
    final all = repo.financeEntries;
    final entries = all.where((e) => !e.date.isBefore(from) && e.date.isBefore(to)).toList();
    final income = entries.where((e) => e.income).fold(0.0, (s, e) => s + e.amount);
    final expense = entries.where((e) => !e.income).fold(0.0, (s, e) => s + e.amount);
    final now = DateTime.now();
    final unpaid = all.where((e) => !e.paid).toList()..sort((a, b) => (a.dueOn ?? a.date).compareTo(b.dueOn ?? b.date));
    final unpaidIn = unpaid.where((e) => e.income).fold(0.0, (s, e) => s + e.amount);
    final unpaidOut = unpaid.where((e) => !e.income).fold(0.0, (s, e) => s + e.amount);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'finance-add',
        onPressed: () => showFinanceEditor(context),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Dodaj'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(pad, 16, pad, 140),
        children: [
          const PageTitle(title: 'Finanse', subtitle: 'Przychody, wydatki i koszty projektów'),
          const SizedBox(height: 12),
          Row(
            children: [
              IconButton(onPressed: () => _shift(-1), icon: const Icon(Icons.chevron_left_rounded)),
              Expanded(
                child: Text(
                  _range == _Range.month ? Dates.monthYear(_month) : 'Rok ${_month.year}',
                  textAlign: TextAlign.center,
                  style: context.text.titleMedium,
                ),
              ),
              IconButton(onPressed: () => _shift(1), icon: const Icon(Icons.chevron_right_rounded)),
            ],
          ),
          Center(
            child: SegmentedButton<_Range>(
              segments: const [
                ButtonSegment(value: _Range.month, label: Text('Miesiąc')),
                ButtonSegment(value: _Range.year, label: Text('Rok')),
              ],
              selected: {_range},
              onSelectionChanged: (v) => setState(() => _range = v.first),
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, c) {
              final cards = [
                _SumCard(label: 'Przychody', value: income, color: SynxColors.success, icon: Icons.south_west_rounded),
                _SumCard(label: 'Wydatki', value: expense, color: SynxColors.danger, icon: Icons.north_east_rounded),
                _SumCard(
                  label: 'Bilans',
                  value: income - expense,
                  color: p.gold,
                  icon: Icons.account_balance_wallet_outlined,
                  sign: true,
                ),
              ];
              if (c.maxWidth < 560) {
                return Column(
                  children: [for (final card in cards) Padding(padding: const EdgeInsets.only(bottom: 10), child: card)],
                );
              }
              return Row(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: cards[i])],
                ],
              );
            },
          ),
          if (unpaid.isNotEmpty) ...[
            const SizedBox(height: 16),
            SynxCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.schedule_rounded, color: p.gold, size: 20),
                      const SizedBox(width: 8),
                      Text('Do rozliczenia', style: context.text.titleSmall),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (unpaidIn > 0) Text('Do otrzymania: ${formatMoney(unpaidIn)}', style: context.text.bodyMedium),
                  if (unpaidOut > 0) Text('Do zapłaty: ${formatMoney(unpaidOut)}', style: context.text.bodyMedium),
                  const SizedBox(height: 6),
                  for (final e in unpaid.take(5)) _EntryTile(entry: e, now: now, compact: true),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          SegmentedButton<_View>(
            segments: const [
              ButtonSegment(value: _View.list, label: Text('Lista'), icon: Icon(Icons.list_rounded)),
              ButtonSegment(value: _View.categories, label: Text('Kategorie'), icon: Icon(Icons.pie_chart_outline_rounded)),
              ButtonSegment(value: _View.projects, label: Text('Projekty'), icon: Icon(Icons.folder_outlined)),
            ],
            selected: {_view},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _view = v.first),
          ),
          const SizedBox(height: 12),
          if (entries.isEmpty)
            const EmptyState(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Brak wpisów w tym okresie',
              message: 'Dodaj pierwszy przychód albo wydatek przyciskiem „Dodaj”.',
              compact: true,
            )
          else
            ...switch (_view) {
              _View.list => _list(entries, now),
              _View.categories => _categories(context, entries),
              _View.projects => _projects(context, entries),
            },
        ],
      ),
    );
  }

  List<Widget> _list(List<FinanceEntry> entries, DateTime now) {
    final byDay = <DateTime, List<FinanceEntry>>{};
    for (final e in entries) {
      byDay.putIfAbsent(Dates.dayStart(e.date), () => []).add(e);
    }
    final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final d in days) ...[
        Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 4),
          child: Text(Dates.weekdayLong(d), style: context.text.labelLarge?.copyWith(color: context.synx.textMuted)),
        ),
        for (final e in byDay[d]!) _EntryTile(entry: e, now: now),
      ],
    ];
  }

  List<Widget> _categories(BuildContext context, List<FinanceEntry> entries) {
    Widget block(String title, bool income, Color color) {
      final sums = <String, double>{};
      for (final e in entries.where((e) => e.income == income)) {
        final k = e.category ?? 'Bez kategorii';
        sums[k] = (sums[k] ?? 0) + e.amount;
      }
      if (sums.isEmpty) return const SizedBox.shrink();
      final total = sums.values.fold(0.0, (a, b) => a + b);
      final sorted = sums.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: SynxCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: context.text.titleSmall),
              const SizedBox(height: 10),
              for (final s in sorted) _Bar(label: s.key, value: s.value, share: s.value / total, color: color),
            ],
          ),
        ),
      );
    }

    return [
      block('Wydatki według kategorii', false, SynxColors.danger),
      block('Przychody według kategorii', true, SynxColors.success),
    ];
  }

  List<Widget> _projects(BuildContext context, List<FinanceEntry> entries) {
    final repo = context.repo;
    final byProject = <String?, (double, double)>{};
    for (final e in entries) {
      final cur = byProject[e.projectId] ?? (0, 0);
      byProject[e.projectId] = e.income ? (cur.$1 + e.amount, cur.$2) : (cur.$1, cur.$2 + e.amount);
    }
    final keys = byProject.keys.toList()
      ..sort((a, b) => (byProject[b]!.$2 + byProject[b]!.$1).compareTo(byProject[a]!.$2 + byProject[a]!.$1));
    return [
      for (final k in keys)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: Icon(k == null ? Icons.folder_off_outlined : Icons.folder_outlined, color: context.synx.gold),
            title: Text(k == null ? 'Bez projektu' : (repo.project(k)?.name ?? 'Usunięty projekt')),
            subtitle: Text(
              'Przychody ${formatMoney(byProject[k]!.$1)} · Koszty ${formatMoney(byProject[k]!.$2)}',
              style: context.text.bodySmall,
            ),
            trailing: Text(
              formatMoney(byProject[k]!.$1 - byProject[k]!.$2, sign: true),
              style: context.text.titleSmall?.copyWith(
                color: byProject[k]!.$1 - byProject[k]!.$2 >= 0 ? SynxColors.success : SynxColors.danger,
              ),
            ),
          ),
        ),
    ];
  }
}

class _SumCard extends StatelessWidget {
  const _SumCard({required this.label, required this.value, required this.color, required this.icon, this.sign = false});
  final String label;
  final double value;
  final Color color;
  final IconData icon;
  final bool sign;

  @override
  Widget build(BuildContext context) => SynxCard(
    child: Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: color, size: 20),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: context.text.bodySmall?.copyWith(color: context.synx.textMuted)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  formatMoney(value, sign: sign),
                  style: context.text.titleLarge?.copyWith(color: color),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Bar extends StatelessWidget {
  const _Bar({required this.label, required this.value, required this.share, required this.color});
  final String label;
  final double value;
  final double share;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: context.text.bodyMedium)),
            Text('${formatMoney(value)} · ${(share * 100).round()}%', style: context.text.labelMedium),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: share,
            minHeight: 6,
            color: color,
            backgroundColor: color.withValues(alpha: 0.12),
          ),
        ),
      ],
    ),
  );
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.now, this.compact = false});
  final FinanceEntry entry;
  final DateTime now;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final color = entry.income ? SynxColors.success : SynxColors.danger;
    final project = entry.projectId == null ? null : repo.project(entry.projectId!);
    final info = [
      if (compact) Dates.numeric(entry.date),
      if (entry.category != null) entry.category!,
      if (entry.counterparty != null) entry.counterparty!,
      if (project != null) project.name,
      if (!entry.paid)
        entry.dueOn == null
            ? (entry.income ? 'nieopłacone' : 'do zapłaty')
            : '${entry.isOverdue(now) ? 'po terminie' : 'termin'} ${Dates.numeric(entry.dueOn!)}',
    ].join(' · ');
    final tile = ListTile(
      contentPadding: compact ? EdgeInsets.zero : null,
      leading: Icon(entry.income ? Icons.south_west_rounded : Icons.north_east_rounded, color: color),
      title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: info.isEmpty
          ? null
          : Text(
              info,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: context.text.bodySmall?.copyWith(color: entry.isOverdue(now) ? SynxColors.danger : p.textMuted),
            ),
      trailing: Text(formatMoney(entry.signed, sign: true), style: context.text.titleSmall?.copyWith(color: color)),
      onTap: () => showFinanceEditor(context, entry: entry),
    );
    return compact ? tile : Card(margin: const EdgeInsets.only(bottom: 6), child: tile);
  }
}

/// Dodanie / edycja przychodu lub wydatku.
Future<void> showFinanceEditor(BuildContext context, {FinanceEntry? entry}) async {
  final repo = context.repoRead;
  var income = entry?.income ?? false;
  var date = entry?.date ?? DateTime.now();
  var paid = entry?.paid ?? true;
  DateTime? dueOn = entry?.dueOn;
  String? projectId = entry?.projectId;
  final amount = TextEditingController(
    text: entry == null ? '' : formatMoney(entry.amount).replaceAll(' zł', '').replaceAll('\u00a0', ''),
  );
  final title = TextEditingController(text: entry?.title ?? '');
  final category = TextEditingController(text: entry?.category ?? '');
  final counterparty = TextEditingController(text: entry?.counterparty ?? '');
  final note = TextEditingController(text: entry?.note ?? '');
  final formKey = GlobalKey<FormState>();

  final result = await showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final suggestions = repo.financeCategories(income: income).take(8).toList();
        final project = projectId == null ? null : repo.project(projectId!);
        return AlertDialog(
          title: Text(entry == null ? 'Nowy wpis' : 'Edytuj wpis'),
          content: SizedBox(
            width: 460,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: false, label: Text('Wydatek'), icon: Icon(Icons.north_east_rounded)),
                        ButtonSegment(value: true, label: Text('Przychód'), icon: Icon(Icons.south_west_rounded)),
                      ],
                      selected: {income},
                      onSelectionChanged: (v) => setS(() => income = v.first),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: amount,
                      autofocus: entry == null,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Kwota', suffixText: 'zł', hintText: 'np. 1250,00'),
                      validator: (v) => parseMoney(v ?? '') == null ? 'Wpisz poprawną kwotę' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: title,
                      maxLength: 200,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(
                        labelText: 'Tytuł',
                        hintText: income ? 'np. Faktura 12/2026' : 'np. Materiały budowlane',
                        counterText: '',
                      ),
                      validator: (v) => (v?.trim().isEmpty ?? true) ? 'Wpisz tytuł' : null,
                    ),
                    const SizedBox(height: 12),
                    PickerField(
                      label: 'Data',
                      icon: Icons.calendar_today_outlined,
                      value: Dates.weekdayLong(date),
                      onTap: () async {
                        final d = await pickDate(ctx, initial: date);
                        if (d != null) setS(() => date = d);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: category,
                      maxLength: 60,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(labelText: 'Kategoria (opcjonalnie)', counterText: ''),
                    ),
                    if (suggestions.isNotEmpty)
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final s in suggestions) ActionChip(label: Text(s), onPressed: () => setS(() => category.text = s)),
                        ],
                      ),
                    const SizedBox(height: 12),
                    PickerField(
                      label: 'Projekt (opcjonalnie)',
                      icon: Icons.folder_outlined,
                      value: project?.name,
                      onClear: () => setS(() => projectId = null),
                      onTap: () async {
                        final id = await pickProject(ctx, projectId);
                        if (id != null) setS(() => projectId = id.isEmpty ? null : id);
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: counterparty,
                      maxLength: 120,
                      decoration: InputDecoration(
                        labelText: income ? 'Od kogo / klient (opcjonalnie)' : 'Komu / dostawca (opcjonalnie)',
                        counterText: '',
                      ),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(income ? 'Pieniądze otrzymane' : 'Zapłacone'),
                      value: paid,
                      onChanged: (v) => setS(() => paid = v),
                    ),
                    if (!paid)
                      PickerField(
                        label: 'Termin płatności (opcjonalnie)',
                        icon: Icons.event_outlined,
                        value: dueOn == null ? null : Dates.weekdayLong(dueOn!),
                        onClear: () => setS(() => dueOn = null),
                        onTap: () async {
                          final d = await pickDate(ctx, initial: dueOn ?? date);
                          if (d != null) setS(() => dueOn = d);
                        },
                      ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: note,
                      maxLength: 1000,
                      maxLines: 3,
                      minLines: 1,
                      decoration: const InputDecoration(labelText: 'Notatka (opcjonalnie)', counterText: ''),
                    ),
                  ],
                ),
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
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) Navigator.pop(ctx, 'save');
              },
              child: const Text('Zapisz'),
            ),
          ],
        );
      },
    ),
  );
  if (!context.mounted || result == null) return;
  if (result == 'delete') {
    if (await confirmDialog(context, title: 'Usunąć „${entry!.title}”?') && context.mounted) {
      guardedSync(context, () => repo.deleteFinance(entry));
    }
    return;
  }
  final value = parseMoney(amount.text)!;
  if (guardedSync(
    context,
    () => repo.saveFinance(
      id: entry?.id,
      income: income,
      amount: value,
      date: date,
      title: title.text,
      category: category.text,
      projectId: projectId,
      counterparty: counterparty.text,
      paid: paid,
      dueOn: dueOn,
      note: note.text,
    ),
  )) {
    showSnack(context, '${income ? 'Przychód' : 'Wydatek'} ${formatMoney(value)} zapisany');
  }
}
