import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';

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
