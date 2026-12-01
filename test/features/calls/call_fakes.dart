import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';

const joinInfo = CallJoinInfo(
  serverUrl: 'wss://lk.example',
  token: 'tok',
  identity: 'me',
  name: 'Me Myself',
  role: CallRole.participant,
  canModerate: false,
);

CallChatMessage chatMessage(
  String id, {
  String identity = 'u2',
  String name = 'Bob',
  String text = 'hi',
  DateTime? at,
}) => CallChatMessage(
  id: id,
  identity: identity,
  name: name,
  text: text,
  sentAt: at ?? DateTime.utc(2026, 11, 30, 10),
);

Uint8List chatBytes(CallChatMessage m) => Uint8List.fromList(
  utf8.encode(
    jsonEncode({
      'id': m.id,
      'identity': m.identity,
      'name': m.name,
      'user_id': m.userId,
      'text': m.text,
      'sent_at': m.sentAt.toIso8601String(),
    }),
  ),
);

AppFailure coded(String code, int status) {
  final problem = Problem(
    type: 'https://intellipilot.dev/problems/$code',
    title: code,
    status: status,
  );
  return switch (status) {
    409 => ConflictFailure(problem: problem),
    429 => RateLimitedFailure(problem: problem),
    422 => ValidationFailure(fieldErrors: const [], problem: problem),
    403 => ForbiddenFailure(problem: problem),
    404 => NotFoundFailure(problem: problem),
    _ => ServerFailure(problem: problem),
  };
}

/// Records calls; answers from settable fields.
class FakeCallRepository extends Fake implements CallRepository {
  Result<CallJoinInfo, AppFailure> joinResult = const Ok(joinInfo);
  List<CallChatMessage> history = [];
  final List<CallModerationRequest> moderations = [];
  AppFailure? moderateFailure;
  final List<String> sent = [];
  CallChatMessage Function(String text)? onSend;
  String nextGuestCode = 'zzz-zzzz-zzz';

  /// The call state's recording fields; [rosterCalls] counts fetches.
  bool recordingAvailable = false;
  CallRecording? serverRecording;
  int rosterCalls = 0;
  final List<bool> recordingRequests = [];
  AppFailure? recordingFailure;

  @override
  Future<Result<CallRoster, AppFailure>> roster(String meetingId) async {
    rosterCalls++;
    return Ok(
      CallRoster(
        canModerate: true,
        recordingAvailable: recordingAvailable,
        recording: serverRecording,
      ),
    );
  }

  @override
  Future<Result<CallRecording?, AppFailure>> setRecording(
    String meetingId, {
    required bool start,
  }) async {
    recordingRequests.add(start);
    final f = recordingFailure;
    if (f != null) return Err(f);
    serverRecording = start
        ? CallRecording(
            id: 'rec1',
            status: CallRecordingStatus.starting,
            startedAt: DateTime.utc(2026, 11, 30, 10),
          )
        : null;
    return Ok(serverRecording);
  }

  /// The lobby as the server holds it; [lobbyCalls] counts fetches.
  List<CallLobbyRequest> waiting = [];
  int lobbyCalls = 0;
  final List<(String, bool)> decisions = [];
  AppFailure? decideFailure;

  @override
  Future<Result<List<CallLobbyRequest>, AppFailure>> lobby(
    String meetingId,
  ) async {
    lobbyCalls++;
    return Ok([...waiting]);
  }

  @override
  Future<Result<Unit, AppFailure>> decideLobby(
    String meetingId,
    String requestId, {
    required bool admit,
  }) async {
    decisions.add((requestId, admit));
    final f = decideFailure;
    if (f != null) return Err(f);
    waiting = waiting.where((r) => r.id != requestId).toList();
    return const Ok(Unit.instance);
  }

  @override
  Future<Result<CallJoinInfo, AppFailure>> join(String meetingId) async =>
      joinResult;

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(
    String meetingId,
  ) async => Ok(history);

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String meetingId,
    String text,
  ) async {
    sent.add(text);
    final make = onSend;
    if (make == null) return const Err(ServerFailure());
    return Ok(make(text));
  }

  @override
  Future<Result<Unit, AppFailure>> moderate(
    String meetingId,
    CallModerationRequest request,
  ) async {
    moderations.add(request);
    final f = moderateFailure;
    return f == null ? const Ok(Unit.instance) : Err(f);
  }

  @override
  Future<Result<String, AppFailure>> regenerateGuestCode(
    String meetingId,
  ) async => Ok(nextGuestCode);
}

/// A scripted room: tests set [peers] and push [events].
class FakeCallMedia implements CallMedia {
  final _events = StreamController<CallMediaEvent>.broadcast();
  List<CallPeer> peerList = [];
  final List<String> log = [];
  Exception? connectError;
  CallMediaException? micError;
  CallMediaException? cameraError;
  List<CallDevice> deviceList = const [];
  bool disposed = false;
  bool shareScreen = true;

  /// The room's recording flag.
  @override
  bool recording = false;

  /// The local participant as the fake keeps it.
  CallPeer local = const CallPeer(
    identity: 'me',
    name: 'Me Myself',
    isLocal: true,
  );

  void setLocal(CallPeer p) {
    local = p;
    peerList = [p, ...peerList.where((x) => !x.isLocal)];
  }

  void emit(CallMediaEvent e) => _events.add(e);

  @override
  Stream<CallMediaEvent> get events => _events.stream;

  @override
  List<CallPeer> get peers => peerList;

