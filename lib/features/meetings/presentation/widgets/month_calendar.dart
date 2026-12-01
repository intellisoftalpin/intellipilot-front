import 'dart:math' as math;

import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Below this width the grid shows dots instead of meeting chips.
const _compactWidth = 560.0;

/// Smallest row height with chips; a shorter viewport scrolls the grid.
const _minRowHeight = 96.0;
const _compactRowHeight = 56.0;
const _weekColumnWidth = 40.0;
const _chipHeight = 20.0;
const _chipGap = 2.0;
const _dayHeaderHeight = 28.0;
const _cellPadding = 4.0;

/// A month grid in the style of a desktop calendar: ISO week numbers, real
/// day cells that fill the available space, and each day's meetings as
/// colored chips (dots on narrow screens).
class MonthCalendar extends StatelessWidget {
  const MonthCalendar({
    required this.month,
    required this.selectedDay,
    required this.today,
    required this.meetingsOn,
    required this.colorOf,
    required this.onSelect,
    required this.onOpen,
    required this.onPrevious,
    required this.onNext,
    this.onToday,
    super.key,
  });

  /// First day of the displayed month.
  final DateTime month;
  final DateTime selectedDay;
  final DateTime today;

  /// The meetings of a day, in calendar order.
  final List<MeetingListItem> Function(DateTime day) meetingsOn;

  /// The accent of a meeting's chip (its project's color).
  final Color Function(MeetingListItem meeting) colorOf;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<MeetingListItem> onOpen;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback? onToday;

  /// Monday, as a [MaterialLocalizations.firstDayOfWeekIndex] (0 = Sunday).
  static const isoFirstDayIndex = 1;

