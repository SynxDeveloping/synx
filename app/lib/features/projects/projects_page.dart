import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../navigation.dart';

enum _ProjectFilter { open, active, completed, all }

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key});

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  _ProjectFilter _filter = _ProjectFilter.open;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final q = _query.trim().toLowerCase();
    final list = repo.projects.where((pr) {
      final ok = switch (_filter) {
        _ProjectFilter.open => pr.status.isOpen,
        _ProjectFilter.active => pr.status == ProjectStatus.active,
        _ProjectFilter.completed => pr.status == ProjectStatus.completed || pr.status == ProjectStatus.cancelled,
        _ProjectFilter.all => true,
      };
      return ok && (q.isEmpty || pr.name.toLowerCase().contains(q) || (pr.description?.toLowerCase().contains(q) ?? false));
    }).toList();

    final labels = {
      _ProjectFilter.open: 'Otwarte',
      _ProjectFilter.active: 'W realizacji',
      _ProjectFilter.completed: 'Zakończone',
      _ProjectFilter.all: S.t.all,
    };

    return ContentWidth(
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: PageTitle(
              title: S.t.navProjects,
              subtitle: '${repo.projects.where((p) => p.status.isOpen).length} otwartych',
              actions: [
                if (repo.canWrite && isWide(context))
                  FilledButton.icon(
                    onPressed: () => openProjectForm(context),
                    icon: const Icon(Icons.add_rounded, size: 20),
                    label: Text(S.t.newProject),
                  ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: ReadOnlyNotice()),
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 12),
              child: TextField(
                decoration: const InputDecoration(hintText: 'Szukaj projektu…', prefixIcon: Icon(Icons.search_rounded)),
                onChanged: (v) => setState(() => _query = v),
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: pagePadding(context)),
                children: [
                  for (final f in _ProjectFilter.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(labels[f]!),
                        selected: _filter == f,
                        labelStyle: context.text.labelMedium?.copyWith(color: _filter == f ? p.gold : p.textMuted),
                        onSelected: (_) => setState(() => _filter = f),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
          if (list.isEmpty)
            SliverToBoxAdapter(
              child: EmptyState(
                icon: Icons.folder_open_rounded,
                title: q.isNotEmpty ? 'Nic nie znaleziono' : 'Brak projektów',
                message: q.isNotEmpty ? null : 'Projekt grupuje zadania, notatki i dokumenty jednego przedsięwzięcia.',
                actionLabel: repo.canWrite && q.isEmpty ? S.t.newProject : null,
                onAction: () => openProjectForm(context),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(pagePadding(context), 0, pagePadding(context), 100),
              sliver: SliverLayoutBuilder(
                builder: (context, c) {
                  final cols = c.crossAxisExtent >= 1000 ? 3 : (c.crossAxisExtent >= 640 ? 2 : 1);
                  return SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 14,
                      mainAxisExtent: 206,
                    ),
                    delegate: SliverChildBuilderDelegate((context, i) => ProjectCard(project: list[i]), childCount: list.length),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class ProjectCard extends StatelessWidget {
  const ProjectCard({super.key, required this.project});
  final Project project;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final tasks = repo.tasksForProject(project.id);
    final open = tasks.where((t) => !t.isDone).length;
    final progress = repo.projectProgress(project);
    final overdue = project.dueDate != null && project.status.isOpen && project.dueDate!.isBefore(Dates.dayStart(DateTime.now()));
    final category = repo.category(project.categoryId);

    return SynxCard(
      onTap: () => openProjectDetail(context, project),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Pill(label: S.t.projectStatus(project.status), color: projectStatusColor(project.status)),
              const SizedBox(width: 8),
              if (project.priority.weight >= Priority.high.weight) PriorityPill(project.priority),
              const Spacer(),
              if (category != null) ColorDot(SynxColors.fromHex(category.color)),
            ],
          ),
          const SizedBox(height: 12),
          Text(project.name, style: context.text.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 4),
          Text(
            project.description ?? 'Brak opisu',
            style: context.text.bodySmall?.copyWith(color: p.textMuted),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const Spacer(),
          Row(
            children: [
              Expanded(child: GoldProgress(progress / 100)),
              const SizedBox(width: 10),
              Text('$progress%', style: context.text.labelMedium),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Icon(Icons.check_circle_outline_rounded, size: 14, color: p.textMuted),
              const SizedBox(width: 4),
              Text(
                '$open ${plural(open, 'otwarte', 'otwarte', 'otwartych')} / ${tasks.length}',
                style: context.text.labelSmall?.copyWith(color: p.textMuted),
              ),
              const Spacer(),
              if (project.dueDate != null) ...[
                Icon(Icons.flag_outlined, size: 14, color: overdue ? SynxColors.danger : p.textMuted),
                const SizedBox(width: 4),
                Text(
                  Dates.short(project.dueDate!),
                  style: context.text.labelSmall?.copyWith(color: overdue ? SynxColors.danger : p.textMuted),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
