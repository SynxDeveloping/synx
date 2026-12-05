import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../shared/widgets/common.dart';
import '../calendar/event_tile.dart';
import '../navigation.dart';
import '../notes/notes_page.dart';
import '../projects/projects_page.dart';
import '../tasks/task_tile.dart';

/// Wyszukiwanie we wszystkich modułach naraz (Ctrl+K).
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final SearchResults r = repo.search(_q);
    final p = context.synx;

    Widget header(String t, int n) => Padding(
      padding: const EdgeInsets.fromLTRB(8, 18, 8, 6),
      child: Text('$t ($n)', style: context.text.labelMedium?.copyWith(color: p.gold)),
    );

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Szukaj zadań, wydarzeń, projektów, notatek…',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          style: context.text.titleMedium,
          onChanged: (v) => setState(() => _q = v),
        ),
      ),
      body: ContentWidth(
        max: 860,
        child: _q.trim().length < 2
            ? const EmptyState(icon: Icons.search_rounded, title: 'Czego szukasz?', message: 'Wpisz co najmniej 2 znaki.')
            : r.isEmpty
            ? const EmptyState(icon: Icons.search_off_rounded, title: 'Nic nie znaleziono')
            : ListView(
                padding: const EdgeInsets.fromLTRB(8, 0, 8, 40),
                children: [
                  if (r.tasks.isNotEmpty) ...[header(S.t.navTasks, r.tasks.length), for (final t in r.tasks) TaskTile(task: t)],
                  if (r.events.isNotEmpty) ...[
                    header(S.t.navCalendar, r.events.length),
                    for (final e in r.events) EventTile(event: e, showDate: true),
                  ],
                  if (r.projects.isNotEmpty) ...[
                    header(S.t.navProjects, r.projects.length),
                    for (final pr in r.projects)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SizedBox(height: 206, child: ProjectCard(project: pr)),
                      ),
                  ],
                  if (r.notes.isNotEmpty) ...[
                    header(S.t.navNotes, r.notes.length),
                    for (final n in r.notes)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: SizedBox(
                          height: 132,
                          child: NoteCard(
                            note: n,
                            onTap: () => openNoteEditor(context, note: n),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}
