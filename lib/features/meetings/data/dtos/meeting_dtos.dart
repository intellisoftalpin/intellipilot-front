import 'package:intellipilot/features/activity/data/dtos/activity_dtos.dart';

/// What a meeting file is to its meeting (`attachments.kind`).
enum ArtifactKind {
  recording('recording'),
  transcript('transcript'),
  summary('summary'),
  other('other');

  const ArtifactKind(this.wire);
  final String wire;

  /// Unknown or missing values read as [other] — a newer server may add kinds.
  static ArtifactKind fromWire(String? wire) {
    for (final k in values) {
      if (k.wire == wire) return k;
    }
    return other;
  }
}

/// The link sets a meeting carries; [wire] is the path segment of the
/// `/links/{kind}/{target_id}` endpoints.
enum MeetingLinkKind {
  participants('participants'),
  issues('issues'),
  epics('epics'),
  customers('customers');

  const MeetingLinkKind(this.wire);
  final String wire;
}

/// Which meetings the global calendar lists.
enum MeetingScope {
  /// Meetings the signed-in user is invited to (host, co-host, participant).
  invited('invited'),

  /// Every meeting the signed-in user may see.
  visible('visible');

  const MeetingScope(this.wire);
  final String wire;
}

/// How external guests (joining with the meeting's code) get into a call.
enum GuestMode {
  /// A host or co-host admits each guest.
  lobby('lobby'),

  /// Guests join straight away.
  direct('direct');

  const GuestMode(this.wire);
  final String wire;

  /// Unknown or missing values read as [lobby], the safer choice.
  static GuestMode fromWire(String? wire) =>
      wire == direct.wire ? direct : lobby;
}

/// How a meeting series repeats.
enum RecurrenceFreq {
  daily('daily'),
  weekly('weekly'),
  monthly('monthly');

  const RecurrenceFreq(this.wire);
  final String wire;

  static RecurrenceFreq fromWire(String? wire) {
    for (final f in values) {
      if (f.wire == wire) return f;
    }
    return weekly;
  }
}

/// The most occurrences a series may have, and the largest interval.
const kRecurrenceMaxCount = 500;
const kRecurrenceMaxInterval = 52;

/// A series' repeat rule. The first meeting's date is always the first
/// occurrence.
class MeetingRecurrence {
  const MeetingRecurrence({
    required this.freq,
    this.interval = 1,
    this.weekdays = const [],
    this.until,
    this.count,
  });

  factory MeetingRecurrence.fromJson(Map<String, dynamic> json) {
    final until = json['until'];
    return MeetingRecurrence(
      freq: RecurrenceFreq.fromWire(json['freq'] as String?),
      interval: (json['interval'] as num?)?.toInt() ?? 1,
      weekdays: [
        for (final d in json['weekdays'] as List<dynamic>? ?? const [])
          (d as num).toInt(),
      ]..sort(),
      until: until is String && until.isNotEmpty
          ? parseMeetingDate(until)
          : null,
      count: (json['count'] as num?)?.toInt(),
    );
  }

  final RecurrenceFreq freq;

  /// Every [interval] days / weeks / months (1–52).
  final int interval;

  /// Weekly only: ISO weekdays (1 = Monday … 7 = Sunday), sorted. Empty =
  /// the first meeting's weekday.
  final List<int> weekdays;

  /// The last possible date (inclusive), or null.
  final DateTime? until;

  /// The number of occurrences, the first included, or null.
  final int? count;

  Map<String, dynamic> toJson() => {
    'freq': freq.wire,
    'interval': interval,
    'weekdays': freq == RecurrenceFreq.weekly ? weekdays : const <int>[],
    'until': until == null ? null : formatMeetingDate(until!),
    'count': count,
  };

  @override
  bool operator ==(Object other) =>
      other is MeetingRecurrence &&
      other.freq == freq &&
      other.interval == interval &&
      other.until == until &&
      other.count == count &&
      _sameDays(other.weekdays, weekdays);

  static bool _sameDays(List<int> a, List<int> b) {
    final x = {...a};
    final y = {...b};
    return x.length == y.length && x.containsAll(y);
  }

