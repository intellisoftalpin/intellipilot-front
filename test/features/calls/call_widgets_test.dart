
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/call_page.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/participant_grid.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../meetings/fake_meetings_repository.dart';
import 'call_fakes.dart';

class _Video implements CallVideoHandle {}

Meeting _meeting() => Meeting(
  id: 'm1',
  title: 'Standup',
  date: DateTime(2026, 11, 30),
  timezone: 'UTC',
  version: 1,
  createdAt: DateTime(2026),
  modifiedAt: DateTime(2026),
  callsEnabled: true,
  canJoin: true,
);

void main() {
  group('grid layout', () {
    test('tiles per page follow the screen size', () {
      expect(tilesPerPageFor(const Size(1400, 800)), 16);
      expect(tilesPerPageFor(const Size(900, 600)), 9);
      expect(tilesPerPageFor(const Size(390, 700)), 4);
    });

    test('grid shape fits the count', () {
      expect(gridShape(1), (1, 1));
      expect(gridShape(2), (2, 1));
      for (final n in [3, 4, 5, 9, 12, 16]) {
        final (c, r) = gridShape(n);
        expect(c * r, greaterThanOrEqualTo(n), reason: 'n=$n');
        expect(c * r - n, lessThan(c), reason: 'no empty row for n=$n');
      }
      // A tall box stacks more rows than columns.
      final (c, r) = gridShape(4, aspect: 0.5);
      expect(r, greaterThanOrEqualTo(c));
      // Two people on a laptop-shaped call area sit side by side.
      expect(gridShape(2, aspect: 1384 / 792), (2, 1));
      // A phone in portrait stacks them.
      expect(gridShape(2, aspect: 0.55), (1, 2));
    });

    test('tiles keep 16:9 inside their cell', () {
      expect(tileSizeFor(700, 790), const Size(700, 393));
      expect(tileSizeFor(1400, 400), const Size(711, 400));
    });

    test('initials', () {
      expect(callInitials('Ada Lovelace'), 'AL');
      expect(callInitials('  bob '), 'B');
      expect(callInitials(''), '?');
    });
  });

  group('call screen', () {
    late FakeCallRepository calls;
    late FakeCallMedia media;
    late FakeMeetingsRepository meetings;
    late CallCubit cubit;
    late int exits;

    setUp(() {
      debugCallsSupportedOverride = true;
      calls = FakeCallRepository();
      media = FakeCallMedia();
      meetings = FakeMeetingsRepository()..detail = _meeting();
      cubit = CallCubit(
        calls: calls,
        meetings: meetings,
        media: media,
        meetingId: 'm1',
      );
      exits = 0;
    });

    tearDown(() async {
      debugCallsSupportedOverride = null;
      await cubit.close();
    });

    Future<void> pump(
      WidgetTester tester, {
      Size size = const Size(1400, 900),
    }) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: BlocProvider<CallCubit>.value(
            value: cubit,
            child: CallView(onExit: () => exits++),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> joinViaPrejoin(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('call-prejoin-join')));
      await tester.pumpAndSettle();
    }

    testWidgets('pre-join: camera preview, then join into the grid', (
      tester,
    ) async {
      media.deviceList = const [
        CallDevice(id: 'mic-1', label: '', kind: CallDeviceKind.microphone),
        CallDevice(id: 'cam-1', label: 'Webcam', kind: CallDeviceKind.camera),
      ];
      await cubit.loadMeeting();
      await pump(tester);
      expect(find.text('Ready to join?'), findsOneWidget);
      expect(find.text('Standup'), findsOneWidget);
      // A device the browser has not named yet gets a number.
      expect(find.text('Microphone 1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('call-prejoin-camera')));
      await tester.pumpAndSettle();
      expect(media.log, contains('preview -'));

      await joinViaPrejoin(tester);
      expect(tester.takeException(), isNull);
      expect(cubit.state.phase, CallPhase.connected);
      expect(
        media.log,
        containsAllInOrder([
          'stopPreview',
          'connect wss://lk.example tok',
          'mic true -',
          'camera true -',
        ]),
      );
      expect(find.byKey(const Key('call-tile-me')), findsOneWidget);
      expect(find.text('Me Myself (you)'), findsOneWidget);
      expect(find.byKey(const Key('call-leave')), findsOneWidget);
      // Not a moderator: no "end for everyone".
      expect(find.byKey(const Key('call-end-all')), findsNothing);
    });

    testWidgets('copy link: the guest link for moderators, else the page', (
      tester,
    ) async {
      final copied = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<Object?, Object?>;
            copied.add(args['text']! as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      // A participant without host rights has no guest code.
      await cubit.loadMeeting();
      await pump(tester);
      await joinViaPrejoin(tester);
      await tester.tap(find.byKey(const Key('call-copy-link')));
      await tester.pumpAndSettle();
      expect(copied.single, endsWith('/meetings/m1'));
      expect(find.text('Meeting link copied'), findsOneWidget);

      // The server sends the code to moderators only; with it, the guest
      // link is copied. (No host rights here: they would start the lobby
      // poll, which this test has no use for.)
      meetings.detail = Meeting(
        id: 'm1',
        title: 'Standup',
        date: DateTime(2026, 11, 30),
        timezone: 'UTC',
        version: 1,
        createdAt: DateTime(2026),
        modifiedAt: DateTime(2026),
        callsEnabled: true,
        canJoin: true,
        guestCode: 'bcd-fghj-kmn',
      );
      await cubit.loadMeeting();
      // Let the first snackbar go: it lies over the control bar.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(find.text('Meeting link copied'), findsNothing);
      await tester.tap(find.byKey(const Key('call-copy-link')));
      await tester.pumpAndSettle();
      expect(copied.last, endsWith('/join/bcd-fghj-kmn'));
      expect(find.text('Guest link copied'), findsOneWidget);
    });

    testWidgets('a refused join explains why', (tester) async {
      calls.joinResult = Err(coded('calls_disabled', 409));
      await pump(tester);
      await joinViaPrejoin(tester);
      expect(find.byKey(const Key('call-failed')), findsOneWidget);
      expect(find.textContaining('not set up on this server'), findsOneWidget);
      // Retrying makes no sense while calls are off.
      expect(find.byKey(const Key('call-retry')), findsNothing);
      await tester.tap(find.text('Back to the meeting'));
      expect(exits, 1);
    });

    testWidgets('tiles show muted mics, raised hands and paging', (
      tester,
    ) async {
      await pump(tester, size: const Size(390, 800));
      await joinViaPrejoin(tester);
      media.peerList = [
        media.local,
        for (var i = 0; i < 6; i++)
          CallPeer(
            identity: 'p$i',
            name: 'Person $i',
            micOn: i.isEven,
            handRaisedAt: i == 1 ? DateTime.utc(2026) : null,
          ),
      ];
      media.emit(const CallPeersChanged());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // Four per page on a phone: two pages.
      expect(find.text('1 / 2'), findsOneWidget);
      expect(find.byKey(const Key('call-tile-muted-p1')), findsOneWidget);
      expect(find.byKey(const Key('call-tile-muted-p0')), findsNothing);
      expect(find.byKey(const Key('call-tile-hand-p1')), findsOneWidget);
      expect(find.byKey(const Key('call-tile-p5')), findsNothing);
      await tester.tap(find.byKey(const Key('call-grid-next')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-tile-p5')), findsOneWidget);
    });

    testWidgets('a shared screen takes the stage with a full-screen button', (
      tester,
    ) async {
      await pump(tester);
      await joinViaPrejoin(tester);
      media.peerList = [
        media.local,
        CallPeer(
          identity: 'p1',
          name: 'Presenter',
          screenSharing: true,
          screen: _Video(),
        ),
      ];
      media.emit(const CallPeersChanged());
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-stage')), findsOneWidget);
      expect(find.text('Presenter is presenting'), findsOneWidget);
      expect(find.byKey(const Key('call-strip-p1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('call-stage-fullscreen')));
      await tester.pumpAndSettle();
      // Maximized: only the stage, no strip or controls.
      expect(find.byKey(const Key('call-strip-p1')), findsNothing);
      expect(find.byKey(const Key('call-leave')), findsNothing);
      await tester.tap(find.byKey(const Key('call-stage-fullscreen')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-leave')), findsOneWidget);
    });

    testWidgets('moderators: participants panel actions and end for all', (
      tester,
    ) async {
      calls.joinResult = const Ok(
        CallJoinInfo(
          serverUrl: 'wss://lk.example',
          token: 'tok',
          identity: 'me',
          name: 'Me Myself',
          role: CallRole.host,
          canModerate: true,
        ),
      );
      await pump(tester);
      await joinViaPrejoin(tester);
      media.peerList = [
        media.local,
        CallPeer(
          identity: 'late',
          name: 'Late Hand',
          handRaisedAt: DateTime.utc(2026, 1, 1, 10, 9),
        ),
        CallPeer(
          identity: 'early',
          name: 'Early Hand',
          handRaisedAt: DateTime.utc(2026, 1, 1, 10, 1),
        ),
        const CallPeer(identity: 'quiet', name: 'Quiet', micOn: true),
      ];
      media.emit(const CallPeersChanged());
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('call-participants')));
      await tester.pumpAndSettle();
      expect(find.text('2 raised hands'), findsOneWidget);
      // Queue order: first raised first.
      final early = tester.getTopLeft(find.byKey(const Key('call-peer-early')));
      final late = tester.getTopLeft(find.byKey(const Key('call-peer-late')));
      expect(early.dy, lessThan(late.dy));

      await tester.tap(find.byKey(const Key('call-mute-all')));
      await tester.pumpAndSettle();
      expect(calls.moderations.last.action, CallModeration.muteAll);

      await tester.tap(find.byKey(const Key('call-peer-menu-quiet')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mute microphone'));
      await tester.pumpAndSettle();
      expect(calls.moderations.last.toJson(), {
        'action': 'mute',
        'identity': 'quiet',
        'source': 'microphone',
      });

      await tester.tap(find.byKey(const Key('call-peer-menu-quiet')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-peer-remove')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-remove-confirm')));
      await tester.pumpAndSettle();
      expect(calls.moderations.last.action, CallModeration.remove);

      await tester.tap(find.byKey(const Key('call-end-all')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-end-all-confirm')));
      await tester.pumpAndSettle();
      expect(calls.moderations.last.action, CallModeration.end);
      // Ending it oneself leaves straight back to the meeting.
      expect(exits, 1);
    });

    testWidgets('moderators: the lobby with badge, snackbar and decisions', (
      tester,
    ) async {
      calls
        ..joinResult = const Ok(
          CallJoinInfo(
            serverUrl: 'wss://lk.example',
            token: 'tok',
            identity: 'me',
            name: 'Me Myself',
            role: CallRole.host,
            canModerate: true,
          ),
        )
        ..waiting = [lobbyRequest('r1', 'Ann Guest')];
      await pump(tester);
      await joinViaPrejoin(tester);
      // Someone already waiting: announced with a quick "Admit".
      expect(find.text('Ann Guest is waiting in the lobby'), findsOneWidget);
      // The participants button counts the waiting guest.
      expect(
        find.descendant(
          of: find.byKey(const Key('call-participants')),
          matching: find.text('1'),
        ),
        findsOneWidget,
      );

      // A second guest arrives: the server's lobby message refetches.
      calls.waiting = [...calls.waiting, lobbyRequest('r2', 'Bea Guest')];
      media.emit(CallDataReceived(CallTopics.lobby, Uint8List(0)));
      await tester.pumpAndSettle();
      expect(find.text('Bea Guest is waiting in the lobby'), findsOneWidget);
      await tester.tap(find.text('Admit'));
      await tester.pumpAndSettle();
      expect(calls.decisions, [('r2', true)]);

      calls.waiting = [
        lobbyRequest('r1', 'Ann Guest'),
        lobbyRequest('r3', 'Cid Guest'),
        lobbyRequest('r4', 'Dot Guest'),
      ];
      await tester.tap(find.byKey(const Key('call-participants')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-lobby')), findsOneWidget);
      expect(find.text('3 waiting in the lobby'), findsOneWidget);
      // The lobby sits above the people in the call.
      final lobbyTop = tester.getTopLeft(find.byKey(const Key('call-lobby')));
      final meTop = tester.getTopLeft(find.byKey(const Key('call-peer-me')));
      expect(lobbyTop.dy, lessThan(meTop.dy));

      await tester.tap(find.byKey(const Key('call-lobby-deny-r1')));
      await tester.pumpAndSettle();
      expect(calls.decisions.last, ('r1', false));
      expect(find.byKey(const Key('call-lobby-r1')), findsNothing);

      await tester.tap(find.byKey(const Key('call-lobby-admit-all')));
      await tester.pumpAndSettle();
      expect(calls.decisions.sublist(2), [('r3', true), ('r4', true)]);
      expect(find.byKey(const Key('call-lobby')), findsNothing);

      // Let the lobby snackbar time out, then leave (stops the refetching).
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-lobby-snackbar')), findsNothing);
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
    });

    testWidgets('non-moderators never see the lobby', (
      tester,
    ) async {
      calls.waiting = [lobbyRequest('r1', 'Ann Guest')];
      await pump(tester);
      await joinViaPrejoin(tester);
      await tester.tap(find.byKey(const Key('call-participants')));
      await tester.pumpAndSettle();
      // Not a moderator: nothing fetched, nothing shown.
      expect(calls.lobbyCalls, 0);
      expect(find.byKey(const Key('call-lobby')), findsNothing);
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
    });

    testWidgets('recording: moderators get the button, everyone the dot', (
      tester,
    ) async {
      calls
        ..joinResult = const Ok(
          CallJoinInfo(
            serverUrl: 'wss://lk.example',
            token: 'tok',
            identity: 'me',
            name: 'Me Myself',
            role: CallRole.host,
            canModerate: true,
          ),
        )
        ..recordingAvailable = true;
      await pump(tester);
      await joinViaPrejoin(tester);
      expect(find.byKey(const Key('call-record')), findsOneWidget);
      expect(find.byTooltip('Start recording'), findsOneWidget);
      expect(find.byKey(const Key('call-recording-indicator')), findsNothing);

      await tester.tap(find.byKey(const Key('call-record')));
      await tester.pumpAndSettle();
      expect(calls.recordingRequests, [true]);
      expect(find.byTooltip('Stop recording'), findsOneWidget);

      media
        ..recording = true
        ..emit(const CallRecordingChanged(recording: true));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-recording-indicator')), findsOneWidget);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('This call is being recorded'), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('call-record')));
      await tester.pumpAndSettle();
      expect(calls.recordingRequests, [true, false]);
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
    });

    testWidgets('recording: a refused start explains why', (tester) async {
      calls
        ..joinResult = const Ok(
          CallJoinInfo(
            serverUrl: 'wss://lk.example',
            token: 'tok',
            identity: 'me',
            name: 'Me Myself',
            role: CallRole.host,
            canModerate: true,
          ),
        )
        ..recordingAvailable = true
        ..recordingFailure = coded('recording_unavailable', 409);
      await pump(tester);
      await joinViaPrejoin(tester);
      await tester.tap(find.byKey(const Key('call-record')));
      await tester.pump();
      await tester.pump();
      expect(
        find.textContaining('Recording is not set up on this server'),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
    });

    testWidgets('recording: no button without rights or availability', (
      tester,
    ) async {
      calls.recordingAvailable = true;
      await pump(tester);
      await joinViaPrejoin(tester);
      // A participant: no button, but the dot when the room records.
      expect(find.byKey(const Key('call-record')), findsNothing);
      media.emit(const CallRecordingChanged(recording: true));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-recording-indicator')), findsOneWidget);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });

    testWidgets('recording: moderators without recording set up', (
      tester,
    ) async {
      calls.joinResult = const Ok(
        CallJoinInfo(
          serverUrl: 'wss://lk.example',
          token: 'tok',
          identity: 'me',
          name: 'Me Myself',
          role: CallRole.host,
          canModerate: true,
        ),
      );
      await pump(tester);
      await joinViaPrejoin(tester);
      expect(find.byKey(const Key('call-end-all')), findsOneWidget);
      expect(find.byKey(const Key('call-record')), findsNothing);
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
    });

    testWidgets('chat: history, live messages, unread badge and sending', (
      tester,
    ) async {
      calls
        ..history = [chatMessage('c1', text: 'from before')]
        ..onSend = (text) =>
            chatMessage('c9', identity: 'me', name: 'Me Myself', text: text);
      await pump(tester);
      await joinViaPrejoin(tester);
      media.emit(
        CallDataReceived(
          CallTopics.chat,
          chatBytes(chatMessage('c2', text: 'live one')),
        ),
      );
      await tester.pumpAndSettle();
      expect(cubit.state.unreadChat, 1);

      await tester.tap(find.byKey(const Key('call-chat')));
      await tester.pumpAndSettle();
      expect(find.text('from before'), findsOneWidget);
      expect(find.text('live one'), findsOneWidget);
      expect(cubit.state.unreadChat, 0);

      await tester.enterText(
        find.byKey(const Key('call-chat-input')),
        'hey all',
      );
      await tester.tap(find.byKey(const Key('call-chat-send')));
      await tester.pumpAndSettle();
      expect(calls.sent, ['hey all']);
      expect(find.text('hey all'), findsOneWidget);
      expect(find.text('Me Myself (you)'), findsWidgets);
    });

    testWidgets('host prompts and mutes reach the user', (tester) async {
      await pump(tester);
      await joinViaPrejoin(tester);

      // Muted by a host: snackbar.
      media.setLocal(
        const CallPeer(identity: 'me', name: 'Me Myself', isLocal: true),
      );
      media.emit(const CallPeersChanged());
      await tester.pump();
      await tester.pump();
      expect(find.text('A host muted your microphone.'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));

      // Asked to unmute: banner with Unmute.
      media.emit(CallDataReceived(CallTopics.askUnmute, Uint8List(0)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-ask-unmute')), findsOneWidget);
      await tester.tap(find.byKey(const Key('call-ask-unmute-accept')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('call-ask-unmute')), findsNothing);
      expect(cubit.state.micOn, isTrue);

      media.emit(const CallReconnecting());
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('call-reconnecting')), findsOneWidget);
    });

    testWidgets('removed by a host: message and the way back', (tester) async {
      await pump(tester);
      await joinViaPrejoin(tester);
      media.emit(const CallDisconnected(CallEndReason.removed));
      await tester.pumpAndSettle();
      expect(find.text('A host removed you from the call.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('call-back')));
      expect(exits, 1);
    });

    testWidgets('leaving goes straight back', (tester) async {
      await pump(tester);
      await joinViaPrejoin(tester);
      await tester.tap(find.byKey(const Key('call-leave')));
      await tester.pumpAndSettle();
      expect(exits, 1);
    });

    testWidgets('unsupported platforms say so', (tester) async {
      debugCallsSupportedOverride = false;
      await pump(tester);
      expect(find.byKey(const Key('call-unsupported')), findsOneWidget);
      expect(find.byKey(const Key('call-prejoin-join')), findsNothing);
    });
  });
}
