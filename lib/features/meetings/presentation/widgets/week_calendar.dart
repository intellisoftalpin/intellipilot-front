import 'dart:math' as math;

import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/month_calendar.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

const _axisWidth = 52.0;

/// A meeting placed in a day column: minutes since local midnight.
class WeekSlot {
  const WeekSlot({
    required this.meeting,
    required this.startMinute,
    required this.endMinute,
    this.lane = 0,
    this.lanes = 1,
  });

  final MeetingListItem meeting;
  final int startMinute;
  final int endMinute;

  /// Side-by-side position among overlapping meetings.
  final int lane;
  final int lanes;
}

/// A week of seven Monday-first day columns on a time axis. Timed meetings
/// sit at their start and end in the viewer's local time; the others are
/// in an all-day strip above.
class WeekCalendar extends StatelessWidget {
  const WeekCalendar({
    required this.weekStart,
    required this.selectedDay,
    required this.today,
    required this.meetingsOn,
    required this.colorOf,
    required this.onSelect,
    required this.onOpen,
    required this.onPrevious,
    required this.onNext,
    this.onToday,
    this.hourHeight = 48,
    super.key,
  });

  /// The Monday of the week shown.
  final DateTime weekStart;
  final DateTime selectedDay;
  final DateTime today;
  final List<MeetingListItem> Function(DateTime day) meetingsOn;
  final Color Function(MeetingListItem meeting) colorOf;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<MeetingListItem> onOpen;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback? onToday;
  final double hourHeight;

  List<DateTime> get days => [
    for (var i = 0; i < 7; i++)
      DateTime(weekStart.year, weekStart.month, weekStart.day + i),
  ];