  @override
  int get hashCode => Object.hash(
    freq,
    interval,
    until,
    count,
    Object.hashAllUnordered(
      weekdays.toSet(),
    ),
  );
}

/// Which occurrences of a series an edit or deletion touches.
enum MeetingApply {
  /// Only this meeting.
  thisMeeting('this'),

  /// This and every later occurrence.
  following('following');

  const MeetingApply(this.wire);
  final String wire;
}

DateTime? _instant(Object? raw) =>
    raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

/// The `project_id` filter value selecting meetings without a project.
const kNoProjectFilter = 'none';

/// A calendar day with no time of day. Meetings are kept on the date they
/// were entered — never shifted through a time zone — so the client only ever
/// deals in plain `YYYY-MM-DD` values.
DateTime parseMeetingDate(String iso) {
  final parts = iso.split('-');
  return DateTime(
    int.parse(parts[0]),
    int.parse(parts[1]),
    int.parse(parts[2]),
  );
}

String formatMeetingDate(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

/// A local wall-clock time, `HH:MM`, in the meeting's own time zone.
class MeetingTime implements Comparable<MeetingTime> {
  const MeetingTime(this.hour, this.minute);

  /// Accepts `HH:MM` and `HH:MM:SS`. Returns null for anything else.
  static MeetingTime? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final parts = raw.split(':');
    if (parts.length < 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return null;
    }
    return MeetingTime(h, m);
  }

  final int hour;
  final int minute;

  int get minutesOfDay => hour * 60 + minute;

  String get wire =>
      '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  @override
  int compareTo(MeetingTime other) =>
      minutesOfDay.compareTo(other.minutesOfDay);

  @override
  bool operator ==(Object other) =>
      other is MeetingTime && other.hour == hour && other.minute == minute;

  @override
  int get hashCode => Object.hash(hour, minute);

  @override
  String toString() => wire;
}

List<String> _ids(Object? raw) =>
    (raw as List<dynamic>? ?? const []).map((e) => e as String).toList();

/// One row of the calendar: the meeting without its long texts.
class MeetingListItem {
  const MeetingListItem({
    required this.id,
    required this.title,
    required this.date,
    required this.timezone,
    this.projectId,
    this.hostId,
    this.startTime,
    this.endTime,
    this.location = '',
    this.hasSummary = false,
    this.hasTranscript = false,
    this.recordingCount = 0,
    this.fileCount = 0,
    this.participantIds = const [],
    this.startsAt,
    this.liveSince,
    this.seriesId,
  });

  factory MeetingListItem.fromJson(Map<String, dynamic> json) =>
      MeetingListItem(
        id: json['id'] as String,
        projectId: json['project_id'] as String?,
        hostId: json['host_id'] as String?,
        title: json['title'] as String? ?? '',
        date: parseMeetingDate(json['meeting_date'] as String),
        startTime: MeetingTime.tryParse(json['start_time'] as String?),
        endTime: MeetingTime.tryParse(json['end_time'] as String?),
        timezone: json['timezone'] as String? ?? 'UTC',
        location: json['location'] as String? ?? '',
        hasSummary: json['has_summary'] as bool? ?? false,
        hasTranscript: json['has_transcript'] as bool? ?? false,
        recordingCount: (json['recording_count'] as num?)?.toInt() ?? 0,
        fileCount: (json['file_count'] as num?)?.toInt() ?? 0,
        participantIds: _ids(json['participant_ids']),
        startsAt: _instant(json['starts_at']),
        liveSince: _instant(json['live_since']),
        seriesId: json['series_id'] as String?,
      );

  final String id;

  /// Null for a meeting without a project.
  final String? projectId;

  /// The meeting's host (always one of [participantIds]), when known.
  final String? hostId;
  final String title;

  /// The calendar day, at local midnight (only y/m/d are meaningful).
  final DateTime date;
  final MeetingTime? startTime;
  final MeetingTime? endTime;
  final String timezone;
  final String location;
  final bool hasSummary;
  final bool hasTranscript;
  final int recordingCount;
  final int fileCount;
  final List<String> participantIds;

