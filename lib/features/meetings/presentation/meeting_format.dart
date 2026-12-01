import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// `09:30–10:15`, `09:30`, or "All day" — in the meeting's own time zone, as
/// entered. The zone is appended when it differs from [viewerTimezone].
String meetingTimeLabel(
  AppLocalizations t, {
  MeetingTime? start,
  MeetingTime? end,
  String? timezone,
  String? viewerTimezone,
}) {
  if (start == null) return t.meetingsAllDay;
  final range = end == null ? start.wire : '${start.wire}–${end.wire}';
  if (timezone == null || timezone == viewerTimezone) return range;
  return '$range ($timezone)';
}

/// A timed meeting's start and end in the viewer's local time: [startsAt]
/// (the server's instant) and, with an [end] time, as long after it as the
/// meeting lasts. Null for a meeting without a time (or from a server that
/// does not send `starts_at`).
(DateTime, DateTime?)? meetingLocalSpan({
  required DateTime? startsAt,
  required MeetingTime? start,
  required MeetingTime? end,
}) {
  if (startsAt == null) return null;
  final from = startsAt.toLocal();
  if (start == null || end == null) return (from, null);
  final minutes = end.minutesOfDay - start.minutesOfDay;
  return (from, minutes > 0 ? from.add(Duration(minutes: minutes)) : null);
}

/// `HH:MM` of a local time.
String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// The day a meeting appears on for the viewer: its local start day, or the
/// entered date for a meeting without a time.
DateTime meetingLocalDay(MeetingListItem m) {
  final s = m.startsAt?.toLocal();
  return s == null ? m.date : DateTime(s.year, s.month, s.day);
}

/// `09:30–10:15` in the viewer's local time (or "All day"); when the meeting
/// was planned in another zone than [viewerTimezone], its own times and
/// zone follow in brackets: `15:30–16:15 (09:30–10:15 America/New_York)`.
String meetingLocalTimeLabel(
  AppLocalizations t, {
  required DateTime? startsAt,
  required MeetingTime? start,
  required MeetingTime? end,
  required String timezone,
  String? viewerTimezone,
}) {
  final span = meetingLocalSpan(startsAt: startsAt, start: start, end: end);
  if (span == null) {
    return meetingTimeLabel(
      t,
      start: start,
      end: end,
      timezone: timezone,
      viewerTimezone: viewerTimezone,
    );
  }
  final (from, to) = span;
  final local = to == null ? hhmm(from) : '${hhmm(from)}–${hhmm(to)}';
  if (viewerTimezone == null || timezone == viewerTimezone) return local;
  final own = meetingTimeLabel(t, start: start, end: end);
  return '$local ($own $timezone)';
}

/// Long form of a meeting day, e.g. "Tuesday, 22 September 2026".
String meetingDayLabel(BuildContext context, DateTime day) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return DateFormat.yMMMMEEEEd(locale).format(day);
}

/// Human-readable byte size.
String humanSize(int bytes) {
  const units = ['B', 'KiB', 'MiB', 'GiB'];
  var b = bytes.toDouble();
  var i = 0;
  while (b >= 1024 && i < units.length - 1) {
    b /= 1024;
    i++;
  }
  return '${b.toStringAsFixed(b < 10 && i > 0 ? 1 : 0)} ${units[i]}';
}

