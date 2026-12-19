import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../navigation.dart';

/// Wiersz zadania: odhaczanie, tytuł, termin, priorytet, projekt, osoba, tagi.
class TaskTile extends StatelessWidget {
  const TaskTile({super.key, required this.task, this.dense = false, this.showProject = true, this.onTap});
  final Task task;
  final bool dense;
  final bool showProject;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final project = showProject ? repo.project(task.projectId) : null;
    final tags = repo.tagsForTask(task.id);
    final category = repo.category(task.categoryId);
    final assignee = task.assigneeId == null ? null : repo.memberName(task.assigneeId);
    final checklist = repo.checklistFor(task.id);
    final checklistDone = checklist.where((c) => c.done).length;

    final meta = <Widget>[
      if (task.startAt != null && task.dueAt != null && !Dates.sameDay(task.startAt!, task.dueAt!))
        Text(
          'od ${Dates.relative(task.startAt!, withTime: false)}',
          style: context.text.labelSmall?.copyWith(color: context.synx.textMuted),
        ),
      if (task.dueAt != null) DueLabel(task.dueAt!, done: task.isDone),
      if (task.recurrence != null)
        Tooltip(
          message: recurrenceOptions[task.recurrence] ?? 'Powtarzane',
          child: Icon(Icons.repeat_rounded, size: 14, color: p.textMuted),
        ),
      if (checklist.isNotEmpty)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.checklist_rounded, size: 14, color: checklistDone == checklist.length ? p.gold : p.textMuted),
            const SizedBox(width: 3),
            Text('$checklistDone/${checklist.length}', style: context.text.labelSmall?.copyWith(color: p.textMuted)),
          ],
        ),
      if (task.priority.weight >= Priority.high.weight && !task.isDone) PriorityPill(task.priority),
      if (task.status == TaskStatus.inProgress)
        const Pill(label: 'W trakcie', color: SynxColors.info, icon: Icons.timelapse_rounded),
      if (project != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.folder_outlined, size: 14, color: p.textMuted),
            const SizedBox(width: 4),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160),
              child: Text(
                project.name,
                style: context.text.labelSmall?.copyWith(color: p.textMuted),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      if (category != null)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ColorDot(SynxColors.fromHex(category.color), size: 8),
            const SizedBox(width: 5),
            Text(category.name, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
          ],
        ),
      for (final t in tags.take(3)) TagChip(t),
    ];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
        onTap: onTap ?? () => openTaskEditor(context, task: task),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: dense ? 6 : 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CheckCircle(task: task),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: (context.text.bodyLarge ?? const TextStyle()).copyWith(
                          color: task.isDone ? p.textMuted : p.text,
                          decoration: task.isDone ? TextDecoration.lineThrough : null,
                          decorationColor: p.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                        child: Text(task.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    if (meta.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: meta),
                    ],
                  ],
                ),
              ),
              if (assignee != null) ...[const SizedBox(width: 8), Tooltip(message: assignee, child: Avatar(assignee, size: 26))],
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckCircle extends StatelessWidget {
  const _CheckCircle({required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final color = task.isDone ? SynxColors.success : priorityColor(task.priority);
    return Semantics(
      checked: task.isDone,
      label: task.isDone ? 'Oznacz jako niewykonane' : 'Oznacz jako wykonane',
      child: InkResponse(
        radius: 22,
        onTap: () => guardedSync(context, () => context.repoRead.toggleTaskDone(task)),
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: task.isDone ? SynxColors.success : Colors.transparent,
              border: Border.all(
                color: task.isDone ? SynxColors.success : color.withValues(alpha: task.priority == Priority.low ? 0.6 : 0.9),
                width: 1.8,
              ),
            ),
            child: task.isDone ? Icon(Icons.check_rounded, size: 16, color: p.background) : null,
          ),
        ),
      ),
    );
  }
}
