import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';

/// The longest guest name the server accepts.
const kGuestNameMaxLength = 60;

/// A guest's name as the server stores it: control characters dropped,
/// trimmed. Null when it is empty or longer than [kGuestNameMaxLength].
String? cleanGuestName(String raw) {
  final name = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F-\x9F]'), '').trim();
  final length = name.runes.length;
  if (length == 0 || length > kGuestNameMaxLength) return null;
  return name;
}

/// How guests get in: through the lobby (a moderator admits them) or
/// directly.
enum GuestEntry {
  lobby('lobby'),
  direct('direct');

  const GuestEntry(this.wire);
  final String wire;

  static GuestEntry fromWire(String? wire) =>
      wire == direct.wire ? direct : lobby;
}

/// `GET /api/v1/guest/meetings/{code}` — what the join page shows before
/// the guest gives his name.
class GuestMeetingInfo {
  const GuestMeetingInfo({
    required this.title,
    required this.entry,
    required this.callsEnabled,
    this.startsAt,
  });

  factory GuestMeetingInfo.fromJson(Map<String, dynamic> json) {
    final starts = json['starts_at'];
    return GuestMeetingInfo(
      title: json['title'] as String? ?? '',
      startsAt: starts is String ? DateTime.tryParse(starts) : null,
      entry: GuestEntry.fromWire(json['guest_mode'] as String?),
      callsEnabled: json['calls_enabled'] as bool? ?? false,
    );
  }

  final String title;

  /// When the meeting starts (UTC); null when it has no time.
  final DateTime? startsAt;
  final GuestEntry entry;

  /// Whether this instance has calls configured at all.
  final bool callsEnabled;
}

/// What an admitted guest needs to connect.
class GuestJoin {
  const GuestJoin({
    required this.meetingId,
    required this.meetingTitle,
    required this.serverUrl,
    required this.token,
    required this.identity,
    required this.name,
    required this.guestToken,
  });

  factory GuestJoin.fromJson(Map<String, dynamic> json) => GuestJoin(
    meetingId: json['meeting_id'] as String? ?? '',
    meetingTitle: json['meeting_title'] as String? ?? '',
    serverUrl: json['server_url'] as String? ?? '',
    token: json['token'] as String? ?? '',
    identity: json['identity'] as String? ?? '',
    name: json['name'] as String? ?? '',
    guestToken: json['guest_token'] as String? ?? '',
  );

  final String meetingId;
  final String meetingTitle;

  /// The media server's WebSocket URL.
  final String serverUrl;

  /// Access token for the meeting's room.
  final String token;

  /// The guest's identity in the room (`guest-<uuid>`).
  final String identity;
  final String name;

  /// Authorizes the guest chat endpoints.
  final String guestToken;

  /// The same, in the shape the call screen joins with.
  CallJoinInfo get callJoinInfo => CallJoinInfo(
    serverUrl: serverUrl,
    token: token,
    identity: identity,
    name: name,
    role: CallRole.guest,
    canModerate: false,
  );
}

/// Where a guest's join request stands.
enum GuestRequestStatus {
  waiting('waiting'),
  admitted('admitted'),
  rejected('rejected');

  const GuestRequestStatus(this.wire);
  final String wire;

  static GuestRequestStatus fromWire(String? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return waiting;
  }
}

/// `POST /api/v1/guest/join` and `GET /api/v1/guest/requests/{id}`.
class GuestJoinStatus {
  const GuestJoinStatus({
    required this.status,
    required this.meetingTitle,
    this.requestId,
    this.join,
  });

  factory GuestJoinStatus.fromJson(Map<String, dynamic> json) {
    final join = json['join'];
    return GuestJoinStatus(
      status: GuestRequestStatus.fromWire(json['status'] as String?),
      requestId: json['request_id'] as String?,
      meetingTitle: json['meeting_title'] as String? ?? '',
      join: join is Map<String, dynamic> ? GuestJoin.fromJson(join) : null,
    );
  }

  final GuestRequestStatus status;

  /// The lobby request to poll; null for a direct join.
  final String? requestId;
  final String meetingTitle;

  /// Set once admitted.
  final GuestJoin? join;
}