  @override
  bool get canShareScreen => shareScreen;

  @override
  bool get canSelectSpeaker => true;

  CallPeer _copyLocal({
    bool? mic,
    bool? cam,
    bool? share,
    DateTime? hand,
    bool clearHand = false,
  }) => CallPeer(
    identity: local.identity,
    name: local.name,
    isLocal: true,
    role: local.role,
    micOn: mic ?? local.micOn,
    cameraOn: cam ?? local.cameraOn,
    screenSharing: share ?? local.screenSharing,
    handRaisedAt: clearHand ? null : (hand ?? local.handRaisedAt),
  );

  @override
  Future<void> connect(String url, String token) async {
    log.add('connect $url $token');
    final e = connectError;
    if (e != null) throw e;
    setLocal(local);
  }

  @override
  Future<void> disconnect() async {
    log.add('disconnect');
    emit(const CallDisconnected(CallEndReason.left));
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled, {String? deviceId}) async {
    log.add('mic $enabled ${deviceId ?? '-'}');
    final e = micError;
    if (e != null) throw e;
    setLocal(_copyLocal(mic: enabled));
  }

  @override
  Future<void> setCameraEnabled(bool enabled, {String? deviceId}) async {
    log.add('camera $enabled ${deviceId ?? '-'}');
    final e = cameraError;
    if (e != null) throw e;
    setLocal(_copyLocal(cam: enabled));
  }

  @override
  Future<void> setScreenShareEnabled(bool enabled) async {
    log.add('share $enabled');
    setLocal(_copyLocal(share: enabled));
  }

  @override
  Future<void> setHandRaised(DateTime? at) async {
    log.add('hand ${at?.toIso8601String() ?? '-'}');
    setLocal(_copyLocal(hand: at, clearHand: at == null));
  }

  @override
  Future<List<CallDevice>> listDevices() async => deviceList;

  @override
  Future<void> selectDevice(CallDevice device) async =>
      log.add('select ${device.kind.name} ${device.id}');

  @override
  Future<void> startAudio() async => log.add('startAudio');

  @override
  Future<CallVideoHandle> startPreview({String? cameraId}) async {
    log.add('preview ${cameraId ?? '-'}');
    return _Handle();
  }

  @override
  Future<void> stopPreview() async => log.add('stopPreview');

  @override
  Future<void> dispose() async {
    disposed = true;
    await _events.close();
  }
}

class _Handle implements CallVideoHandle {}

CallLobbyRequest lobbyRequest(String id, String name) => CallLobbyRequest(
  id: id,
  name: name,
  requestedAt: DateTime.utc(2026, 11, 30, 10),
);

const guestAdmission = GuestJoin(
  meetingId: 'm1',
  meetingTitle: 'Standup',
  serverUrl: 'wss://lk.example',
  token: 'guest-tok',
  identity: 'guest-1',
  name: 'Ann',
  guestToken: 'gt',
);

GuestMeetingInfo guestInfo({
  bool callsEnabled = true,
  GuestEntry entry = GuestEntry.lobby,
  DateTime? startsAt,
}) => GuestMeetingInfo(
  title: 'Standup',
  startsAt: startsAt,
  entry: entry,
  callsEnabled: callsEnabled,
);

/// Answers from settable fields; [polls] answers successive polls in turn
/// (the last one repeats).
class FakeGuestRepository implements GuestRepository {
  Result<GuestMeetingInfo, AppFailure> info = Ok(guestInfo());
  Result<GuestJoinStatus, AppFailure> joinResult = const Ok(
    GuestJoinStatus(
      status: GuestRequestStatus.admitted,
      meetingTitle: 'Standup',
      join: guestAdmission,
    ),
  );
  List<Result<GuestJoinStatus, AppFailure>> polls = [];
  int pollCount = 0;
  final List<(String, String)> joins = [];
  final List<(String, String)> sent = [];
  final List<String> chatTokens = [];
  List<CallChatMessage> history = [];

  static const waiting = Ok<GuestJoinStatus, AppFailure>(
    GuestJoinStatus(
      status: GuestRequestStatus.waiting,
      requestId: 'r1',
      meetingTitle: 'Standup',
    ),
  );

  @override
  Future<Result<GuestMeetingInfo, AppFailure>> meeting(String code) async =>
      info;

  @override
  Future<Result<GuestJoinStatus, AppFailure>> join(
    String code,
    String name,
  ) async {
    joins.add((code, name));
    return joinResult;
  }

  @override
  Future<Result<GuestJoinStatus, AppFailure>> poll(String requestId) async {
    final i = pollCount < polls.length ? pollCount : polls.length - 1;
    pollCount++;
    return polls.isEmpty ? waiting : polls[i];
  }

  final List<String> cancelled = [];

  @override
  Future<Result<Unit, AppFailure>> cancel(String requestId) async {
    cancelled.add(requestId);
    return const Ok(Unit.instance);
  }

  @override
  Future<Result<List<CallChatMessage>, AppFailure>> chat(
    String guestToken,
  ) async {
    chatTokens.add(guestToken);
    return Ok(history);
  }

  @override
  Future<Result<CallChatMessage, AppFailure>> sendChat(
    String guestToken,
    String text,
  ) async {
    sent.add((guestToken, text));
    return Ok(
      CallChatMessage(
        id: 'g${sent.length}',
        identity: 'guest-1',
        name: 'Ann',
        text: text,
        sentAt: DateTime.utc(2026, 11, 30, 10, 5),
      ),
    );
  }
}
