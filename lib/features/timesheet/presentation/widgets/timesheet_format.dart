import 'package:intellipilot/features/timesheet/data/dtos/timesheet_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// `2h 30m` / `45m` / `0m` from a minute count.
String fmtMins(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '${m}m';
  if (m == 0) return '${h}h';
  return '${h}h ${m}m';
}

/// Parse a user-typed duration into minutes (1..1440), or null when invalid.
///
/// Accepts decimal hours ("3.5", "3,58") and hour/minute notation ("3h 35m",
/// "2h", "45m", case-insensitive, spaces optional).
int? parseDurationInput(String raw) {
  final s = raw.trim().toLowerCase();
  if (s.isEmpty) return null;
  final hm = RegExp(
    r'^(?:(\d{1,3})\s*h)?\s*(?:(\d{1,4})\s*m)?$',
  ).firstMatch(s);
  if (hm != null && (hm.group(1) != null || hm.group(2) != null)) {
    final h = int.tryParse(hm.group(1) ?? '0') ?? 0;
    final m = int.tryParse(hm.group(2) ?? '0') ?? 0;
    final total = h * 60 + m;
    if (total <= 0) return null;
    return total.clamp(1, 1440);
  }
  final hours = double.tryParse(s.replaceAll(',', '.'));
  if (hours == null || hours <= 0) return null;
  return (hours * 60).round().clamp(1, 1440);
}

String isoDate(int y, int m, int d) =>
    '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';

int lastDay(int y, int m) => DateTime(y, m + 1, 0).day;

String isoFrom(DateTime d) => isoDate(d.year, d.month, d.day);

/// Unfilled working days that are strictly in the past (before today). Today —
/// and any future day — is excluded, so the "unfilled timesheet" warning only
/// fires once a working day has actually passed unfilled. ISO `yyyy-MM-dd`
/// strings compare lexicographically, so a plain string compare is correct.
List<String> pastMissingDays(Iterable<String> missingDays) {
  final todayIso = isoFrom(DateTime.now());
  return [
    for (final d in missingDays)
      if (d.compareTo(todayIso) < 0) d,
  ];
}

IconData kindIcon(EntryKind kind) => switch (kind) {
  EntryKind.work => Icons.work_outline,
  EntryKind.meeting => Icons.groups_outlined,
  EntryKind.vacation => Icons.beach_access_outlined,
  EntryKind.illness => Icons.sick_outlined,
  EntryKind.dayOff => Icons.weekend_outlined,
  EntryKind.holiday => Icons.celebration_outlined,
};

String kindLabel(AppLocalizations t, EntryKind kind) => switch (kind) {
  EntryKind.work => t.ttKindWork,
  EntryKind.meeting => t.ttKindMeeting,
  EntryKind.vacation => t.ttKindVacation,
  EntryKind.illness => t.ttKindIllness,
  EntryKind.dayOff => t.ttKindDayOff,
  EntryKind.holiday => t.ttKindHoliday,
};

String meetingTypeLabel(AppLocalizations t, MeetingType type) => switch (type) {
  MeetingType.daily => t.ttMeetingDaily,
  MeetingType.planning => t.ttMeetingPlanning,
  MeetingType.troubleshooting => t.ttMeetingTroubleshooting,
  MeetingType.retro => t.ttMeetingRetro,
  MeetingType.refinement => t.ttMeetingRefinement,
  MeetingType.other => t.ttMeetingOther,
};
