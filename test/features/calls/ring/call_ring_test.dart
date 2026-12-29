import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/core/network/sse/me_events_session.dart';
import 'package:intellipilot/core/network/sse/sse_frame.dart';
import 'package:intellipilot/features/calls/presentation/call_page.dart';
import 'package:intellipilot/features/calls/ring/active_calls.dart';
import 'package:intellipilot/features/calls/ring/call_ring_cubit.dart';
import 'package:intellipilot/features/calls/ring/call_ringer.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'ring_fakes.dart';

const _ring = MeetingRing(meetingId: 'm1', projectId: 'p1', title: 'Standup');

void main() {
  group('CallRingCubit', () {
    late StreamController<MeEvent> events;
    late FakeRingSound sound;
    late FakeNotifications notifications;
    late List<MeetingRing> opened;

    setUp(() {
      events = StreamController<MeEvent>.broadcast();
      sound = FakeRingSound();
      notifications = FakeNotifications();
      opened = [];
    });

    CallRingCubit make() => CallRingCubit(
      events: events.stream,
      sound: sound,
      notifications: notifications,
      onOpenCall: opened.add,
      notificationText: (r) => (title: '${r.title} is starting', body: 'b'),
    );

    test('rings with sound, stops after a minute', () {
      fakeAsync((async) {
        final c = make();
        events.add(_ring);
        async.flushMicrotasks();
        expect(c.state.ring?.meetingId, 'm1');
        expect(sound.playing, isTrue);
        // The tab is visible: no system notification.
        expect(notifications.shown, isEmpty);
        async.elapse(const Duration(seconds: 59));
        expect(c.state.ring, isNotNull);
        async.elapse(const Duration(seconds: 2));
        expect(c.state.ring, isNull);
        expect(sound.playing, isFalse);
        unawaited(c.close());
        async.flushMicrotasks();
      });
    });

    test('dismiss and join stop it', () async {
      final c = make();
      addTearDown(c.close);
      events.add(_ring);
      await pumpEventQueue();
      c.dismiss();
      expect(c.state.ring, isNull);
      expect(sound.playing, isFalse);
      events.add(_ring);
      await pumpEventQueue();
      expect(c.join()?.meetingId, 'm1');
      expect(c.state.ring, isNull);
    });

    test('no ring for a call open here; opening it stops the ring', () async {
      final active = ActiveCalls.instance..opened('m1');
      final c = make();
      addTearDown(c.close);
      events.add(_ring);
      await pumpEventQueue();
      expect(c.state.ring, isNull);
      expect(sound.plays, 0);
      active.closed('m1');
      events.add(_ring);
      await pumpEventQueue();
      expect(c.state.ring, isNotNull);
      active.opened('m1');
      expect(c.state.ring, isNull);
      expect(sound.playing, isFalse);
      active.closed('m1');
    });

    test('a hidden tab gets a notification that opens the call', () async {
      notifications
        ..current = NotificationAccess.granted
        ..hidden = true;
      final c = make();
      addTearDown(c.close);
      events.add(_ring);
      await pumpEventQueue();
      expect(notifications.shown.single.title, 'Standup is starting');
      expect(notifications.shown.single.tag, 'ring-m1');
      notifications.lastClick!();
      expect(opened.single.meetingId, 'm1');
      expect(c.state.ring, isNull);
    });

    test('permission is asked on request and remembered', () async {
      final c = make();
      addTearDown(c.close);
      expect(c.state.access, NotificationAccess.notAsked);
      await c.enableNotifications();
      expect(notifications.requests, 1);
      expect(c.state.access, NotificationAccess.granted);
    });

    group('live banner', () {
      late Map<String, MeetingBrief> meetings;
      late int liveLoads;

      setUp(() {
        liveLoads = 0;
        meetings = {
          'm1': MeetingBrief(
            title: 'Standup',
            projectId: 'p1',
            startsAt: DateTime.utc(2026, 12, 28, 15),
            liveSince: DateTime.utc(2026, 12, 28, 15, 1),
            description: 'Daily sync\nBring numbers',
          ),
        };
      });

      CallRingCubit makeLive() => CallRingCubit(
        events: events.stream,
        sound: sound,
        notifications: notifications,
        onOpenCall: opened.add,
        loadMeeting: (id) async => meetings[id],
        loadLive: () async {
          liveLoads++;
          return {
            for (final e in meetings.entries)
              if (e.value.isLive) e.key: e.value,
          };
        },
      );

      test('a call going live shows a silent banner until it ends', () async {
        final c = makeLive();
        addTearDown(c.close);
        events.add(const MeetingLiveChanged('m1', live: true));
        await pumpEventQueue();
        final b = c.state.banners.single;
        expect(b.meetingId, 'm1');
        expect(b.title, 'Standup');
        expect(b.live, isTrue);
        expect(b.ringing, isFalse);
        expect(b.description, startsWith('Daily sync'));
        expect(sound.plays, 0);
        expect(c.state.ring, isNull);
        events.add(const MeetingLiveChanged('m1', live: false));
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
      });

      test('a ring whose call is live outlasts the sound', () {
        fakeAsync((async) {
          final c = makeLive();
          events.add(_ring);
          async.flushMicrotasks();
          expect(c.state.banners.single.ringing, isTrue);
          // The details arrived: it is live and has its description.
          expect(c.state.banners.single.live, isTrue);
          expect(c.state.banners.single.description, isNotEmpty);
          async.elapse(const Duration(seconds: 61));
          expect(sound.playing, isFalse);
          expect(c.state.ring, isNull);
          expect(c.state.banners.single.live, isTrue);
          unawaited(c.close());
          async.flushMicrotasks();
        });
      });

      test('a ring nobody answered goes away with the sound', () {
        fakeAsync((async) {
          meetings['m1'] = const MeetingBrief(title: 'Standup');
          final c = makeLive();
          events.add(_ring);
          async.flushMicrotasks();
          expect(c.state.banners, hasLength(1));
          async.elapse(const Duration(seconds: 61));
          expect(c.state.banners, isEmpty);
          unawaited(c.close());
          async.flushMicrotasks();
        });
      });

      test('closed or joined: gone until that call has ended', () async {
        final c = makeLive();
        addTearDown(c.close);
        events.add(const MeetingLiveChanged('m1', live: true));
        await pumpEventQueue();
        c.dismissMeeting('m1');
        expect(c.state.banners, isEmpty);
        // Still live: neither another live event nor a resync brings it back.
        events
          ..add(const MeetingLiveChanged('m1', live: true))
          ..add(const MeEventsGap());
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
        // The next call of the same meeting shows again.
        events
          ..add(const MeetingLiveChanged('m1', live: false))
          ..add(const MeetingLiveChanged('m1', live: true));
        await pumpEventQueue();
        expect(c.state.banners, hasLength(1));
        expect(c.joinMeeting('m1')?.projectId, 'p1');
        expect(c.state.banners, isEmpty);
      });

      test('opening the call here removes it for good', () async {
        final c = makeLive();
        addTearDown(c.close);
        events.add(const MeetingLiveChanged('m1', live: true));
        await pumpEventQueue();
        ActiveCalls.instance.opened('m1');
        expect(c.state.banners, isEmpty);
        ActiveCalls.instance.closed('m1');
        events.add(const MeEventsGap());
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
      });

      test('a (re)connect finds the calls live already', () async {
        meetings['m2'] = const MeetingBrief(title: 'Planned');
        final c = makeLive();
        addTearDown(c.close);
        events.add(const MeEventsGap());
        await pumpEventQueue();
        expect(liveLoads, 1);
        expect(c.state.banners.map((b) => b.meetingId), ['m1']);
        // It ended while the stream was away.
        meetings.remove('m1');
        events.add(const MeEventsGap());
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
      });

      test('no banner for a call the user may not join', () async {
        meetings['m1'] = MeetingBrief(
          title: 'Standup',
          liveSince: DateTime.utc(2026),
          canJoin: false,
        );
        final c = makeLive();
        addTearDown(c.close);
        events
          ..add(const MeetingLiveChanged('m1', live: true))
          ..add(const MeEventsGap());
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
      });

      test('clear drops everything and ignores late answers', () async {
        final gate = Completer<MeetingBrief?>();
        final c = CallRingCubit(
          events: events.stream,
          sound: sound,
          notifications: notifications,
          onOpenCall: opened.add,
          loadMeeting: (_) => gate.future,
        );
        addTearDown(c.close);
        events.add(const MeetingLiveChanged('m1', live: true));
        await pumpEventQueue();
        c.clear();
        gate.complete(meetings['m1']);
        await pumpEventQueue();
        expect(c.state.banners, isEmpty);
      });
    });

    test('lobby requests pass unless that call is open here', () async {
      final c = make();
      addTearDown(c.close);
      final got = <LobbyRequested>[];
      c.lobbyRequests.listen(got.add);
      const req = LobbyRequested(
        meetingId: 'm1',
        title: 'Standup',
        name: 'Ann',
      );
      events.add(req);
      await pumpEventQueue();
      ActiveCalls.instance.opened('m1');
      events.add(req);
      await pumpEventQueue();
      ActiveCalls.instance.closed('m1');
      expect(got, hasLength(1));
    });
  });

  testWidgets('an open call screen is marked while shown', (tester) async {
    await tester.pumpWidget(
      const ActiveCallMarker(meetingId: 'm9', child: SizedBox()),
    );
    expect(ActiveCalls.instance.isOpen('m9'), isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(ActiveCalls.instance.isOpen('m9'), isFalse);
  });

  group('MeEventsSession', () {
    late List<StreamController<SseFrame>> connections;
    late List<String?> connectTokens;
    late StreamController<String?> tokens;
    late Map<String, Completer<String?>> owners;
    late MeEventsService service;
    late MeEventsSession session;
    late List<MeEvent> got;
    String? current;

    setUp(() {
      connections = [];
      connectTokens = [];
      tokens = StreamController<String?>();
      owners = {};
      got = [];
      current = null;
      service = MeEventsService(
        baseUrl: () => 'http://x',
        tokenProvider: () => current,
        connect: (url, {bearerToken}) {
          connectTokens.add(bearerToken);
          final c = StreamController<SseFrame>();
          connections.add(c);
          return c.stream;
        },
        delay: (_) => Completer<void>().future,
      );
      service.events.listen(got.add);
      session = MeEventsSession(
        service: service,
        tokens: tokens.stream,
        whoAmI: () => owners[current]!.future,
      );
    });

    tearDown(() async {
      await session.dispose();
      await service.dispose();
      await tokens.close();
    });

    Future<void> signIn(String token) async {
      current = token;
      owners.putIfAbsent(token, Completer.new);
      tokens.add(token);
      await pumpEventQueue();
    }

    SseFrame ring(String id) => SseFrame(
      event: 'event',
      data: '{"event":"meeting.ring","meeting_id":"$id","title":"T"}',
    );

    test('switching user closes the old stream before the new opens', () async {
      await signIn('tokA');
      // Not known yet whose token this is: no stream.
      expect(service.isRunning, isFalse);
      owners['tokA']!.complete('u1');
      await pumpEventQueue();
      expect(session.userId.value, 'u1');
      expect(connectTokens, ['tokA']);
      connections.last.add(ring('a1'));
      await pumpEventQueue();
      expect(got.whereType<MeetingRing>().map((r) => r.meetingId), ['a1']);

      // Someone else's token arrives: A's connection closes at once.
      final old = connections.last;
      await signIn('tokB');
      expect(service.isRunning, isFalse);
      expect(old.hasListener, isFalse);
      old.add(ring('a2'));
      await pumpEventQueue();
      expect(got.whereType<MeetingRing>(), hasLength(1));

      owners['tokB']!.complete('u2');
      await pumpEventQueue();
      expect(session.userId.value, 'u2');
      expect(connectTokens, ['tokA', 'tokB']);
      connections.last.add(ring('b1'));
      await pumpEventQueue();
      expect(got.whereType<MeetingRing>().map((r) => r.meetingId), [
        'a1',
        'b1',
      ]);
    });

    test('a refreshed token of the same user reconnects quietly', () async {
      await signIn('tok1');
      owners['tok1']!.complete('u1');
      await pumpEventQueue();
      var changes = 0;
      session.userId.addListener(() => changes++);
      owners['tok2'] = Completer()..complete('u1');
      await signIn('tok2');
      expect(session.userId.value, 'u1');
      expect(changes, 0);
      expect(service.isRunning, isTrue);
      expect(connectTokens, ['tok1', 'tok2']);
    });

    test('signing out stops and forgets the user', () async {
      await signIn('tok1');
      owners['tok1']!.complete('u1');
      await pumpEventQueue();
      current = null;
      tokens.add(null);
      await pumpEventQueue();
      expect(service.isRunning, isFalse);
      expect(session.userId.value, isNull);
    });
  });

  group('CallRinger', () {
    late StreamController<SseFrame> stream;
    late MeEventsService service;
    late ValueNotifier<String?> userId;
    late FakeRingSound sound;
    late FakeNotifications notifications;
    late List<(String, String?)> opened;

    setUp(() {
      stream = StreamController<SseFrame>.broadcast();
      service = MeEventsService(
        baseUrl: () => 'http://x',
        tokenProvider: () => 't',
        connect: (url, {bearerToken}) {
          return stream.stream;
        },
        delay: (_) => Completer<void>().future,
      );
      userId = ValueNotifier('u1');
      service.start();
      sound = FakeRingSound();
      notifications = FakeNotifications();
      opened = [];
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => CallRinger(
            service: service,
            userId: userId,
            sound: sound,
            notifications: notifications,
            onOpenCall: (id, pid) => opened.add((id, pid)),
            child: child!,
          ),
          home: const Scaffold(body: Text('page')),
        ),
      );
      await tester.pump();
    }

    void send(String json) => stream.add(SseFrame(event: 'event', data: json));

    tearDown(() => service.dispose());

    testWidgets("another user drops the previous user's ring and notice", (
      tester,
    ) async {
      await pump(tester);
      send('{"event":"meeting.ring","meeting_id":"m1","title":"Standup"}');
      send(
        '{"event":"lobby.request","meeting_id":"m2","title":"Retro",'
        '"name":"Ann"}',
      );
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-ring')), findsOneWidget);
      expect(find.text('Ann is waiting to join Retro'), findsOneWidget);
      userId.value = 'u2';
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-ring')), findsNothing);
      expect(find.text('Ann is waiting to join Retro'), findsNothing);
      expect(sound.playing, isFalse);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('the ring popup: join, dismiss, notifications', (
      tester,
    ) async {
      await pump(tester);
      send(
        '{"event":"meeting.ring","meeting_id":"m1","project_id":"p1",'
        '"title":"Standup"}',
      );
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-ring')), findsOneWidget);
      expect(find.text('Standup is starting'), findsOneWidget);
      expect(sound.playing, isTrue);

      await tester.tap(find.byKey(const Key('call-ring-notify')));
      await tester.pump();
      expect(notifications.requests, 1);
      expect(find.byKey(const Key('call-ring-notify')), findsNothing);

      await tester.tap(find.byKey(const Key('call-ring-join')));
      await tester.pump();
      expect(opened, [('m1', 'p1')]);
      expect(find.byKey(const Key('call-ring')), findsNothing);
      expect(sound.playing, isFalse);

      send('{"event":"meeting.ring","meeting_id":"m2","title":"Retro"}');
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('call-ring-dismiss')));
      await tester.pump();
      expect(find.byKey(const Key('call-ring')), findsNothing);
      expect(opened, hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a live call: red banner with time, description and Join', (
      tester,
    ) async {
      final started = DateTime(2026, 12, 28, 16, 40);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => CallRinger(
            service: service,
            userId: userId,
            sound: sound,
            notifications: notifications,
            onOpenCall: (id, pid) => opened.add((id, pid)),
            loadMeeting: (id) async => MeetingBrief(
              title: 'Quarterly review',
              projectId: 'p7',
              liveSince: started,
              description: 'Numbers for Q4.\nPlease read the deck first.',
            ),
            child: child!,
          ),
          home: const Scaffold(body: Text('page')),
        ),
      );
      await tester.pump();
      send('{"event":"meeting.live","meeting_id":"m5"}');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-ring')), findsOneWidget);
      expect(find.text('Quarterly review'), findsOneWidget);
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Live since 16:40'), findsOneWidget);
      expect(find.textContaining('Numbers for Q4.'), findsOneWidget);
      expect(find.text('Join meeting'), findsOneWidget);
      // A live call does not ring by itself.
      expect(sound.plays, 0);
      final card = tester.widget<Material>(find.byKey(const Key('call-ring')));
      expect(card.color, const Color(0xFFD81E2C));

      await tester.tap(find.byKey(const Key('call-ring-join')));
      await tester.pump();
      expect(opened, [('m5', 'p7')]);
      expect(find.byKey(const Key('call-ring')), findsNothing);

      // The call ended and a new one started: it shows again and can be
      // closed.
      send('{"event":"meeting.ended","meeting_id":"m5"}');
      send('{"event":"meeting.live","meeting_id":"m5"}');
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-ring')), findsOneWidget);
      await tester.tap(find.byKey(const Key('call-ring-dismiss')));
      await tester.pump();
      expect(find.byKey(const Key('call-ring')), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a guest in the lobby: snackbar with Open', (tester) async {
      await pump(tester);
      send(
        '{"event":"lobby.request","meeting_id":"m1","title":"Standup",'
        '"name":"Ann"}',
      );
      await tester.pump();
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Ann is waiting to join Standup'), findsOneWidget);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(opened, [('m1', null)]);
      await tester.pumpWidget(const SizedBox());
    });
  });
}
