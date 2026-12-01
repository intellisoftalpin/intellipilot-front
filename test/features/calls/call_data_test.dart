import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/network/api_client.dart';
import 'package:intellipilot/core/network/api_config.dart';
import 'package:intellipilot/core/utils/uuid_gen.dart';
import 'package:intellipilot/features/calls/data/call_repository_impl.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/data/guest_repository_impl.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';

class _Adapter implements HttpClientAdapter {
  _Adapter(this.respond);
  final ResponseBody Function(RequestOptions) respond;
  final List<RequestOptions> requests = [];

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<dynamic>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: ['application/json'],
  },
);

(CallRepositoryImpl, _Adapter) _repo(ResponseBody Function(RequestOptions) r) {
  final adapter = _Adapter(r);
  final dio = Dio()..httpClientAdapter = adapter;
  return (
    CallRepositoryImpl(
      ApiClient(
        config: const ApiConfig(baseUrl: 'http://localhost'),
        uuidGen: const DefaultUuidGen(),
        tokenProvider: () => null,
        dio: dio,
      ),
    ),
    adapter,
  );
}

const _msg = {
  'id': 'c1',
  'identity': 'u1',
  'name': 'Ada',
  'user_id': 'u1',
  'text': 'hello',
  'sent_at': '2026-11-30T10:00:00Z',
};

