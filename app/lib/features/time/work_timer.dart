import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/premium.dart';
import 'timesheet_page.dart';

/// Tekst odświeżany co sekundę (licznik czasu pracy).
class LiveDuration extends StatefulWidget {
  const LiveDuration({super.key, required this.entry, this.style});
  final TimeEntry entry;
  final TextStyle? style;

  @override
  State<LiveDuration> createState() => _LiveDurationState();
}

class _LiveDurationState extends State<LiveDuration> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text(formatClock(widget.entry.duration()), style: widget.style, textAlign: TextAlign.center);
}

/// Karta „Zaczynam / Kończę pracę” na ekranie głównym.
class WorkTimerCard extends StatelessWidget {
  const WorkTimerCard({super.key});

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final running = repo.runningEntry;
    final now = DateTime.now();
    final today = repo
        .timeEntriesFor(userId: repo.userId, from: Dates.dayStart(now))
        .fold(Duration.zero, (sum, e) => sum + e.durationOn(now, now));
    final task = running?.taskId == null ? null : repo.task(running!.taskId!);

    return SynxCard(
      child: Row(
        children: [
          GlowIcon(running == null ? Icons.timer_outlined : Icons.timelapse_rounded, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(running == null ? 'Czas pracy' : 'Pracujesz', style: context.text.titleSmall),
                const SizedBox(height: 2),
                if (running != null) ...[
                  LiveDuration(
                    entry: running,
                    style: context.text.headlineSmall?.copyWith(
                      color: p.gold,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (task != null) Text(task.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall),
                ] else
                  Text(
                    today == Duration.zero ? 'Dziś jeszcze nie zaczęto' : 'Dziś: ${formatDuration(today)}',
                    style: context.text.bodySmall?.copyWith(color: p.textMuted),
                  ),
                TextButton(
                  style: TextButton.styleFrom(padding: EdgeInsets.zero, minimumSize: const Size(0, 32)),
                  onPressed: () => openDetail(context, const TimesheetPage()),
                  child: const Text('Ewidencja godzin →'),
                ),
              ],
            ),
          ),
          if (repo.canWrite)
            running == null
                ? FilledButton.icon(
                    onPressed: () => guardedSync(context, () => repo.startWork()),
                    icon: const Icon(Icons.play_arrow_rounded),
                    label: const Text('Zaczynam'),
                  )
                : FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: SynxColors.danger, foregroundColor: Colors.white),
                    onPressed: () {
                      if (guardedSync(context, repo.stopWork)) {
                        showSnack(context, 'Zapisano: ${formatDuration(running.duration())}');
                      }
                    },
                    icon: const Icon(Icons.stop_rounded),
                    label: const Text('Kończę'),
                  ),
        ],
      ),
    );
  }
}

/// Czas pracy przy zadaniu (w szczegółach zadania).
class TaskTimeRow extends StatelessWidget {
  const TaskTimeRow({super.key, required this.task});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final running = repo.runningEntry;
    final onThis = running != null && running.taskId == task.id;
    final total = repo.timeOnTask(task.id);
    return Row(
      children: [
        Icon(Icons.timer_outlined, color: p.gold, size: 20),
        const SizedBox(width: 8),
        Expanded(
          child: onThis
              ? Row(
                  children: [
                    const Text('Liczę czas: '),
                    LiveDuration(
                      entry: running,
                      style: TextStyle(color: p.gold, fontWeight: FontWeight.w600),
                    ),
                  ],
                )
              : Text(
                  total == Duration.zero ? 'Czas pracy: jeszcze nie liczony' : 'Czas pracy: ${formatDuration(total)}',
                  style: context.text.bodyMedium,
                ),
        ),
        if (repo.canWrite)
          onThis
              ? TextButton.icon(
                  onPressed: () => guardedSync(context, repo.stopWork),
                  icon: const Icon(Icons.stop_rounded, color: SynxColors.danger),
                  label: const Text('Zatrzymaj'),
                )
              : TextButton.icon(
                  onPressed: () => guardedSync(context, () => repo.startWork(taskId: task.id)),
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: const Text('Licz czas'),
                ),
      ],
    );
  }
}
