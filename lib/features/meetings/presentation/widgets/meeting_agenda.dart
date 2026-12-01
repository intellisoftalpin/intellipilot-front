import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_tile.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/month_calendar.dart';
import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The meetings of [month] in order, grouped by the viewer's local day.
List<(DateTime, List<MeetingListItem>)> agendaGroups(
  Iterable<MeetingListItem> meetings,
  DateTime month,
) {
  final byDay = <DateTime, List<MeetingListItem>>{};
  for (final m in meetings) {
    final d = meetingLocalDay(m);
    if (d.year != month.year || d.month != month.month) continue;
    byDay.putIfAbsent(d, () => []).add(m);
  }
  final days = byDay.keys.toList()..sort();
  return [for (final d in days) (d, MonthCalendar.sortForDay(byDay[d]!))];
}

/// A chronological list of a month's meetings grouped by day: time, title,
/// project, live and repeat badges.
class MeetingAgenda extends StatelessWidget {
  const MeetingAgenda({
    required this.month,
    required this.meetings,
    required this.today,
    required this.onOpen,
    required this.onPrevious,
    required this.onNext,
    this.onToday,
    this.viewerTimezone,
    this.showProject = false,
    this.projectOf,
    super.key,
  });

  /// First day of the month listed.
  final DateTime month;
  final List<MeetingListItem> meetings;
  final DateTime today;
  final ValueChanged<MeetingListItem> onOpen;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback? onToday;
  final String? viewerTimezone;
  final bool showProject;
  final Project? Function(String? projectId)? projectOf;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final groups = agendaGroups(meetings, month);
    final children = <Widget>[
      Row(
        children: [
          IconButton(
            key: const Key('meetings-agenda-prev'),
            icon: const Icon(Icons.chevron_left),
            tooltip: t.meetingsPrevMonth,
            onPressed: onPrevious,
          ),
          IconButton(
            key: const Key('meetings-agenda-next'),
            icon: const Icon(Icons.chevron_right),
            tooltip: t.meetingsNextMonth,
            onPressed: onNext,
          ),
          if (onToday != null)
            TextButton(onPressed: onToday, child: Text(t.meetingsToday)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              DateFormat.yMMMM(locale).format(month),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
      if (groups.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 32),
          child: Text(
            t.meetingsNoneInMonth,
            key: const Key('meetings-agenda-empty'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      for (final (day, list) in groups) ...[
        Padding(
          key: Key('meetings-agenda-day-${formatMeetingDate(day)}'),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            meetingDayLabel(context, day),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: DateUtils.isSameDay(day, today)
                  ? theme.colorScheme.primary
                  : null,
            ),
          ),
        ),
        for (final m in list)
          MeetingTile(
            key: Key('meetings-agenda-${m.id}'),
            meeting: m,
            viewerTimezone: viewerTimezone,
            showProject: showProject,
            project: projectOf?.call(m.projectId),
            onTap: () => onOpen(m),
          ),
      ],
      const SizedBox(height: 16),
    ];
    return LayoutBuilder(
      builder: (context, c) => c.maxHeight.isFinite
          ? ListView(key: const Key('meetings-agenda'), children: children)
          : Column(
              key: const Key('meetings-agenda'),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
    );
  }
}