void main() {
  group('call DTOs', () {
    test('join info', () {
      final j = CallJoinInfo.fromJson({
        'server_url': 'wss://lk',
        'token': 't',
        'identity': 'u1',
        'name': 'Ada',
        'role': 'cohost',
        'can_moderate': true,
      });
      expect(j.serverUrl, 'wss://lk');
      expect(j.role, CallRole.cohost);
      expect(j.role.moderates, isTrue);
      expect(j.canModerate, isTrue);
    });

    test('participant metadata is read leniently', () {
      final m = CallParticipantMeta.parse('{"user_id":"u1","role":"host"}');
      expect(m.userId, 'u1');
      expect(m.role, CallRole.host);
      final guest = CallParticipantMeta.parse('{"role":"guest"}');
      expect(guest.userId, isNull);
      expect(guest.role, CallRole.guest);
      expect(CallParticipantMeta.parse('nope').role, CallRole.participant);
      expect(CallParticipantMeta.parse(null).role, CallRole.participant);
      expect(CallRole.fromWire('future-role'), CallRole.participant);
    });

    test('roster', () {
      final r = CallRoster.fromJson({
        'live_since': '2026-11-30T09:00:00Z',
        'can_moderate': false,
        'participants': [
          {
            'identity': 'u1',
            'name': 'Ada',
            'user_id': 'u1',
            'role': 'participant',
            'hand_raised_at': '2026-11-30T09:05:00Z',
          },
          {'identity': 'g1', 'name': 'Guest', 'role': 'guest'},
        ],
      });
      expect(r.liveSince, DateTime.utc(2026, 11, 30, 9));
      expect(r.participants.first.handRaisedAt, isNotNull);
      expect(r.participants.last.userId, isNull);
      expect(r.participants.last.role, CallRole.guest);
    });

    test('chat message from JSON and from room data', () {
      final m = CallChatMessage.fromJson(_msg);
      expect(m.sentAt, DateTime.utc(2026, 11, 30, 10));
      final d = CallChatMessage.tryDecode(utf8.encode(jsonEncode(_msg)));
      expect(d?.id, 'c1');
      expect(CallChatMessage.tryDecode(utf8.encode('[1]')), isNull);
      expect(CallChatMessage.tryDecode(const [0xff, 0xfe]), isNull);
    });

    test('moderation body leaves out what is not set', () {
      expect(const CallModerationRequest(CallModeration.muteAll).toJson(), {
        'action': 'mute_all',
      });
      expect(
        const CallModerationRequest(
          CallModeration.mute,
          identity: 'u2',
          source: CallTrackSource.screenShare,
        ).toJson(),
        {'action': 'mute', 'identity': 'u2', 'source': 'screen_share'},
      );
    });

    test('capture errors are classified', () {
      CallMediaErrorKind k(String s) =>
          CallMediaException.from(Exception(s)).kind;
      expect(
        k('NotAllowedError: Permission denied'),
        CallMediaErrorKind.permissionDenied,
      );
      expect(
        k('NotFoundError: Requested device not found'),
        CallMediaErrorKind.notFound,
      );
      expect(
        k('NotReadableError: Could not start video source'),
        CallMediaErrorKind.inUse,
      );
      expect(k('boom'), CallMediaErrorKind.other);
    });
  });

  group('meeting call fields', () {
    Map<String, dynamic> base() => {
      'id': 'm1',
      'meeting_date': '2026-11-30',
      'version': 1,
      'created_at': '2026-01-01T00:00:00Z',
      'modified_at': '2026-01-01T00:00:00Z',
    };

    test('a meeting without call fields reads as no calls', () {
      final m = Meeting.fromJson(base());
      expect(m.callsEnabled, isFalse);
      expect(m.canJoin, isFalse);
      expect(m.isLive, isFalse);
      expect(m.guestMode, GuestMode.lobby);
      expect(m.guestCode, isNull);
    });

    test('call fields are read', () {
      final m = Meeting.fromJson({
        ...base(),
        'guest_mode': 'direct',
        'auto_record': true,
        'starts_at': '2026-11-30T09:00:00Z',
        'live_since': '2026-11-30T09:01:00Z',
        'calls_enabled': true,
        'can_join': true,
        'can_moderate': true,
        'guest_code': 'bcd-fghj-kmn',
      });
      expect(m.guestMode, GuestMode.direct);
      expect(m.autoRecord, isTrue);
      expect(m.startsAt, DateTime.utc(2026, 11, 30, 9));
      expect(m.isLive, isTrue);
      expect(m.canModerate, isTrue);
      expect(m.withGuestCode('xxx-xxxx-xxx').guestCode, 'xxx-xxxx-xxx');
      expect(m.withGuestCode('x').guestMode, GuestMode.direct);
    });

    test('list items carry the live state', () {
      final i = MeetingListItem.fromJson({
        'id': 'm1',
        'meeting_date': '2026-11-30',
        'live_since': '2026-11-30T09:01:00Z',
      });
      expect(i.isLive, isTrue);
      expect(i.startsAt, isNull);
    });

    test('create and update send guest mode and auto-record', () {
      final c = CreateMeetingRequest(
        title: 't',
        date: DateTime(2026, 11, 30),
        guestMode: GuestMode.direct,
        autoRecord: true,
      ).toJson();
      expect(c['guest_mode'], 'direct');
      expect(c['auto_record'], isTrue);
      final c2 = CreateMeetingRequest(
        title: 't',
        date: DateTime(2026, 11, 30),
      ).toJson();
      expect(c2.containsKey('guest_mode'), isFalse);
      final u = const UpdateMeetingRequest(
        guestMode: GuestMode.lobby,
        autoRecord: false,
      ).toJson();
      expect(u, {'guest_mode': 'lobby', 'auto_record': false});
    });
  });

  group('CallRepositoryImpl', () {
    test('join posts to the call and parses the answer', () async {
      final (repo, http) = _repo(
        (_) => _json({
          'server_url': 'wss://lk',
          'token': 't',
          'identity': 'u1',
          'name': 'Ada',
          'role': 'host',
          'can_moderate': true,
        }),
      );
      final res = await repo.join('m1');
      expect(res.valueOrNull?.role, CallRole.host);
      expect(http.requests.single.method, 'POST');
      expect(
        http.requests.single.path,
        endsWith('/api/v1/meetings/m1/call/join'),
      );
    });

    test('calls_disabled comes back as a coded conflict', () async {
      final (repo, _) = _repo(
        (_) => _json({
          'type': 'https://intellipilot.dev/problems/calls_disabled',
          'title': 'Calls are not available',
          'status': 409,
        }, status: 409),
      );
      final f = (await repo.join('m1')).failureOrNull;
      expect(f, isA<ConflictFailure>());
      expect(f?.problem?.code, 'calls_disabled');
    });

    test('moderate sends the action; 204 is success', () async {
      final (repo, http) = _repo(
        (_) => ResponseBody.fromString('', 204),
      );
      final res = await repo.moderate(
        'm1',
        const CallModerationRequest(CallModeration.lowerHand, identity: 'u2'),
      );
      expect(res.failureOrNull, isNull);
      expect(http.requests.single.path, endsWith('/meetings/m1/call/moderate'));
      expect(http.requests.single.data, {
        'action': 'lower_hand',
        'identity': 'u2',
      });
    });

    test('chat history, send and the guest code', () async {
      final (repo, http) = _repo((o) {
        if (o.path.endsWith('/guest-code')) {
          return _json({'guest_code': 'new-code-xyz'});
        }
        if (o.method == 'POST') return _json(_msg, status: 201);
        return _json({
          'messages': [_msg],
        });
      });
      expect((await repo.chat('m1')).valueOrNull?.single.text, 'hello');
      expect((await repo.sendChat('m1', 'hello')).valueOrNull?.id, 'c1');
      expect(http.requests[1].data, {'text': 'hello'});
      expect(
        (await repo.regenerateGuestCode('m1')).valueOrNull,
        'new-code-xyz',
      );
      expect(http.requests.last.path, endsWith('/meetings/m1/guest-code'));
    });

    test('roster', () async {
      final (repo, http) = _repo(
        (_) => _json({
          'live_since': null,
          'can_moderate': true,
          'participants': <Object>[],
        }),
      );
      final r = (await repo.roster('m1')).valueOrNull;
      expect(r?.canModerate, isTrue);
      expect(http.requests.single.path, endsWith('/meetings/m1/call'));
    });

    test('an unreadable body is a failure, not a throw', () async {
      final (repo, _) = _repo((_) => _json(<Object>[]));
      expect((await repo.join('m1')).failureOrNull, isA<UnknownFailure>());
    });

    test('call state with recording; start and stop', () async {
      final (repo, http) = _repo((o) {
        if (o.method == 'POST') {
          return (o.data as Map)['action'] == 'start'
              ? _json({
                  'id': 'rec1',
                  'status': 'starting',
                  'started_by': 'u1',
                  'started_at': '2026-11-30T10:00:00Z',
                }, status: 201)
              : ResponseBody.fromString('', 204);
        }
        return _json({
          'live_since': '2026-11-30T09:00:00Z',
          'can_moderate': true,
          'participants': <Object>[],
          'recording_available': true,
          'recording': {
            'id': 'rec1',
            'status': 'active',
            'started_by': null,
            'started_at': '2026-11-30T10:00:00Z',
          },
        });
      });
      final r = (await repo.roster('m1')).valueOrNull;
      expect(r?.recordingAvailable, isTrue);
      expect(r?.recording?.status, CallRecordingStatus.active);
      expect(r?.recording?.startedBy, isNull);
      final started = await repo.setRecording('m1', start: true);
      expect(started.valueOrNull?.status, CallRecordingStatus.starting);
      expect(http.requests.last.path, endsWith('/meetings/m1/call/recording'));
      expect(http.requests.last.data, {'action': 'start'});
      final stopped = await repo.setRecording('m1', start: false);
      expect(stopped.failureOrNull, isNull);
      expect(stopped.valueOrNull, isNull);
      expect(http.requests.last.data, {'action': 'stop'});
    });

    test('lobby list and decisions', () async {
      final (repo, http) = _repo((o) {
        if (o.method == 'POST') return ResponseBody.fromString('', 204);
        return _json({
          'requests': [
            {
              'id': 'r1',
              'name': 'Ann',
              'requested_at': '2026-11-30T10:00:00Z',
            },
          ],
        });
      });
      final list = (await repo.lobby('m1')).valueOrNull;
      expect(list?.single.name, 'Ann');
      expect(list?.single.requestedAt, DateTime.utc(2026, 11, 30, 10));
      expect(http.requests.single.path, endsWith('/meetings/m1/call/lobby'));
      final res = await repo.decideLobby('m1', 'r1', admit: true);
      expect(res.failureOrNull, isNull);
      expect(http.requests.last.path, endsWith('/meetings/m1/call/lobby/r1'));
      expect(http.requests.last.data, {'admit': true});
    });
  });

  group('GuestRepositoryImpl', () {
    (GuestRepositoryImpl, _Adapter) guestRepo(
      ResponseBody Function(RequestOptions) r,
    ) {
      final adapter = _Adapter(r);
      final dio = Dio()..httpClientAdapter = adapter;
      return (
        GuestRepositoryImpl(
          ApiClient(
            config: const ApiConfig(baseUrl: 'http://localhost'),
            uuidGen: const DefaultUuidGen(),
            tokenProvider: () => null,
            dio: dio,
          ),
        ),
        adapter,
      );
    }

    const join = {
      'meeting_id': 'm1',
      'meeting_title': 'Standup',
      'server_url': 'wss://lk',
      'token': 't',
      'identity': 'guest-1',
      'name': 'Ann',
      'guest_token': 'gt',
    };

    test('meeting info by code', () async {
      final (repo, http) = guestRepo(
        (_) => _json({
          'title': 'Standup',
          'starts_at': '2026-12-03T14:30:00Z',
          'guest_mode': 'direct',
          'calls_enabled': true,
        }),
      );
      final info = (await repo.meeting('bcd-fghj-kmn')).valueOrNull;
      expect(info?.title, 'Standup');
      expect(info?.startsAt, DateTime.utc(2026, 12, 3, 14, 30));
      expect(info?.entry, GuestEntry.direct);
      expect(info?.callsEnabled, isTrue);
      expect(
        http.requests.single.path,
        endsWith('/api/v1/guest/meetings/bcd-fghj-kmn'),
      );
    });

    test('an unknown code is not found', () async {
      final (repo, _) = guestRepo(
        (_) => ResponseBody.fromString(
          jsonEncode({
            'type': 'https://intellipilot.dev/problems/invalid_code',
            'title': 'No meeting has this code',
            'status': 404,
          }),
          404,
          headers: {
            Headers.contentTypeHeader: ['application/problem+json'],
          },
        ),
      );
      expect(
        (await repo.meeting('nope')).failureOrNull,
        isA<NotFoundFailure>(),
      );
    });

    test('join: admitted and waiting; polling', () async {
      var waiting = false;
      final (repo, http) = guestRepo((o) {
        if (waiting) {
          return _json({
            'status': 'waiting',
            'request_id': 'r1',
            'meeting_title': 'Standup',
            'join': null,
          }, status: o.method == 'POST' ? 202 : 200);
        }
        return _json({
          'status': 'admitted',
          'request_id': null,
          'meeting_title': 'Standup',
          'join': join,
        });
      });
      final admitted = (await repo.join('bcd-fghj-kmn', 'Ann')).valueOrNull;
      expect(admitted?.status, GuestRequestStatus.admitted);
      expect(admitted?.join?.guestToken, 'gt');
      expect(admitted?.join?.callJoinInfo.role, CallRole.guest);
      expect(http.requests.single.data, {
        'code': 'bcd-fghj-kmn',
        'name': 'Ann',
      });

      waiting = true;
      final queued = (await repo.join('bcd-fghj-kmn', 'Ann')).valueOrNull;
      expect(queued?.status, GuestRequestStatus.waiting);
      expect(queued?.requestId, 'r1');
      expect(queued?.join, isNull);
      expect((await repo.poll('r1')).valueOrNull?.requestId, 'r1');
      expect(http.requests.last.path, endsWith('/api/v1/guest/requests/r1'));
      waiting = false;
      expect((await repo.cancel('r1')).failureOrNull, isNull);
      expect(http.requests.last.method, 'DELETE');
      expect(http.requests.last.path, endsWith('/api/v1/guest/requests/r1'));
    });

    test('chat goes with the guest token', () async {
      final (repo, http) = guestRepo((o) {
        if (o.method == 'POST') return _json(_msg, status: 201);
        return _json({
          'messages': [_msg],
        });
      });
      expect((await repo.chat('gt')).valueOrNull?.single.text, 'hello');
      expect(http.requests.last.path, endsWith('/api/v1/guest/chat'));
      expect(http.requests.last.queryParameters, {'guest_token': 'gt'});
      expect((await repo.sendChat('gt', 'hello')).valueOrNull?.id, 'c1');
      expect(http.requests.last.queryParameters, {'guest_token': 'gt'});
      expect(http.requests.last.data, {'text': 'hello'});
    });
  });
}