  /// The timed meetings of [meetings] (one day's) as slots, overlapping
  /// ones side by side. A meeting without an end takes half an hour; one
  /// running past midnight is cut there.
  static List<WeekSlot> layoutDay(List<MeetingListItem> meetings) {
    final raw = <WeekSlot>[];
    for (final m in meetings) {
      final span = meetingLocalSpan(
        startsAt: m.startsAt,
        start: m.startTime,
        end: m.endTime,
      );
      if (span == null) continue;
      final (from, to) = span;
      final start = from.hour * 60 + from.minute;
      final length = to == null ? 30 : to.difference(from).inMinutes;
      raw.add(
        WeekSlot(
          meeting: m,
          startMinute: start,
          endMinute: math.min(24 * 60, start + math.max(15, length)),
        ),
      );
    }
    raw.sort((a, b) => a.startMinute.compareTo(b.startMinute));
    // Greedy lanes per cluster of overlapping meetings.
    final out = <WeekSlot>[];
    var cluster = <(WeekSlot, int)>[];
    var clusterEnd = -1;
    void flush() {
      final lanes = cluster.fold(0, (n, e) => math.max(n, e.$2 + 1));
      for (final (s, lane) in cluster) {
        out.add(
          WeekSlot(
            meeting: s.meeting,
            startMinute: s.startMinute,
            endMinute: s.endMinute,
            lane: lane,
            lanes: lanes,
          ),
        );
      }
      cluster = [];
    }

    final laneEnds = <int>[];
    for (final s in raw) {
      if (s.startMinute >= clusterEnd && cluster.isNotEmpty) {
        flush();
        laneEnds.clear();
      }
      var lane = laneEnds.indexWhere((end) => end <= s.startMinute);
      if (lane < 0) {
        lane = laneEnds.length;
        laneEnds.add(s.endMinute);
      } else {
        laneEnds[lane] = s.endMinute;
      }
      cluster.add((s, lane));
      clusterEnd = math.max(clusterEnd, s.endMinute);
    }
    if (cluster.isNotEmpty) flush();
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final days = this.days;
    final perDay = {for (final d in days) d: meetingsOn(d)};
    final allDay = {
      for (final d in days)
        d: perDay[d]!
            .where(
              (m) =>
                  meetingLocalSpan(
                    startsAt: m.startsAt,
                    start: m.startTime,
                    end: m.endTime,
                  ) ==
                  null,
            )
            .toList(),
    };
    final hasAllDay = allDay.values.any((l) => l.isNotEmpty);
    final last = days.last;
    final range =
        '${DateFormat.MMMd(locale).format(days.first)} – '
        '${DateFormat.yMMMd(locale).format(last)}';

    return Column(
      key: const Key('meetings-week'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              key: const Key('meetings-week-prev'),
              icon: const Icon(Icons.chevron_left),
              tooltip: t.meetingsPreviousWeek,
              onPressed: onPrevious,
            ),
            IconButton(
              key: const Key('meetings-week-next'),
              icon: const Icon(Icons.chevron_right),
              tooltip: t.meetingsNextWeek,
              onPressed: onNext,
            ),
            if (onToday != null)
              TextButton(onPressed: onToday, child: Text(t.meetingsToday)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$range · ${t.meetingsWeekNumber(MonthCalendar.isoWeekNumber(weekStart))}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const SizedBox(width: _axisWidth),
            for (final d in days)
              Expanded(
                child: InkWell(
                  key: Key('meetings-week-day-${formatMeetingDate(d)}'),
                  onTap: () => onSelect(d),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      children: [
                        Text(
                          DateFormat.E(locale).format(d),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: DateUtils.isSameDay(d, today)
                                ? scheme.primary
                                : DateUtils.isSameDay(d, selectedDay)
                                ? scheme.primaryContainer
                                : null,
                          ),
                          child: Text(
                            '${d.day}',
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: DateUtils.isSameDay(d, today)
                                  ? scheme.onPrimary
                                  : null,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (hasAllDay)
          Container(
            key: const Key('meetings-week-allday'),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: scheme.outlineVariant),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _axisWidth,
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: Text(
                      t.meetingsAllDay,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
                for (final d in days)
                  Expanded(
                    child: Column(
                      children: [
                        for (final m in allDay[d]!)
                          Padding(
                            padding: const EdgeInsets.all(1),
                            child: _Block(
                              meeting: m,
                              color: colorOf(m),
                              time: null,
                              onTap: () => onOpen(m),
                              compact: true,
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        const Divider(height: 1),
        Expanded(
          child: _TimeGrid(
            days: days,
            perDay: perDay,
            hourHeight: hourHeight,
            colorOf: colorOf,
            onOpen: onOpen,
            today: today,
          ),
        ),
      ],
    );
  }
}

class _TimeGrid extends StatefulWidget {
  const _TimeGrid({
    required this.days,
    required this.perDay,
    required this.hourHeight,
    required this.colorOf,
    required this.onOpen,
    required this.today,
  });

  final List<DateTime> days;
  final Map<DateTime, List<MeetingListItem>> perDay;
  final double hourHeight;
  final Color Function(MeetingListItem meeting) colorOf;
  final ValueChanged<MeetingListItem> onOpen;
  final DateTime today;

  @override
  State<_TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<_TimeGrid> {
  // Working hours in view first.
  late final _scroll = ScrollController(
    initialScrollOffset: widget.hourHeight * 7,
  );

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final h = widget.hourHeight;
    return SingleChildScrollView(
      controller: _scroll,
      child: SizedBox(
        height: 24 * h,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: _axisWidth,
              child: Stack(
                children: [
                  for (var hour = 1; hour < 24; hour++)
                    Positioned(
                      top: hour * h - 7,
                      right: 6,
                      child: Text(
                        '${hour.toString().padLeft(2, '0')}:00',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            for (final d in widget.days)
              Expanded(
                child: LayoutBuilder(
                  builder: (context, box) {
                    final slots = WeekCalendar.layoutDay(widget.perDay[d]!);
                    return DecoratedBox(
                      decoration: BoxDecoration(
                        color: DateUtils.isSameDay(d, widget.today)
                            ? scheme.primary.withValues(alpha: 0.04)
                            : null,
                        border: Border(
                          left: BorderSide(color: scheme.outlineVariant),
                        ),
                      ),
                      child: Stack(
                        children: [
                          for (var hour = 1; hour < 24; hour++)
                            Positioned(
                              top: hour * h,
                              left: 0,
                              right: 0,
                              child: Divider(
                                height: 1,
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.5,
                                ),
                              ),
                            ),
                          for (final s in slots)
                            Positioned(
                              top: s.startMinute / 60 * h,
                              height: math.max(
                                18,
                                (s.endMinute - s.startMinute) / 60 * h - 1,
                              ),
                              left: box.maxWidth / s.lanes * s.lane + 1,
                              width: box.maxWidth / s.lanes - 2,
                              child: _Block(
                                meeting: s.meeting,
                                color: widget.colorOf(s.meeting),
                                time:
                                    '${_hm(s.startMinute)}–${_hm(s.endMinute)}',
                                start: _hm(s.startMinute),
                                onTap: () => widget.onOpen(s.meeting),
                              ),
                            ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _hm(int minutes) {
    final m = minutes.clamp(0, 24 * 60);
    return '${(m ~/ 60).toString().padLeft(2, '0')}:'
        '${(m % 60).toString().padLeft(2, '0')}';
  }
}

class _Block extends StatelessWidget {
  const _Block({
    required this.meeting,
    required this.color,
    required this.time,
    required this.onTap,
    this.compact = false,
    this.start,
  });

  /// The start time, for the one-line form of a short block.
  final String? start;

  /// Below this height a block has room for one line only.
  static const oneLineBelow = 32.0;

  final MeetingListItem meeting;
  final Color color;
  final String? time;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.labelSmall?.copyWith(height: 1.15);
    final time = this.time;
    return Tooltip(
      message: time == null ? meeting.title : '$time ${meeting.title}',
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('meetings-week-${meeting.id}'),
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(
              border: Border(left: BorderSide(color: color, width: 3)),
            ),
            padding: const EdgeInsets.fromLTRB(4, 2, 2, 2),
            child: LayoutBuilder(
              builder: (context, box) {
                final oneLine =
                    compact ||
                    (box.maxHeight.isFinite &&
                        box.maxHeight + 4 < oneLineBelow);
                return oneLine
                    ? _oneLine(style, scheme)
                    : _twoLines(style, scheme, box.maxHeight);
              },
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _badges(ColorScheme scheme) => [
    if (meeting.isLive) ...[
      Icon(
        Icons.circle,
        key: Key('meetings-week-live-${meeting.id}'),
        size: 8,
        color: scheme.error,
      ),
      const SizedBox(width: 3),
    ],
    if (meeting.isRecurring) ...[
      Icon(
        Icons.repeat,
        key: Key('meetings-week-repeat-${meeting.id}'),
        size: 10,
      ),
      const SizedBox(width: 2),
    ],
  ];

  /// "16:00 Title" on one line (short blocks and the all-day strip).
  Widget _oneLine(TextStyle? style, ColorScheme scheme) {
    final start = this.start;
    return Row(
      children: [
        ..._badges(scheme),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                if (start != null && !compact)
                  TextSpan(
                    text: '$start ',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                TextSpan(
                  text: meeting.title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ],
            ),
            key: Key('meetings-week-oneline-${meeting.id}'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ],
    );
  }

  /// Title (two lines when there is room) above the time range.
  Widget _twoLines(TextStyle? style, ColorScheme scheme, double height) {
    final time = this.time;
    // Short blocks cut their content instead of overflowing.
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ..._badges(scheme),
              Expanded(
                child: Text(
                  meeting.title,
                  // A second title line only when the time still fits.
                  maxLines: height >= 46 ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: style?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          if (time != null && !compact)
            Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: style?.copyWith(color: scheme.onSurfaceVariant),
            ),
        ],
      ),
    );
  }
}
