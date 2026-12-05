import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../navigation.dart';
import 'note_editor.dart';

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  String _query = '';
  String? _categoryId;
  String? _tagId;
  String? _selectedId; // na komputerze: notatka otwarta obok listy
  bool _creating = false;

  List<Note> _filtered() {
    final repo = context.repo;
    final q = _query.trim().toLowerCase();
    return repo.notes.where((n) {
      if (_categoryId != null && n.categoryId != _categoryId) return false;
      if (_tagId != null && !repo.noteTagIds(n.id).contains(_tagId)) return false;
      if (q.isNotEmpty && !n.title.toLowerCase().contains(q) && !n.content.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  void _open(Note n) {
    if (isWide(context)) {
      setState(() {
        _selectedId = n.id;
        _creating = false;
      });
    } else {
      openNoteEditor(context, note: n);
    }
  }

  void _new() {
    if (isWide(context)) {
      setState(() {
        _selectedId = null;
        _creating = true;
      });
    } else {
      openNoteEditor(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final wide = isWide(context);
    final notes = _filtered();
    final cats = repo.categories(CategoryScope.note);

    final list = CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: PageTitle(
            title: S.t.navNotes,
            subtitle: '${repo.notes.length} ${plural(repo.notes.length, 'notatka', 'notatki', 'notatek')}',
            actions: [
              if (wide && repo.canWrite)
                IconButton.filled(onPressed: _new, icon: const Icon(Icons.add_rounded), tooltip: S.t.newNote),
            ],
          ),
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 10),
            child: TextField(
              decoration: const InputDecoration(hintText: 'Szukaj w notatkach…', prefixIcon: Icon(Icons.search_rounded)),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
        ),
        if (cats.isNotEmpty || repo.tags.isNotEmpty)
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pagePadding(context)),
                children: [
                  for (final c in cats)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        avatar: ColorDot(SynxColors.fromHex(c.color), size: 8),
                        label: Text(c.name),
                        selected: _categoryId == c.id,
                        onSelected: (v) => setState(() => _categoryId = v ? c.id : null),
                      ),
                    ),
                  for (final t in repo.tags)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text('#${t.name}'),
                        selected: _tagId == t.id,
                        onSelected: (v) => setState(() => _tagId = v ? t.id : null),
                      ),
                    ),
                ],
              ),
            ),
          ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
        if (notes.isEmpty)
          SliverToBoxAdapter(
            child: EmptyState(
              icon: Icons.sticky_note_2_outlined,
              title: _query.isNotEmpty || _categoryId != null || _tagId != null ? 'Nic nie znaleziono' : 'Brak notatek',
              message: 'Zapisuj pomysły, ustalenia ze spotkań i ważne informacje o firmie.',
              actionLabel: repo.canWrite ? S.t.newNote : null,
              onAction: _new,
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 100),
            sliver: SliverLayoutBuilder(
              builder: (context, c) {
                final cols = wide ? 1 : (c.crossAxisExtent >= 600 ? 2 : 1);
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    mainAxisExtent: 132,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => NoteCard(note: notes[i], selected: notes[i].id == _selectedId, onTap: () => _open(notes[i])),
                    childCount: notes.length,
                  ),
                );
              },
            ),
          ),
      ],
    );

    if (!wide) return ContentWidth(child: list);

    final selected = _selectedId == null ? null : repo.note(_selectedId!);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(width: 400, child: list),
        VerticalDivider(width: 1, color: context.synx.divider),
        Expanded(
          child: selected != null || _creating
              ? NoteEditor(
                  key: ValueKey(selected?.id ?? 'new'),
                  note: selected,
                  embedded: true,
                  onCreated: (n) => setState(() {
                    _selectedId = n.id;
                    _creating = false;
                  }),
                  onClosed: () => setState(() {
                    _selectedId = null;
                    _creating = false;
                  }),
                )
              : EmptyState(
                  icon: Icons.edit_note_rounded,
                  title: 'Wybierz notatkę',
                  message: 'albo utwórz nową',
                  actionLabel: repo.canWrite ? S.t.newNote : null,
                  onAction: _new,
                ),
        ),
      ],
    );
  }
}

class NoteCard extends StatelessWidget {
  const NoteCard({super.key, required this.note, this.selected = false, this.onTap});
  final Note note;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final cat = repo.category(note.categoryId);
    final project = repo.project(note.projectId);
    final tags = repo.tagsForNote(note.id);
    final updated = note.updatedAt ?? note.createdAt;
    return SynxCard(
      highlight: selected,
      padding: const EdgeInsets.all(14),
      onTap: onTap ?? () => openNoteEditor(context, note: note),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (note.isPinned) ...[Icon(Icons.push_pin_rounded, size: 15, color: p.gold), const SizedBox(width: 6)],
              Expanded(
                child: Text(note.title, style: context.text.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              if (updated != null) Text(Dates.ago(updated), style: context.text.labelSmall?.copyWith(color: p.textMuted)),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: Text(
              note.content.trim().isEmpty ? 'Pusta notatka' : note.content.trim(),
              style: context.text.bodySmall?.copyWith(color: p.textMuted),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (cat != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ColorDot(SynxColors.fromHex(cat.color), size: 8),
                    const SizedBox(width: 4),
                    Text(cat.name, style: context.text.labelSmall),
                  ],
                ),
              if (project != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.folder_outlined, size: 13, color: p.textMuted),
                    const SizedBox(width: 3),
                    Text(project.name, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                  ],
                ),
              for (final t in tags.take(2)) TagChip(t),
            ],
          ),
        ],
      ),
    );
  }
}