  /// The scheduled start as an instant; null without a start time.
  final DateTime? startsAt;

  /// When the meeting's call started; null when nobody is in it.
  final DateTime? liveSince;

  /// The recurring series this meeting is an occurrence of, or null.
  final String? seriesId;

  bool get isLive => liveSince != null;
  bool get isRecurring => seriesId != null;
}

/// Meetings on one calendar day, as counted by the server.
class MeetingDayCount {
  const MeetingDayCount({required this.date, required this.count});

  factory MeetingDayCount.fromJson(Map<String, dynamic> json) =>
      MeetingDayCount(
        date: parseMeetingDate(json['date'] as String),
        count: (json['count'] as num?)?.toInt() ?? 0,
      );

  final DateTime date;
  final int count;
}

/// `GET /meetings?from=&to=` — the meetings in range plus per-day counts.
class MeetingRange {
  const MeetingRange({required this.meetings, required this.days});

  factory MeetingRange.fromJson(Map<String, dynamic> json) => MeetingRange(
    meetings: (json['meetings'] as List<dynamic>? ?? const [])
        .map((e) => MeetingListItem.fromJson(e as Map<String, dynamic>))
        .toList(),
    days: (json['days'] as List<dynamic>? ?? const [])
        .map((e) => MeetingDayCount.fromJson(e as Map<String, dynamic>))
        .toList(),
  );

  final List<MeetingListItem> meetings;
  final List<MeetingDayCount> days;
}

/// A meeting with its minutes, links and files.
class Meeting {
  const Meeting({
    required this.id,
    required this.title,
    required this.date,
    required this.timezone,
    required this.version,
    required this.createdAt,
    required this.modifiedAt,
    this.startTime,
    this.endTime,
    this.location = '',
    this.description = '',
    this.summary = '',
    this.transcript = '',
    this.createdBy,
    this.projectId,
    this.hostId,
    this.cohostIds = const [],
    this.canModify = false,
    this.canDelete = false,
    this.participantIds = const [],
    this.issueIds = const [],
    this.epicIds = const [],
    this.customerIds = const [],
    this.artifacts = const [],
    this.guestMode = GuestMode.lobby,
    this.autoRecord = false,
    this.startsAt,
    this.liveSince,
    this.seriesId,
    this.recurrence,
    this.callsEnabled = false,
    this.canJoin = false,
    this.canModerate = false,
    this.guestCode,
  });

  factory Meeting.fromJson(Map<String, dynamic> json) => Meeting(
    id: json['id'] as String,
    projectId: json['project_id'] as String?,
    hostId: json['host_id'] as String?,
    cohostIds: _ids(json['cohost_ids']),
    canModify: json['can_modify'] as bool? ?? false,
    canDelete: json['can_delete'] as bool? ?? false,
    title: json['title'] as String? ?? '',
    date: parseMeetingDate(json['meeting_date'] as String),
    startTime: MeetingTime.tryParse(json['start_time'] as String?),
    endTime: MeetingTime.tryParse(json['end_time'] as String?),
    timezone: json['timezone'] as String? ?? 'UTC',
    location: json['location'] as String? ?? '',
    description: json['description'] as String? ?? '',
    summary: json['summary'] as String? ?? '',
    transcript: json['transcript'] as String? ?? '',
    createdBy: json['created_by'] as String?,
    participantIds: _ids(json['participant_ids']),
    issueIds: _ids(json['issue_ids']),
    epicIds: _ids(json['epic_ids']),
    customerIds: _ids(json['customer_ids']),
    version: (json['version'] as num?)?.toInt() ?? 0,
    createdAt: DateTime.parse(json['created_at'] as String),
    modifiedAt: DateTime.parse(json['modified_at'] as String),
    artifacts: (json['artifacts'] as List<dynamic>? ?? const [])
        .map((e) => Attachment.fromJson(e as Map<String, dynamic>))
        .toList(),
    guestMode: GuestMode.fromWire(json['guest_mode'] as String?),
    autoRecord: json['auto_record'] as bool? ?? false,
    startsAt: _instant(json['starts_at']),
    liveSince: _instant(json['live_since']),
    seriesId: json['series_id'] as String?,
    recurrence: json['recurrence'] is Map<String, dynamic>
        ? MeetingRecurrence.fromJson(json['recurrence'] as Map<String, dynamic>)
        : null,
    callsEnabled: json['calls_enabled'] as bool? ?? false,
    canJoin: json['can_join'] as bool? ?? false,
    canModerate: json['can_moderate'] as bool? ?? false,
    guestCode: json['guest_code'] as String?,
  );

