import 'dart:convert';

/// Someone's role in a call, as the server names it in join answers and in
/// participant metadata.
enum CallRole {
  host('host'),
  cohost('cohost'),
  participant('participant'),
  admin('admin'),
  guest('guest');

  const CallRole(this.wire);
  final String wire;

  /// Unknown or missing values read as [participant].
  static CallRole fromWire(String? wire) {
    for (final r in values) {
      if (r.wire == wire) return r;
    }
    return participant;
  }

  /// Host rights in the call.
  bool get moderates => this == host || this == cohost || this == admin;
}

DateTime? _instant(Object? raw) =>
    raw is String && raw.isNotEmpty ? DateTime.tryParse(raw) : null;

/// `POST /meetings/{id}/call/join` — where and how to connect.
class CallJoinInfo {
  const CallJoinInfo({
    required this.serverUrl,
    required this.token,
    required this.identity,
    required this.name,
    required this.role,
    required this.canModerate,
  });

  factory CallJoinInfo.fromJson(Map<String, dynamic> json) => CallJoinInfo(
    serverUrl: json['server_url'] as String? ?? '',
    token: json['token'] as String? ?? '',
    identity: json['identity'] as String? ?? '',
    name: json['name'] as String? ?? '',
    role: CallRole.fromWire(json['role'] as String?),
    canModerate: json['can_moderate'] as bool? ?? false,
  );

  /// The media server's WebSocket URL.
  final String serverUrl;

  /// Short-lived access token for the meeting's room.
  final String token;

  /// The signed-in user's identity in the room (their user id).
  final String identity;
  final String name;
  final CallRole role;
  final bool canModerate;
}

/// What the server says about a participant's metadata:
/// `{"user_id": "...", "role": "host|cohost|participant|admin|guest"}`.
class CallParticipantMeta {
  const CallParticipantMeta({this.userId, this.role = CallRole.participant});

  /// Lenient: anything unreadable gives the default (a participant).
  factory CallParticipantMeta.parse(String? metadata) {
    if (metadata == null || metadata.isEmpty) {
      return const CallParticipantMeta();
    }
    try {
      final json = jsonDecode(metadata);
      if (json is! Map<String, dynamic>) return const CallParticipantMeta();
      final userId = json['user_id'];
      return CallParticipantMeta(
        userId: userId is String && userId.isNotEmpty ? userId : null,
        role: CallRole.fromWire(json['role'] as String?),
      );
    } on FormatException {
      return const CallParticipantMeta();
    }
  }

  /// Null for a guest.
  final String? userId;
  final CallRole role;
}

/// One person in `GET /meetings/{id}/call`.
class CallRosterEntry {
  const CallRosterEntry({
    required this.identity,
    required this.name,
    required this.role,
    this.userId,
    this.handRaisedAt,
  });

  factory CallRosterEntry.fromJson(Map<String, dynamic> json) =>
      CallRosterEntry(
        identity: json['identity'] as String? ?? '',
        name: json['name'] as String? ?? '',
        userId: json['user_id'] as String?,
        role: CallRole.fromWire(json['role'] as String?),
        handRaisedAt: _instant(json['hand_raised_at']),
      );

  final String identity;
  final String name;
  final String? userId;
  final CallRole role;
  final DateTime? handRaisedAt;
}

/// Where a call's recording stands on the server.
enum CallRecordingStatus {
  starting('starting'),
  active('active'),
  ending('ending');

  const CallRecordingStatus(this.wire);
  final String wire;

  /// Unknown values read as [active].
  static CallRecordingStatus fromWire(String? wire) {
    for (final s in values) {
      if (s.wire == wire) return s;
    }
    return active;
  }
}

/// A call's running recording (`RecordingDto`).
class CallRecording {
  const CallRecording({
    required this.id,
    required this.status,
    required this.startedAt,
    this.startedBy,
  });

  factory CallRecording.fromJson(Map<String, dynamic> json) => CallRecording(
    id: json['id'] as String? ?? '',
    status: CallRecordingStatus.fromWire(json['status'] as String?),
    startedBy: json['started_by'] as String?,
    startedAt: _instant(json['started_at']) ?? DateTime.utc(1970),
  );

  final String id;
  final CallRecordingStatus status;

  /// Who started it; null for an automatic recording.
  final String? startedBy;
  final DateTime startedAt;
}

