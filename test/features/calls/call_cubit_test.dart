import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/guest_call_repository.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';

import '../meetings/fake_meetings_repository.dart';
import 'call_fakes.dart';

Meeting _meeting({bool canModerate = false}) => Meeting(
  id: 'm1',
  title: 'Standup',
  date: DateTime(2026, 11, 30),
  timezone: 'UTC',
  version: 1,
  createdAt: DateTime(2026),
  modifiedAt: DateTime(2026),
  callsEnabled: true,
  canJoin: true,
  canModerate: canModerate,
);

void main() {
  late FakeCallRepository calls;
  late FakeCallMedia media;
  late FakeMeetingsRepository meetings;
  late CallCubit cubit;
  late List<CallNotice> notices;
  late StreamSubscription<CallNotice> noticeSub;

  setUp(() {
    calls = FakeCallRepository();
    media = FakeCallMedia();
    meetings = FakeMeetingsRepository()..detail = _meeting();
    cubit = CallCubit(
      calls: calls,
      meetings: meetings,
      media: media,
      meetingId: 'm1',
      clock: () => DateTime.utc(2026, 11, 30, 9, 15),
    );
    notices = [];
    noticeSub = cubit.notices.listen(notices.add);
  });

  tearDown(() async {
    await noticeSub.cancel();
    await cubit.close();
  });

  Future<void> joinDefault({bool micOn = true, bool cameraOn = false}) =>
      cubit.join(
        CallJoinOptions(
          micOn: micOn,
          cameraOn: cameraOn,
          microphoneId: 'mic-2',
          cameraId: 'cam-1',
        ),
      );

  test('loads the title and rights of the meeting', () async {
    meetings.detail = _meeting(canModerate: true);
    await cubit.loadMeeting();
    expect(cubit.state.title, 'Standup');
    expect(cubit.state.canModerate, isTrue);
    expect(cubit.state.phase, CallPhase.prejoin);
  });

  test('joins: token, connect, chat history, then the chosen media', () async {
    calls.history = [chatMessage('c1')];
    await joinDefault(cameraOn: true);
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.connected);
    expect(cubit.state.identity, 'me');
    expect(media.log, [
      'stopPreview',
      'connect wss://lk.example tok',
      'mic true mic-2',
      'camera true cam-1',
    ]);
    expect(cubit.state.micOn, isTrue);
    expect(cubit.state.cameraOn, isTrue);
    expect(cubit.state.chat.map((m) => m.id), ['c1']);
    // History is not "unread".
    expect(cubit.state.unreadChat, 0);
  });

  test('a refused join fails with the server failure', () async {
    calls.joinResult = Err(coded('calls_disabled', 409));
    await joinDefault();
    expect(cubit.state.phase, CallPhase.failed);
    expect(cubit.state.failure?.problem?.code, 'calls_disabled');
    expect(media.log, ['stopPreview']);
    cubit.retry();
    expect(cubit.state.phase, CallPhase.prejoin);
  });

  test(
    'a media server that cannot be reached fails as a network failure',
    () async {
      media.connectError = Exception('ws closed');
      await joinDefault();
      expect(cubit.state.phase, CallPhase.failed);
      expect(cubit.state.failure, isA<NetworkFailure>());
    },
  );

  test('a denied microphone is reported, the call goes on', () async {
    media.micError = const CallMediaException(
      CallMediaErrorKind.permissionDenied,
    );
    await joinDefault();
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.connected);
    expect(cubit.state.micOn, isFalse);
    expect(notices.single, isA<CallMediaFailed>());
    final n = notices.single as CallMediaFailed;
    expect(n.source, CallTrackSource.microphone);
    expect(n.kind, CallMediaErrorKind.permissionDenied);
  });

  test('a microphone turned off by someone else is "muted by host"', () async {
    await joinDefault();
    // The server mutes the track: the media layer reports it off.
    media.setLocal(
      const CallPeer(identity: 'me', name: 'Me Myself', isLocal: true),
    );
    media.emit(const CallPeersChanged());
    await pumpEventQueue();
    expect(
      notices.whereType<CallMutedByHost>().single.source,
      CallTrackSource.microphone,
    );
    expect(cubit.state.micOn, isFalse);

    // Muting oneself is not.
    notices.clear();
    await cubit.toggleMic();
    await cubit.toggleMic();
    media.emit(const CallPeersChanged());
    await pumpEventQueue();
    expect(notices, isEmpty);
    expect(media.log.where((l) => l.startsWith('mic')), [
      'mic true mic-2',
      'mic true mic-2',
      'mic false mic-2',
    ]);
  });

  test('chat: live messages dedupe by id and count as unread', () async {
    final sentByMe = chatMessage('c2', identity: 'me', name: 'Me Myself');
    calls.onSend = (_) => sentByMe;
    await joinDefault();
    await pumpEventQueue();

    media.emit(CallDataReceived(CallTopics.chat, chatBytes(chatMessage('c1'))));
    // The same message relayed twice.
    media.emit(CallDataReceived(CallTopics.chat, chatBytes(chatMessage('c1'))));
    await pumpEventQueue();
    expect(cubit.state.chat.map((m) => m.id), ['c1']);
    expect(cubit.state.unreadChat, 1);

    // Own message: REST answer and the relay are one message, never unread.
    expect(await cubit.sendChat('  hello  '), isNull);
    expect(calls.sent, ['hello']);
    media.emit(CallDataReceived(CallTopics.chat, chatBytes(sentByMe)));
    await pumpEventQueue();
    expect(cubit.state.chat.map((m) => m.id), ['c1', 'c2']);
    expect(cubit.state.unreadChat, 1);

    cubit.togglePanel(CallPanel.chat);
    expect(cubit.state.unreadChat, 0);
    expect(cubit.state.panel, CallPanel.chat);
    cubit.togglePanel(CallPanel.chat);
    expect(cubit.state.panel, CallPanel.none);
  });

  test('blank or garbage chat is ignored', () async {
    await joinDefault();
    expect(await cubit.sendChat('   '), isNull);
    expect(calls.sent, isEmpty);
    media.emit(
      CallDataReceived(CallTopics.chat, Uint8List.fromList(utf8.encode('{'))),
    );
    await pumpEventQueue();
    expect(cubit.state.chat, isEmpty);
  });

  test(
    'a host asking to unmute shows a prompt that unmutes on accept',
    () async {
      await joinDefault(micOn: false);
      media.emit(CallDataReceived(CallTopics.askUnmute, Uint8List(0)));
      await pumpEventQueue();
      expect(cubit.state.askUnmute, isTrue);
      await cubit.answerUnmute(unmute: true);
      expect(cubit.state.askUnmute, isFalse);
      expect(cubit.state.micOn, isTrue);
    },
  );

  test('changed roles refetch the rights', () async {
    await joinDefault();
    expect(cubit.state.canModerate, isFalse);
    meetings.detail = _meeting(canModerate: true);
    media.emit(CallDataReceived(CallTopics.roles, Uint8List(0)));
    await pumpEventQueue();
    expect(cubit.state.canModerate, isTrue);
  });

  test('raising and lowering the hand sets the timestamp attribute', () async {
    await joinDefault(micOn: false);
    await cubit.toggleHand();
    expect(cubit.state.handRaised, isTrue);
    expect(media.log.last, 'hand 2026-11-30T09:15:00.000Z');
    await cubit.toggleHand();
    expect(cubit.state.handRaised, isFalse);
    expect(media.log.last, 'hand -');
  });

  test('the hand queue is ordered by when hands went up', () async {
    await joinDefault(micOn: false);
    media.peerList = [
      media.local,
      CallPeer(
        identity: 'b',
        name: 'B',
        handRaisedAt: DateTime.utc(2026, 1, 1, 10, 5),
      ),
      const CallPeer(identity: 'c', name: 'C'),
      CallPeer(
        identity: 'a',
        name: 'A',
        handRaisedAt: DateTime.utc(2026, 1, 1, 10, 1),
      ),
    ];
    media.emit(const CallPeersChanged());
    await pumpEventQueue();
    expect(cubit.state.handQueue.map((p) => p.identity), ['a', 'b']);
  });

  test('reconnecting and back', () async {
    await joinDefault();
    media.emit(const CallReconnecting());
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.reconnecting);
    media.emit(const CallReconnected());
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.connected);
  });

  for (final reason in [
    CallEndReason.removed,
    CallEndReason.ended,
    CallEndReason.connectionLost,
  ]) {
    test('the room closing ends the call: $reason', () async {
      await joinDefault();
      media.emit(CallDisconnected(reason));
      await pumpEventQueue();
      expect(cubit.state.phase, CallPhase.ended);
      expect(cubit.state.endReason, reason);
    });
  }

  test('leaving ends the call as "left"', () async {
    await joinDefault();
    await cubit.leave();
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.ended);
    expect(cubit.state.endReason, CallEndReason.left);
  });

  test('moderation goes to the server; failures become notices', () async {
    await joinDefault();
    await cubit.moderate(
      CallModeration.mute,
      identity: 'u2',
      source: CallTrackSource.camera,
    );
    expect(calls.moderations.single.toJson(), {
      'action': 'mute',
      'identity': 'u2',
      'source': 'camera',
    });
    calls.moderateFailure = coded('not_in_call', 404);
    final f = await cubit.moderate(CallModeration.remove, identity: 'u2');
    expect(f, isNotNull);
    await pumpEventQueue();
    expect(notices.whereType<CallActionFailed>(), hasLength(1));
  });

  test('ending for everyone asks the server, then leaves', () async {
    await joinDefault();
    expect(await cubit.endForAll(), isNull);
    expect(calls.moderations.single.action, CallModeration.end);
    await pumpEventQueue();
    expect(cubit.state.phase, CallPhase.ended);
    expect(cubit.state.endReason, CallEndReason.left);
  });

  test('blocked audio shows until started', () async {
    await joinDefault();
    media.emit(const CallAudioPlayback(playing: false));
    await pumpEventQueue();
    expect(cubit.state.audioBlocked, isTrue);
    await cubit.startAudio();
    expect(cubit.state.audioBlocked, isFalse);
    expect(media.log.last, 'startAudio');
  });

  test('device selection is remembered', () async {
    await joinDefault();
    await cubit.selectDevice(
      const CallDevice(id: 'spk', label: 'Desk', kind: CallDeviceKind.speaker),
    );
    expect(cubit.state.speakerId, 'spk');
    expect(media.log.last, 'select speaker spk');
  });

  test('closing releases the media', () async {
    await joinDefault();
    await cubit.close();
    expect(media.disposed, isTrue);
  });

  test('the presenter is whoever shares a screen with a stream', () async {
    await joinDefault();
    await cubit.toggleScreenShare();
    expect(cubit.state.sharing, isTrue);
    // Sharing without a received stream has no stage yet.
    expect(cubit.state.presenter, isNull);
  });

  group('lobby (moderators)', () {
    const modInfo = CallJoinInfo(
      serverUrl: 'wss://lk.example',
      token: 'tok',
      identity: 'me',
      name: 'Me Myself',
      role: CallRole.host,
      canModerate: true,
    );

    test('joining as a moderator fetches the lobby and announces it', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..waiting = [lobbyRequest('r1', 'Ann')];
      await joinDefault();
      await pumpEventQueue();
      expect(cubit.state.lobby.map((r) => r.name), ['Ann']);
      final arrived = notices.whereType<CallLobbyWaiting>().toList();
      expect(arrived.map((n) => n.request.id), ['r1']);
    });

    test('a lobby message refetches; only new guests are announced', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..waiting = [lobbyRequest('r1', 'Ann')];
      await joinDefault();
      await pumpEventQueue();
      final before = calls.lobbyCalls;
      calls.waiting = [lobbyRequest('r1', 'Ann'), lobbyRequest('r2', 'Bea')];
      media.emit(CallDataReceived(CallTopics.lobby, utf8.encode('{}')));
      await pumpEventQueue();
      expect(calls.lobbyCalls, before + 1);
      expect(cubit.state.lobby, hasLength(2));
      expect(
        notices.whereType<CallLobbyWaiting>().map((n) => n.request.id),
        ['r1', 'r2'],
      );
    });

    test('opening the participants panel refetches', () async {
      calls.joinResult = const Ok(modInfo);
      await joinDefault();
      await pumpEventQueue();
      final before = calls.lobbyCalls;
      cubit.togglePanel(CallPanel.participants);
      await pumpEventQueue();
      expect(calls.lobbyCalls, before + 1);
    });

    test('admit, deny and admit all', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..waiting = [
          lobbyRequest('r1', 'Ann'),
          lobbyRequest('r2', 'Bea'),
          lobbyRequest('r3', 'Cid'),
        ];
      await joinDefault();
      await pumpEventQueue();
      expect(await cubit.decideLobby('r1', admit: false), isNull);
      expect(cubit.state.lobby.map((r) => r.id), ['r2', 'r3']);
      await cubit.admitAll();
      expect(calls.decisions, [('r1', false), ('r2', true), ('r3', true)]);
      expect(cubit.state.lobby, isEmpty);
    });

    test('a request that is gone leaves the list quietly', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..waiting = [lobbyRequest('r1', 'Ann')];
      await joinDefault();
      await pumpEventQueue();
      calls.decideFailure = coded('not_found', 404);
      expect(await cubit.decideLobby('r1', admit: true), isNull);
      expect(cubit.state.lobby, isEmpty);
      await pumpEventQueue();
      expect(notices.whereType<CallActionFailed>(), isEmpty);
    });

    test('other failures become notices and keep the request', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..waiting = [lobbyRequest('r1', 'Ann')];
      await joinDefault();
      await pumpEventQueue();
      calls.decideFailure = coded('forbidden', 403);
      expect(await cubit.decideLobby('r1', admit: true), isNotNull);
      expect(cubit.state.lobby, hasLength(1));
      await pumpEventQueue();
      expect(notices.whereType<CallActionFailed>(), hasLength(1));
    });

    test('non-moderators never ask for the lobby', () async {
      await joinDefault();
      cubit.togglePanel(CallPanel.participants);
      media.emit(CallDataReceived(CallTopics.lobby, utf8.encode('{}')));
      await pumpEventQueue();
      expect(calls.lobbyCalls, 0);
    });

    test('moderators refetch periodically while in the call', () {
      fakeAsync((async) {
        final c = CallCubit(
          calls: calls..joinResult = const Ok(modInfo),
          media: FakeCallMedia(),
          meetingId: 'm1',
          lobbyPollInterval: const Duration(seconds: 10),
        );
        unawaited(c.join(const CallJoinOptions(micOn: false)));
        async.flushMicrotasks();
        expect(calls.lobbyCalls, 1);
        async.elapse(const Duration(seconds: 25));
        expect(calls.lobbyCalls, 3);
        unawaited(c.leave());
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 30));
        expect(calls.lobbyCalls, 3);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });
  });

  group('guests', () {
    test('a guest joins with his admission and chats by guest token', () async {
      final guests = FakeGuestRepository()..history = [chatMessage('c1')];
      final guestMedia = FakeCallMedia();
      final c = CallCubit(
        calls: GuestCallRepository(guests, admission: guestAdmission),
        media: guestMedia,
        meetingId: '',
        title: 'Standup',
        lobbyPollInterval: null,
      );
      addTearDown(c.close);
      // No meeting to load without an account.
      await c.loadMeeting();
      expect(c.state.title, 'Standup');
      await c.join(const CallJoinOptions(micOn: false));
      await pumpEventQueue();
      expect(c.state.phase, CallPhase.connected);
      expect(c.state.identity, 'guest-1');
      expect(c.state.canModerate, isFalse);
      expect(guestMedia.log, contains('connect wss://lk.example guest-tok'));
      expect(guests.chatTokens, ['gt']);
      expect(c.state.chat.map((m) => m.id), ['c1']);
      expect(await c.sendChat(' hello '), isNull);
      expect(guests.sent, [('gt', 'hello')]);
      // Role changes mean nothing to a guest.
      guestMedia.emit(CallDataReceived(CallTopics.roles, utf8.encode('{}')));
      await pumpEventQueue();
      expect(c.state.canModerate, isFalse);
    });

    test('without an admission joining is refused', () async {
      final c = CallCubit(
        calls: GuestCallRepository(FakeGuestRepository()),
        media: FakeCallMedia(),
        meetingId: '',
      );
      addTearDown(c.close);
      await c.join(const CallJoinOptions());
      expect(c.state.phase, CallPhase.failed);
    });
  });

  group('recording', () {
    const modInfo = CallJoinInfo(
      serverUrl: 'wss://lk.example',
      token: 'tok',
      identity: 'me',
      name: 'Me Myself',
      role: CallRole.host,
      canModerate: true,
    );

    test('moderators start and stop; the room flag shows it', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..recordingAvailable = true;
      await joinDefault();
      await pumpEventQueue();
      expect(cubit.state.recordingAvailable, isTrue);
      expect(cubit.state.recordingActive, isFalse);

      expect(await cubit.toggleRecording(), isNull);
      expect(calls.recordingRequests, [true]);
      // Starting: the server knows before the room is flagged.
      expect(cubit.state.recordingActive, isTrue);
      expect(cubit.state.recording, isFalse);
      expect(cubit.state.recordingBusy, isFalse);

      media
        ..recording = true
        ..emit(const CallRecordingChanged(recording: true));
      await pumpEventQueue();
      expect(cubit.state.recording, isTrue);
      expect(notices.whereType<CallRecordingStarted>(), hasLength(1));

      expect(await cubit.toggleRecording(), isNull);
      expect(calls.recordingRequests, [true, false]);
      expect(cubit.state.serverRecording, isNull);
      media
        ..recording = false
        ..emit(const CallRecordingChanged(recording: false));
      await pumpEventQueue();
      expect(cubit.state.recordingActive, isFalse);
      // Status changes refresh the call state for moderators.
      expect(calls.rosterCalls, greaterThanOrEqualTo(3));
    });

    test('a refused start is a notice with its code', () async {
      calls
        ..joinResult = const Ok(modInfo)
        ..recordingAvailable = true
        ..recordingFailure = coded('recording_running', 409);
      await joinDefault();
      final failure = await cubit.toggleRecording();
      await pumpEventQueue();
      expect(failure?.problem?.code, 'recording_running');
      expect(cubit.state.recordingBusy, isFalse);
      final failed = notices.whereType<CallActionFailed>().single;
      expect(failed.failure.problem?.code, 'recording_running');
    });

    test('joining a call already recorded tells once', () async {
      media.recording = true;
      await joinDefault();
      // The media layer also reports it right after connecting.
      media.emit(const CallRecordingChanged(recording: true));
      await pumpEventQueue();
      expect(cubit.state.recording, isTrue);
      expect(notices.whereType<CallRecordingStarted>(), hasLength(1));
    });

    test('participants see the flag but neither ask nor record', () async {
      await joinDefault();
      expect(await cubit.toggleRecording(), isNull);
      media.emit(const CallRecordingChanged(recording: true));
      await pumpEventQueue();
      expect(cubit.state.recording, isTrue);
      expect(notices.whereType<CallRecordingStarted>(), hasLength(1));
      expect(calls.recordingRequests, isEmpty);
      expect(calls.rosterCalls, 0);
    });
  });
}