  final String id;

  /// Null for a meeting without a project.
  final String? projectId;

  /// The meeting's host (always one of [participantIds]).
  final String? hostId;

  /// Participants who share the host's rights.
  final List<String> cohostIds;

  /// What the signed-in user may do with this meeting, as the server decided.
  final bool canModify;
  final bool canDelete;
  final String title;
  final DateTime date;
  final MeetingTime? startTime;
  final MeetingTime? endTime;
  final String timezone;
  final String location;
  final String description;

  /// Markdown.
  final String summary;

  /// Plain text.
  final String transcript;
  final String? createdBy;
  final List<String> participantIds;
  final List<String> issueIds;
  final List<String> epicIds;
  final List<String> customerIds;
  final int version;
  final DateTime createdAt;
  final DateTime modifiedAt;
  final List<Attachment> artifacts;

  /// How guests with the meeting's code get into the call.
  final GuestMode guestMode;

  /// Whether the call is recorded as soon as it starts.
  final bool autoRecord;

  /// The scheduled start as an instant; null without a start time.
  final DateTime? startsAt;

  /// When the call started; null when nobody is in it.
  final DateTime? liveSince;

  /// The instance has calls configured.
  final bool callsEnabled;

  /// The signed-in user may join this meeting's call.
  final bool canJoin;

  /// The signed-in user has host rights in the call (host, co-host or
  /// superadmin).
  final bool canModerate;

  /// The code guests join with — only sent to moderators.
  final String? guestCode;

  bool get isLive => liveSince != null;

  /// The recurring series this meeting belongs to, or null.
  final String? seriesId;

  /// The series' repeat rule, or null for a one-off meeting.
  final MeetingRecurrence? recurrence;

  bool get isRecurring => seriesId != null;

  /// A copy with a new guest code (after regenerating it).
  Meeting withGuestCode(String code) => Meeting(
    id: id,
    title: title,
    date: date,
    timezone: timezone,
    version: version,
    createdAt: createdAt,
    modifiedAt: modifiedAt,
    startTime: startTime,
    endTime: endTime,
    location: location,
    description: description,
    summary: summary,
    transcript: transcript,
    createdBy: createdBy,
    projectId: projectId,
    hostId: hostId,
    cohostIds: cohostIds,
    canModify: canModify,
    canDelete: canDelete,
    participantIds: participantIds,
    issueIds: issueIds,
    epicIds: epicIds,
    customerIds: customerIds,
    artifacts: artifacts,
    guestMode: guestMode,
    autoRecord: autoRecord,
    startsAt: startsAt,
    liveSince: liveSince,
    seriesId: seriesId,
    recurrence: recurrence,
    callsEnabled: callsEnabled,
    canJoin: canJoin,
    canModerate: canModerate,
    guestCode: code,
  );

  /// The strong revision token the server expects in `If-Match`. Rebuilt from
  /// the body rather than read off the header — see `canonicalEtag`.
  String get etag => '"$id:$version"';

  List<Attachment> artifactsOf(ArtifactKind kind) =>
      artifacts.where((a) => ArtifactKind.fromWire(a.kind) == kind).toList();

  bool get hasProjectLinks =>
      issueIds.isNotEmpty || epicIds.isNotEmpty || customerIds.isNotEmpty;