/// `GET /meetings/{id}/call` — who is in the call right now.
class CallRoster {
  const CallRoster({
    required this.canModerate,
    this.liveSince,
    this.participants = const [],
    this.recordingAvailable = false,
    this.recording,
  });

  factory CallRoster.fromJson(Map<String, dynamic> json) {
    final recording = json['recording'];
    return CallRoster(
      liveSince: _instant(json['live_since']),
      canModerate: json['can_moderate'] as bool? ?? false,
      participants: (json['participants'] as List<dynamic>? ?? const [])
          .map((e) => CallRosterEntry.fromJson(e as Map<String, dynamic>))
          .toList(),
      recordingAvailable: json['recording_available'] as bool? ?? false,
      recording: recording is Map<String, dynamic>
          ? CallRecording.fromJson(recording)
          : null,
    );
  }

  final DateTime? liveSince;
  final bool canModerate;
  final List<CallRosterEntry> participants;

  /// Recording is set up on this instance (moderators may start one).
  final bool recordingAvailable;

  /// The running recording, if any.
  final CallRecording? recording;
}

/// One message of the in-call chat.
class CallChatMessage {
  const CallChatMessage({
    required this.id,
    required this.identity,
    required this.name,
    required this.text,
    required this.sentAt,
    this.userId,
  });

  factory CallChatMessage.fromJson(Map<String, dynamic> json) =>
      CallChatMessage(
        id: json['id'] as String,
        identity: json['identity'] as String? ?? '',
        name: json['name'] as String? ?? '',
        userId: json['user_id'] as String?,
        text: json['text'] as String? ?? '',
        sentAt: DateTime.parse(json['sent_at'] as String),
      );

  /// A message relayed as room data (`pilot.chat`); null when the payload
  /// is not a chat message.
  static CallChatMessage? tryDecode(List<int> bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes));
      if (json is! Map<String, dynamic>) return null;
      return CallChatMessage.fromJson(json);
    } on Object {
      return null;
    }
  }

  final String id;
  final String identity;
  final String name;
  final String? userId;
  final String text;
  final DateTime sentAt;
}

/// A guest waiting in the lobby — `GET /meetings/{id}/call/lobby`.
class CallLobbyRequest {
  const CallLobbyRequest({
    required this.id,
    required this.name,
    required this.requestedAt,
  });

  factory CallLobbyRequest.fromJson(Map<String, dynamic> json) =>
      CallLobbyRequest(
        id: json['id'] as String,
        name: json['name'] as String? ?? '',
        requestedAt: _instant(json['requested_at']) ?? DateTime.utc(1970),
      );

  final String id;
  final String name;
  final DateTime requestedAt;
}

/// The longest chat message the server accepts.
const kCallChatMaxLength = 4000;

/// What a moderator can do to the call or to someone in it.
enum CallModeration {
  mute('mute'),
  muteAll('mute_all'),
  askUnmute('ask_unmute'),
  lowerHand('lower_hand'),
  remove('remove'),
  end('end');

  const CallModeration(this.wire);
  final String wire;
}

/// Which published track a `mute` action targets.
enum CallTrackSource {
  microphone('microphone'),
  camera('camera'),
  screenShare('screen_share');

  const CallTrackSource(this.wire);
  final String wire;
}

/// Body of `POST /meetings/{id}/call/moderate`.
class CallModerationRequest {
  const CallModerationRequest(this.action, {this.identity, this.source});

  final CallModeration action;
  final String? identity;
  final CallTrackSource? source;

  Map<String, dynamic> toJson() => {
    'action': action.wire,
    'identity': ?identity,
    'source': ?source?.wire,
  };
}

/// Room data topics the server sends.
abstract final class CallTopics {
  /// A stored chat message (same JSON as the chat endpoints).
  static const chat = 'pilot.chat';

  /// A host asks this participant to unmute.
  static const askUnmute = 'pilot.ask_unmute';

  /// Co-hosts or invitees changed: refetch the meeting and its rights.
  static const roles = 'pilot.roles';

  /// The lobby changed (a guest is waiting, or a request was decided):
  /// moderators refetch it.
  static const lobby = 'pilot.lobby';
}

/// The participant attribute holding a raised hand's UTC time (empty when
/// lowered).
const kHandAttribute = 'hand';