/// A message for a meeting write that failed, specific where the server's
/// code says what went wrong.
String meetingFailureMessage(AppLocalizations t, AppFailure failure) {
  if (failure is ConflictFailure) return t.meetingConflict;
  if (failure is ForbiddenFailure) return t.meetingErrForbidden;
  final code = failure.problem?.code;
  switch (code) {
    case 'not_media':
      return t.meetingErrNotMedia;
    case 'too_large':
      return t.meetingErrTooLarge;
    case 'unsupported_format':
      return t.meetingErrUnsupportedFormat;
    case 'invalid_encoding':
      return t.meetingErrEncoding;
    case 'invalid_times':
      return t.meetingEndBeforeStart;
    case 'invalid_timezone':
      return t.meetingErrTimezone;
    case 'mime_mismatch':
      return t.meetingErrMimeMismatch;
    case 'invitees_not_members':
      return t.meetingErrNotMembers;
    case 'host_required':
      return t.meetingErrHostRequired;
    case 'invalid_link':
      return t.meetingErrInvalidLink;
    case 'invalid_guest_mode':
      return t.meetingErrGuestMode;
    case 'calls_disabled':
      return t.callErrDisabled;
    case 'invalid_recurrence':
      final why = failure.problem?.detail ?? '';
      if (why.contains('date')) return t.meetingErrRecurrenceDate;
      if (why.contains('apply=following')) return t.meetingErrRecurrenceRule;
      return t.meetingErrRecurrence;
  }
  if (failure.problem?.status == 413) return t.meetingErrTooLarge;
  return failure.serverMessage ?? t.errUnknown;
}

/// Why a meeting form can't be saved yet.
enum MeetingFormError {
  titleRequired,
  dateRequired,
  endNeedsStart,
  endBeforeStart,
}

/// Validates the meeting details form: a title and a date are required; an
/// end time needs a start time and must come after it (same day).
MeetingFormError? validateMeetingForm({
  required String title,
  required DateTime? date,
  required MeetingTime? start,
  required MeetingTime? end,
}) {
  if (title.trim().isEmpty) return MeetingFormError.titleRequired;
  if (date == null) return MeetingFormError.dateRequired;
  if (end != null && start == null) return MeetingFormError.endNeedsStart;
  if (start != null && end != null && end.compareTo(start) <= 0) {
    return MeetingFormError.endBeforeStart;
  }
  return null;
}

String meetingFormErrorText(AppLocalizations t, MeetingFormError e) =>
    switch (e) {
      MeetingFormError.titleRequired => t.meetingTitleRequired,
      MeetingFormError.dateRequired => t.meetingDateRequired,
      MeetingFormError.endNeedsStart => t.meetingEndNeedsStart,
      MeetingFormError.endBeforeStart => t.meetingEndBeforeStart,
    };

/// Short weekday names, Monday first, in [locale].
List<String> isoWeekdayNames(String locale) => [
  // 2024-01-01 was a Monday.
  for (var i = 0; i < 7; i++)
    DateFormat.E(locale).format(DateTime(2024, 1, 1 + i)),
];

/// A repeat rule in words: "Every 2 weeks on Mon, Wed, until 31 Jan 2027".
/// [start] is the first meeting's date (its weekday or day of the month
/// applies when the rule names none).
String recurrenceSummary(
  AppLocalizations t,
  MeetingRecurrence r, {
  required String locale,
  DateTime? start,
}) {
  final names = isoWeekdayNames(locale);
  final parts = <String>[];
  switch (r.freq) {
    case RecurrenceFreq.daily:
      parts.add(
        r.interval == 1 ? t.recurrenceDaily : t.recurrenceEveryDays(r.interval),
      );
    case RecurrenceFreq.weekly:
      final days = r.weekdays.isNotEmpty
          ? r.weekdays
          : [if (start != null) start.weekday];
      final every = r.interval == 1
          ? t.recurrenceWeekly
          : t.recurrenceEveryWeeks(r.interval);
      parts.add(
        days.isEmpty
            ? every
            : '$every ${t.recurrenceOnDays(days.map((d) => names[d - 1]).join(', '))}',
      );
    case RecurrenceFreq.monthly:
      final every = r.interval == 1
          ? t.recurrenceMonthly
          : t.recurrenceEveryMonths(r.interval);
      parts.add(
        start == null ? every : '$every ${t.recurrenceOnDayOfMonth(start.day)}',
      );
  }
  final until = r.until;
  if (until != null) {
    parts.add(t.recurrenceUntil(DateFormat.yMMMd(locale).format(until)));
  }
  final count = r.count;
  if (count != null) parts.add(t.recurrenceTimes(count));
  return parts.join(', ');
}