  List<String> idsOf(MeetingLinkKind kind) => switch (kind) {
    MeetingLinkKind.participants => participantIds,
    MeetingLinkKind.issues => issueIds,
    MeetingLinkKind.epics => epicIds,
    MeetingLinkKind.customers => customerIds,
  };
}

/// `POST /meetings`.
class CreateMeetingRequest {
  const CreateMeetingRequest({
    required this.title,
    required this.date,
    this.startTime,
    this.endTime,
    this.timezone,
    this.location = '',
    this.description = '',
    this.projectId,
    this.participantIds = const [],
    this.cohostIds = const [],
    this.guestMode,
    this.autoRecord,
    this.recurrence,
  });

  final String title;
  final DateTime date;

  /// Makes the meeting the first of a series.
  final MeetingRecurrence? recurrence;
  final MeetingTime? startTime;
  final MeetingTime? endTime;
  final String? timezone;
  final String location;
  final String description;

  /// Left to the server's default when null.
  final GuestMode? guestMode;
  final bool? autoRecord;

  /// Null creates a meeting without a project.
  final String? projectId;

  /// Invitees besides the creator, who always becomes the host.
  final List<String> participantIds;
  final List<String> cohostIds;

  Map<String, dynamic> toJson() => {
    'title': title,
    'meeting_date': formatMeetingDate(date),
    if (startTime != null) 'start_time': startTime!.wire,
    if (startTime != null && endTime != null) 'end_time': endTime!.wire,
    if (timezone != null) 'timezone': timezone,
    if (location.isNotEmpty) 'location': location,
    if (description.isNotEmpty) 'description': description,
    'project_id': projectId,
    if (participantIds.isNotEmpty) 'participant_ids': participantIds,
    if (cohostIds.isNotEmpty) 'cohost_ids': cohostIds,
    'guest_mode': ?guestMode?.wire,
    'auto_record': ?autoRecord,
    'recurrence': ?recurrence?.toJson(),
  };
}

/// `PATCH /meetings/{id}`. Only the set fields are sent. The details dialog
/// always sends both times, so clearing one is an explicit `null`.
class UpdateMeetingRequest {
  const UpdateMeetingRequest({
    this.title,
    this.date,
    this.setTimes = false,
    this.startTime,
    this.endTime,
    this.timezone,
    this.location,
    this.description,
    this.summary,
    this.transcript,
    this.setProject = false,
    this.projectId,
    this.participantIds,
    this.cohostIds,
    this.guestMode,
    this.autoRecord,
    this.setRecurrence = false,
    this.recurrence,
  });

  final String? title;

  /// When true, [recurrence] is sent as given: a rule starts or changes the
  /// series, `null` stops repeating. On an occurrence this needs
  /// [MeetingApply.following].
  final bool setRecurrence;
  final MeetingRecurrence? recurrence;
  final DateTime? date;

  /// When true, [startTime] / [endTime] are sent as given, `null` clearing.
  final bool setTimes;
  final MeetingTime? startTime;
  final MeetingTime? endTime;
  final String? timezone;
  final String? location;
  final String? description;
  final String? summary;
  final String? transcript;

  /// When true, [projectId] is sent as given: an id moves the meeting into
  /// that project, `null` detaches it.
  final bool setProject;
  final String? projectId;

  /// When set, replaces the invitee / co-host sets.
  final List<String>? participantIds;
  final List<String>? cohostIds;
  final GuestMode? guestMode;
  final bool? autoRecord;

  Map<String, dynamic> toJson() => {
    'title': ?title,
    if (date != null) 'meeting_date': formatMeetingDate(date!),
    if (setTimes) ...{
      'start_time': startTime?.wire,
      'end_time': startTime == null ? null : endTime?.wire,
    },
    'timezone': ?timezone,
    'location': ?location,
    'description': ?description,
    'summary': ?summary,
    'transcript': ?transcript,
    if (setProject) 'project_id': projectId,
    'participant_ids': ?participantIds,
    'cohost_ids': ?cohostIds,
    'guest_mode': ?guestMode?.wire,
    'auto_record': ?autoRecord,
    if (setRecurrence) 'recurrence': recurrence?.toJson(),
  };
}
