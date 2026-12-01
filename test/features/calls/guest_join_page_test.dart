import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/guest_join_cubit.dart';
import 'package:intellipilot/features/calls/presentation/guest_join_page.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'call_fakes.dart';

void main() {
  late FakeGuestRepository guests;
  late List<FakeCallMedia> medias;

  setUp(() {
    debugCallsSupportedOverride = true;
    guests = FakeGuestRepository();
    medias = [];
  });
  tearDown(() => debugCallsSupportedOverride = null);

  Future<GuestJoinCubit> pump(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(1400, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final cubit = GuestJoinCubit(guests: guests, code: 'bcd-fghj-kmn');
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BlocProvider<GuestJoinCubit>(
          create: (_) {
            unawaited(cubit.load());
            return cubit;
          },
          child: GuestJoinView(
            guests: guests,
            media: () {
              final m = FakeCallMedia();
              medias.add(m);
              return m;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  /// Name, then the device step.
  Future<void> enterName(WidgetTester tester, [String name = 'Ann']) async {
    await tester.enterText(find.byKey(const Key('guest-name')), name);
    await tester.tap(find.byKey(const Key('guest-continue')));
    await tester.pumpAndSettle();
  }

  Future<void> join(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('call-prejoin-join')));
    await tester.pumpAndSettle();
  }

  /// Joins a lobby meeting: the waiting screen spins, so no settling.
  Future<void> joinLobby(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('call-prejoin-join')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('an unknown code: the link is invalid', (tester) async {
    guests.info = Err(coded('invalid_code', 404));
    await pump(tester);
    expect(find.byKey(const Key('guest-invalid')), findsOneWidget);
    expect(find.textContaining('invalid or has expired'), findsOneWidget);
  });

  testWidgets('calls off: not available', (tester) async {
    guests.info = Ok(guestInfo(callsEnabled: false));
    await pump(tester);
    expect(find.byKey(const Key('guest-unavailable')), findsOneWidget);
    expect(find.text('Standup'), findsOneWidget);
    expect(find.byKey(const Key('guest-name')), findsNothing);
  });

  testWidgets('the meeting, its start in local time and the name check', (
    tester,
  ) async {
    final starts = DateTime.utc(2026, 12, 3, 14, 30);
    guests.info = Ok(guestInfo(startsAt: starts));
    await pump(tester);
    expect(find.text('Join the meeting'), findsOneWidget);
    expect(find.byKey(const Key('guest-meeting-title')), findsOneWidget);
    final local = DateFormat.yMMMMEEEEd('en').add_Hm().format(starts.toLocal());
    expect(find.text('Starts $local'), findsOneWidget);

    await enterName(tester, '   ');
    expect(find.text('Enter a name of 1 to 60 characters.'), findsOneWidget);
    expect(find.byKey(const Key('call-prejoin-join')), findsNothing);

    await enterName(tester, '  Ann  ');
    expect(find.byKey(const Key('call-prejoin-join')), findsOneWidget);
    // Back to the name keeps it.
    await tester.tap(find.byKey(const Key('call-prejoin-cancel')));
    await tester.pumpAndSettle();
    expect(find.text('Ann'), findsOneWidget);
  });

  testWidgets('direct: straight into the call; leave, then rejoin', (
    tester,
  ) async {
    await pump(tester);
    await enterName(tester);
    await join(tester);
    expect(guests.joins, [('bcd-fghj-kmn', 'Ann')]);
    expect(medias.single.log, contains('connect wss://lk.example guest-tok'));
    expect(find.byKey(const Key('call-leave')), findsOneWidget);
    // A guest never moderates.
    expect(find.byKey(const Key('call-end-all')), findsNothing);
    expect(find.text('Standup'), findsOneWidget);

    await tester.tap(find.byKey(const Key('call-leave')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guest-left')), findsOneWidget);
    expect(find.text('You left the call.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('guest-rejoin')));
    await tester.pumpAndSettle();
    await join(tester);
    expect(guests.joins, hasLength(2));
    // A fresh media connection for the new try.
    expect(medias, hasLength(2));
    expect(find.byKey(const Key('call-leave')), findsOneWidget);
  });

  testWidgets('lobby: waiting, cancel, waiting again, then admitted', (
    tester,
  ) async {
    guests.joinResult = FakeGuestRepository.waiting;
    await pump(tester);
    await enterName(tester);
    await joinLobby(tester);
    expect(find.byKey(const Key('guest-waiting')), findsOneWidget);
    expect(find.text('Waiting for the host to let you in…'), findsOneWidget);

    await tester.tap(find.byKey(const Key('guest-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call-prejoin-join')), findsOneWidget);

    guests.polls = [
      const Ok(
        GuestJoinStatus(
          status: GuestRequestStatus.admitted,
          requestId: 'r1',
          meetingTitle: 'Standup',
          join: guestAdmission,
        ),
      ),
    ];
    await joinLobby(tester);
    expect(find.byKey(const Key('guest-waiting')), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call-leave')), findsOneWidget);
    expect(guests.chatTokens, ['gt']);
  });

  testWidgets('lobby: declined', (tester) async {
    guests
      ..joinResult = FakeGuestRepository.waiting
      ..polls = [
        const Ok(
          GuestJoinStatus(
            status: GuestRequestStatus.rejected,
            requestId: 'r1',
            meetingTitle: 'Standup',
          ),
        ),
      ];
    await pump(tester);
    await enterName(tester);
    await joinLobby(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guest-rejected')), findsOneWidget);
    expect(find.text('A host declined your request to join.'), findsOneWidget);
  });

  testWidgets('lobby: an expired request can be tried again', (tester) async {
    guests
      ..joinResult = FakeGuestRepository.waiting
      ..polls = [Err(coded('not_found', 404))];
    await pump(tester);
    await enterName(tester);
    await joinLobby(tester);
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('guest-expired')), findsOneWidget);
    await tester.tap(find.byKey(const Key('guest-try-again')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('call-prejoin-join')), findsOneWidget);
  });

  testWidgets('too many attempts: told so, still on the device step', (
    tester,
  ) async {
    guests.joinResult = Err(coded('rate_limited', 429));
    await pump(tester);
    await enterName(tester);
    await join(tester);
    expect(find.textContaining('Too many attempts'), findsOneWidget);
    expect(find.byKey(const Key('call-prejoin-join')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });

  testWidgets('a full lobby says so', (tester) async {
    guests.joinResult = Err(coded('lobby_full', 429));
    await pump(tester);
    await enterName(tester);
    await join(tester);
    expect(find.textContaining('Too many guests are waiting'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