  /// A day's meetings in display order: untimed first, then by start time,
  /// then by title — independent of the order the server sent them in.
  static List<MeetingListItem> sortForDay(Iterable<MeetingListItem> meetings) {
    final list = [...meetings];
    list.sort((a, b) {
      final sa = a.startTime;
      final sb = b.startTime;
      if (sa == null && sb != null) return -1;
      if (sa != null && sb == null) return 1;
      if (sa != null && sb != null) {
        // Instants when known: meetings planned in different zones.
        final ia = a.startsAt;
        final ib = b.startsAt;
        final c = ia != null && ib != null
            ? ia.compareTo(ib)
            : sa.compareTo(sb);
        if (c != 0) return c;
      }
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return list;
  }

  /// The 42 days a six-week grid for [month] shows, starting on weekday
  /// index [firstDayOfWeekIndex] (0 = Sunday, as [MaterialLocalizations]).
  static List<DateTime> gridDays(DateTime month, int firstDayOfWeekIndex) {
    final first = DateTime(month.year, month.month);
    // DateTime.weekday: Monday = 1 … Sunday = 7; convert to 0 = Sunday.
    final offset = (first.weekday % 7 - firstDayOfWeekIndex + 7) % 7;
    return [
      for (var i = 0; i < 42; i++)
        DateTime(first.year, first.month, first.day - offset + i),
    ];
  }

  /// How many week rows [month] needs (4–6) for that first weekday.
  static int weekCount(DateTime month, int firstDayOfWeekIndex) {
    final first = DateTime(month.year, month.month);
    final offset = (first.weekday % 7 - firstDayOfWeekIndex + 7) % 7;
    final length = DateTime(month.year, month.month + 1, 0).day;
    return ((offset + length) / 7).ceil();
  }

  /// ISO 8601 week number of [day] (weeks start Monday; week 1 holds the
  /// year's first Thursday).
  static int isoWeekNumber(DateTime day) {
    // UTC dates: no daylight-saving hour can shift a day boundary.
    final d = DateTime.utc(day.year, day.month, day.day);
    final thursday = d.add(Duration(days: DateTime.thursday - d.weekday));
    final jan1 = DateTime.utc(thursday.year);
    final ordinal = thursday.difference(jan1).inDays;
    return ordinal ~/ 7 + 1;
  }

  /// The ISO week a grid row belongs to: that of its Monday (the grid is
  /// Monday-first, so its first day).
  static int weekOfRow(List<DateTime> row) {
    final monday = row.firstWhere(
      (d) => d.weekday == DateTime.monday,
      orElse: () => row.first,
    );
    return isoWeekNumber(monday);
  }

  /// How many chips fit in a cell [height] tall holding [count] meetings,
  /// and whether a "+N more" line replaces the last slot.
  static (int shown, bool more) chipCapacity(double height, int count) {
    final room = height - 2 * _cellPadding - _dayHeaderHeight;
    final slots = math.max(
      0,
      ((room + _chipGap) / (_chipHeight + _chipGap)).floor(),
    );
    if (count <= slots) return (count, false);
    return (math.max(0, slots - 1), true);
  }

  @override
  Widget build(BuildContext context) {
    // Always Monday-first (ISO 8601), whatever the locale: the week-number
    // column only makes sense when every row is one ISO week.
    final weeks = weekCount(month, isoFirstDayIndex);
    final days = gridDays(month, isoFirstDayIndex).sublist(0, weeks * 7);

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < _compactWidth;
        final rows = [
          for (var w = 0; w < weeks; w++) days.sublist(w * 7, w * 7 + 7),
        ];
        Widget grid(double rowHeight) => _Grid(
          rows: rows,
          rowHeight: rowHeight,
          compact: compact,
          calendar: this,
        );
        final header = _Header(calendar: this);
        final weekdays = _WeekdayHeader(
          firstDays: rows.first,
          compact: compact,
        );

        if (!constraints.maxHeight.isFinite) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              const SizedBox(height: 8),
              _Frame(
                child: Column(
                  children: [
                    weekdays,
                    grid(compact ? _compactRowHeight : _minRowHeight + 12),
                  ],
                ),
              ),
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 8),
            Expanded(
              child: _Frame(
                child: Column(
                  children: [
                    weekdays,
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, inner) {
                          final min = compact
                              ? _compactRowHeight
                              : _minRowHeight;
                          final fit = inner.maxHeight / weeks;
                          if (fit >= min) return grid(fit);
                          return SingleChildScrollView(child: grid(min));
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

/// Month title, Today, and the month arrows.
class _Header extends StatelessWidget {
  const _Header({required this.calendar});
  final MonthCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final m = calendar.month;
    return Row(
      children: [
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: DateFormat.MMMM(locale).format(m),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text: ' ${m.year}',
                  style: TextStyle(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
            key: const Key('meetings-month-title'),
            style: theme.textTheme.titleLarge,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (calendar.onToday != null) ...[
          OutlinedButton(
            key: const Key('meetings-today'),
            onPressed: calendar.onToday,
            child: Text(t.meetingsToday),
          ),
          const SizedBox(width: 4),
        ],
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: t.meetingsPrevMonth,
          onPressed: calendar.onPrevious,
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: t.meetingsNextMonth,
          onPressed: calendar.onNext,
        ),
      ],
    );
  }
}

/// The rounded, bordered box around weekday header and grid.
class _Frame extends StatelessWidget {
  const _Frame({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: child,
    );
  }
}

class _WeekdayHeader extends StatelessWidget {
  const _WeekdayHeader({required this.firstDays, required this.compact});

  /// One grid row, to name its weekdays in order.
  final List<DateTime> firstDays;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final locale = Localizations.localeOf(context).toLanguageTag();
    final style = theme.textTheme.labelMedium?.copyWith(
      color: scheme.onSurfaceVariant,
      fontWeight: FontWeight.w600,
    );
    final fmt = compact ? DateFormat.E(locale) : DateFormat.EEEE(locale);
    return Container(
      height: 32,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: _weekColumnWidth,
            child: Center(
              child: Text(
                t.meetingsWeekShort,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.7),
                ),
              ),
            ),
          ),
          for (final d in firstDays)
            Expanded(
              child: Text(
                compact
                    ? fmt.format(d).characters.take(2).toString()
                    : fmt.format(d),
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style,
              ),
            ),
        ],
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({
    required this.rows,
    required this.rowHeight,
    required this.compact,
    required this.calendar,
  });

  final List<List<DateTime>> rows;
  final double rowHeight;
  final bool compact;
  final MonthCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final line = BorderSide(
      color: scheme.outlineVariant.withValues(alpha: 0.7),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var w = 0; w < rows.length; w++)
          SizedBox(
            height: rowHeight,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: _weekColumnWidth,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    border: Border(top: w == 0 ? BorderSide.none : line),
                  ),
                  padding: const EdgeInsets.only(top: 8),
                  alignment: Alignment.topCenter,
                  child: Tooltip(
                    message: t.meetingsWeekNumber(
                      MonthCalendar.weekOfRow(rows[w]),
                    ),
                    child: Text(
                      '${MonthCalendar.weekOfRow(rows[w])}',
                      key: Key('meetings-week-$w'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                for (final day in rows[w])
                  Expanded(
                    child: _DayCell(
                      day: day,
                      calendar: calendar,
                      compact: compact,
                      height: rowHeight,
                      border: Border(
                        left: line,
                        top: w == 0 ? BorderSide.none : line,
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({
    required this.day,
    required this.calendar,
    required this.compact,
    required this.height,
    required this.border,
  });

  final DateTime day;
  final MonthCalendar calendar;
  final bool compact;
  final double height;
  final Border border;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inMonth = day.month == calendar.month.month;
    final selected = _sameDay(day, calendar.selectedDay);
    final isToday = _sameDay(day, calendar.today);
    final weekend =
        day.weekday == DateTime.saturday || day.weekday == DateTime.sunday;
    final meetings = MonthCalendar.sortForDay(calendar.meetingsOn(day));

    final background = selected
        ? scheme.primaryContainer.withValues(alpha: 0.45)
        : !inMonth || weekend
        ? scheme.surfaceContainerLow
        : scheme.surface;
    final label =
        '${MaterialLocalizations.of(context).formatFullDate(day)}'
        '${meetings.isNotEmpty ? ', ${t.meetingsCountOnDay(meetings.length)}' : ''}';

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      // Narrow cells carry only dots, which the label already counts; wide
      // ones keep their chips reachable.
      excludeSemantics: compact,
      child: Container(
        decoration: BoxDecoration(color: background, border: border),
        foregroundDecoration: selected
            ? BoxDecoration(
                border: Border.all(color: scheme.primary, width: 1.5),
              )
            : null,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            key: Key('meetings-day-${formatMeetingDate(day)}'),
            onTap: () => calendar.onSelect(day),
            child: Padding(
              padding: const EdgeInsets.all(_cellPadding),
              child: compact
                  ? _CompactContent(
                      day: day,
                      inMonth: inMonth,
                      isToday: isToday,
                      count: meetings.length,
                    )
                  : _FullContent(
                      day: day,
                      inMonth: inMonth,
                      isToday: isToday,
                      meetings: meetings,
                      height: height,
                      calendar: calendar,
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The day number; today's sits in an accent circle.
class _DayNumber extends StatelessWidget {
  const _DayNumber({
    required this.day,
    required this.inMonth,
    required this.isToday,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final showMonth = day.day == 1;
    final text = showMonth
        ? DateFormat.MMMd(
            Localizations.localeOf(context).toLanguageTag(),
          ).format(day)
        : '${day.day}';
    final color = isToday
        ? scheme.onPrimary
        : inMonth
        ? scheme.onSurface
        : scheme.onSurfaceVariant.withValues(alpha: 0.55);
    // Shrink-wrapped: a stretched parent must not widen today's pill.
    return Container(
      height: 24,
      constraints: const BoxConstraints(minWidth: 24),
      padding: EdgeInsets.symmetric(horizontal: showMonth || isToday ? 6 : 2),
      decoration: isToday
          ? BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: Center(
        widthFactor: 1,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: color,
            fontWeight: isToday || showMonth
                ? FontWeight.w700
                : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _FullContent extends StatelessWidget {
  const _FullContent({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.meetings,
    required this.height,
    required this.calendar,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final List<MeetingListItem> meetings;
  final double height;
  final MonthCalendar calendar;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final (shown, more) = MonthCalendar.chipCapacity(height, meetings.length);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: _dayHeaderHeight,
          child: Align(
            alignment: Alignment.topLeft,
            child: _DayNumber(day: day, inMonth: inMonth, isToday: isToday),
          ),
        ),
        for (var i = 0; i < shown; i++) ...[
          _MeetingChip(
            meeting: meetings[i],
            color: calendar.colorOf(meetings[i]),
            dimmed: !inMonth,
            onTap: () => calendar.onOpen(meetings[i]),
          ),
          const SizedBox(height: _chipGap),
        ],
        if (more)
          SizedBox(
            height: _chipHeight,
            child: Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  t.meetingsMoreOnDay(meetings.length - shown),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MeetingChip extends StatelessWidget {
  const _MeetingChip({
    required this.meeting,
    required this.color,
    required this.dimmed,
    required this.onTap,
  });

  final MeetingListItem meeting;
  final Color color;
  final bool dimmed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final span = meetingLocalSpan(
      startsAt: meeting.startsAt,
      start: meeting.startTime,
      end: meeting.endTime,
    );
    // The viewer's local time; the entered one without an instant.
    final start = span == null ? meeting.startTime?.wire : hhmm(span.$1);
    final end = span == null
        ? meeting.endTime?.wire
        : (span.$2 == null ? null : hhmm(span.$2!));
    final fg = dimmed ? scheme.onSurfaceVariant : scheme.onSurface;
    final style = theme.textTheme.labelSmall?.copyWith(color: fg, height: 1.1);
    final when = start == null
        ? ''
        : end == null
        ? '$start '
        : '$start–$end ';
    return Tooltip(
      message: '$when${meeting.title}',
      waitDuration: const Duration(milliseconds: 400),
      child: Material(
        color: color.withValues(alpha: dimmed ? 0.08 : 0.16),
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: Key('meetings-chip-${meeting.id}'),
          onTap: onTap,
          child: SizedBox(
            height: _chipHeight,
            child: Row(
              children: [
                Container(width: 3, color: color),
                const SizedBox(width: 4),
                if (meeting.isLive) ...[
                  Icon(
                    Icons.circle,
                    key: Key('meetings-chip-live-${meeting.id}'),
                    size: 8,
                    color: scheme.error,
                  ),
                  const SizedBox(width: 3),
                ],
                if (meeting.isRecurring) ...[
                  Icon(
                    Icons.repeat,
                    key: Key('meetings-chip-repeat-${meeting.id}'),
                    size: 10,
                    color: fg,
                  ),
                  const SizedBox(width: 2),
                ],
                if (start != null) ...[
                  Text(
                    start,
                    style: style?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(width: 4),
                ],
                Expanded(
                  child: Text(
                    meeting.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                const SizedBox(width: 2),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Narrow screens: the day number with up to three dots (or a count).
class _CompactContent extends StatelessWidget {
  const _CompactContent({
    required this.day,
    required this.inMonth,
    required this.isToday,
    required this.count,
  });

  final DateTime day;
  final bool inMonth;
  final bool isToday;
  final int count;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        _DayNumber(day: day, inMonth: inMonth, isToday: isToday),
        const Spacer(),
        SizedBox(
          height: 12,
          child: count == 0
              ? null
              : count > 3
              ? Text(
                  '$count',
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                    height: 1,
                  ),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < count; i++)
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 1.5),
                        decoration: BoxDecoration(
                          color: scheme.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }
}
