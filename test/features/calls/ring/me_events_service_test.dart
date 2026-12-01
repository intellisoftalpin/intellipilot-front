import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/core/network/sse/sse_frame.dart';

SseFrame _event(Map<String, dynamic> json) =>
    SseFrame(event: 'event', data: jsonEncode(json));

void main() {
  group('parsing', () {
    test('the four kinds and junk', () {
      final ring = MeEvent.parse(
        jsonEncode({
          'event': 'meeting.ring',
          'meeting_id': 'm1',
          'project_id': 'p1',
          'title': 'Standup',
          'starts_at': '2026-12-01T09:00:00Z',
        }),
      );
      expect(ring, isA<MeetingRing>());
      final r = ring! as MeetingRing;
      expect(
        (r.meetingId, r.projectId, r.title, r.startsAt),
        ('m1', 'p1', 'Standup', DateTime.utc(2026, 12, 1, 9)),
      );
      final live = MeEvent.parse('{"event":"meeting.live","meeting_id":"m1"}');
      expect((live! as MeetingLiveChanged).live, isTrue);
      final ended = MeEvent.parse(
        '{"event":"meeting.ended","meeting_id":"m1"}',
      );
      expect((ended! as MeetingLiveChanged).live, isFalse);
      final lobby =
          MeEvent.parse(
                jsonEncode({
                  'event': 'lobby.request',
                  'meeting_id': 'm1',
                  'title': 'Standup',
                  'name': 'Ann',
                }),
              )!
              as LobbyRequested;
      expect((lobby.name, lobby.title), ('Ann', 'Standup'));
      expect(MeEvent.parse('{"event":"other","meeting_id":"m1"}'), isNull);
      expect(MeEvent.parse('{"event":"meeting.live"}'), isNull);
      expect(MeEvent.parse('not json'), isNull);
      expect(MeEvent.parse('[1]'), isNull);
    });

    test('backoff doubles up to 30 s', () {
      expect(
        [for (var i = 1; i <= 6; i++) MeEventsService.backoff(i).inSeconds],
        [2, 4, 8, 16, 30, 30],
      );
    });
  });

  group('connection', () {
    late List<StreamController<SseFrame>> connections;
    late List<(Uri, String?)> attempts;
    late List<Duration> waits;
    late Completer<void> wait;
    late MeEventsService service;
    late List<MeEvent> got;

    setUp(() {
      connections = [];
      attempts = [];
      waits = [];
      wait = Completer<void>();
      got = [];
      var token = 0;
      service = MeEventsService(
        baseUrl: () => 'https://pilot.example',
        tokenProvider: () => 'tok${++token}',
        connect: (url, {bearerToken}) {
          attempts.add((url, bearerToken));
          final c = StreamController<SseFrame>();
          connections.add(c);
          return c.stream;
        },
        delay: (d) {
          waits.add(d);
          wait = Completer<void>();
          return wait.future;
        },
      );
      service.events.listen(got.add);
    });

    tearDown(() => service.dispose());

    test('connects with a fresh token and passes events on', () async {
      service.start();
      await pumpEventQueue();
      expect(
        attempts.single.$1.toString(),
        'https://pilot.example/api/v1/me/events',
      );
      expect(attempts.single.$2, 'tok1');
      connections.single
        ..add(const SseFrame(event: 'heartbeat', data: ''))
        ..add(_event({'event': 'meeting.live', 'meeting_id': 'm1'}))
        ..add(const SseFrame(event: 'event', data: 'garbage'))
        ..add(const SseFrame(event: 'resync', data: '{}'));
      await pumpEventQueue();
      expect(got.map((e) => e.runtimeType), [
        MeEventsGap,
        MeetingLiveChanged,
        MeEventsGap,
      ]);
    });

    test(
      'a healthy stream reconnects at once, a failing one backs off',
      () async {
        service.start();
        await pumpEventQueue();
        // The server ends the stream at the token lifetime after frames.
        connections.last.add(const SseFrame(event: 'heartbeat', data: ''));
        await connections.last.close();
        await pumpEventQueue();
        expect(waits, [const Duration(seconds: 1)]);
        wait.complete();
        await pumpEventQueue();
        expect(attempts, hasLength(2));
        expect(attempts.last.$2, 'tok2');
        // Refused twice without a frame: 2 s, then 4 s.
        connections.last.addError(Exception('401'));
        await pumpEventQueue();
        wait.complete();
        await pumpEventQueue();
        connections.last.addError(Exception('401'));
        await pumpEventQueue();
        expect(waits, const [
          Duration(seconds: 1),
          Duration(seconds: 2),
          Duration(seconds: 4),
        ]);
      },
    );

    test('stop closes the stream and keeps it closed', () async {
      service.start();
      await pumpEventQueue();
      expect(service.isRunning, isTrue);
      service.stop();
      await pumpEventQueue();
      expect(service.isRunning, isFalse);
      expect(connections.single.hasListener, isFalse);
      expect(attempts, hasLength(1));
      // Starting again opens a new connection.
      service.start();
      await pumpEventQueue();
      expect(attempts, hasLength(2));
    });

    test('a disabled service never connects', () async {
      final demo = MeEventsService.disabled()..start();
      await pumpEventQueue();
      expect(demo.isRunning, isFalse);
      await demo.dispose();
    });
  });
}
