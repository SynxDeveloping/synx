import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/theme/synx_theme.dart';
import '../../core/utils/dates.dart';
import '../navigation.dart';

Color eventColor(BuildContext context, CalendarEvent e) {
  final cat = context.repo.category(e.categoryId);
  if (cat != null) return SynxColors.fromHex(cat.color);
  return e.isImportant ? SynxColors.danger : context.synx.gold;
}

/// Wiersz wydarzenia: godzina, kolorowy pasek, tytuł, miejsce.
class EventTile extends StatelessWidget {
  const EventTile({super.key, required this.event, this.showDate = false});
  final CalendarEvent event;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final p = context.synx;
    final color = eventColor(context, event);
    final timeText = event.allDay ? 'Cały dzień' : '${Dates.time(event.startsAt)} – ${Dates.time(event.endsAt)}';
    return InkWell(
      borderRadius: BorderRadius.circular(SynxTheme.radiusSmall),
      onTap: () => openEventEditor(context, event: event),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 64,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    if (showDate)
                      Text(
                        Dates.relative(event.startsAt, withTime: false),
                        style: context.text.labelSmall?.copyWith(color: p.gold),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    Text(event.allDay ? 'Cały' : Dates.time(event.startsAt), style: context.text.labelLarge),
                    if (!event.allDay)
                      Text(Dates.time(event.endsAt), style: context.text.labelSmall?.copyWith(color: p.textMuted))
                    else
                      Text('dzień', style: context.text.labelSmall?.copyWith(color: p.textMuted)),
                  ],
                ),
              ),
              Container(
                width: 3,
                margin: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        if (event.isImportant) ...[
                          const Icon(Icons.star_rounded, size: 16, color: SynxColors.warning),
                          const SizedBox(width: 4),
                        ],
                        Expanded(
                          child: Text(
                            event.title,
                            style: context.text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [if (!showDate) timeText, if (event.location != null) event.location!].join(' · '),
                      style: context.text.bodySmall?.copyWith(color: p.textMuted),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
