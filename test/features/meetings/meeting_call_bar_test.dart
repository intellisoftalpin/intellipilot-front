import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/cubits/meeting_detail_cubit.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_call_bar.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_edit_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_tile.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../calls/call_fakes.dart';
import 'fake_meetings_repository.dart';

Meeting _meeting({
  bool callsEnabled = true,
  bool canJoin = true,
  bool canModerate = false,
  DateTime? liveSince,
  String? guestCode,
  GuestMode guestMode = GuestMode.lobby,
}) => Meeting(
  id: 'm1',
  title: 'Standup',
  date: DateTime(2026, 11, 30),
  timezone: 'UTC',
  version: 1,
  createdAt: DateTime(2026),
  modifiedAt: DateTime(2026),
  callsEnabled: callsEnabled,
  canJoin: canJoin,
  canModerate: canModerate,
  liveSince: liveSince,
  guestCode: guestCode,
  guestMode: guestMode,
);

void main() {
  late FakeMeetingsRepository repo;
  late FakeCallRepository calls;

  setUp(() {
    debugCallsSupportedOverride = true;
    repo = FakeMeetingsRepository();
    calls = FakeCallRepository();
  });
  tearDown(() => debugCallsSupportedOverride = null);

  test('call route keeps the project the page came from', () {
    expect(Routes.meetingCallFor('m1'), '/meetings/m1/call');
    expect(
      Routes.meetingCallFor('m1', contextProjectId: 'p1'),
      '/meetings/m1/call?project=p1',
    );
  });

  /// The bar inside a meeting detail cubit and a router whose call route
  /// shows a marker.
  Future<MeetingDetailCubit> pump(WidgetTester tester, Meeting m) async {
    repo.detail = m;
    final cubit = MeetingDetailCubit(
      repo: repo,
      meetingId: 'm1',
      calls: calls,
    );
    await cubit.load();
    addTearDown(cubit.close);
    final router = GoRouter(
      initialLocation: '/m',
      routes: [
        GoRoute(
          path: '/m',
          builder: (_, _) => Scaffold(
            body: BlocProvider<MeetingDetailCubit>.value(
              value: cubit,
              child: BlocBuilder<MeetingDetailCubit, MeetingDetailState>(
                builder: (_, s) => MeetingCallBar(
                  meeting: (s as MeetingDetailLoaded).meeting,
                  callRoute: '/call',
                ),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/call',
          builder: (_, _) => const Text('CALL SCREEN'),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    );
    await tester.pumpAndSettle();
    return cubit;
  }

  testWidgets('join opens the call screen', (tester) async {
    await pump(tester, _meeting());
    expect(find.byKey(const Key('meeting-live-badge')), findsNothing);
    await tester.tap(find.byKey(const Key('meeting-join-call')));
    await tester.pumpAndSettle();
    expect(find.text('CALL SCREEN'), findsOneWidget);
  });

  testWidgets('live meetings show the badge', (tester) async {
    await pump(tester, _meeting(liveSince: DateTime.utc(2026, 11, 30, 9)));
    expect(find.byKey(const Key('meeting-live-badge')), findsOneWidget);
    expect(find.text('Live'), findsOneWidget);
  });

  testWidgets('without calls configured there is nothing to join', (
    tester,
  ) async {
    await pump(tester, _meeting(callsEnabled: false));
    expect(find.byKey(const Key('meeting-join-call')), findsNothing);
  });

  testWidgets('mobile explains calls are on the web', (tester) async {
    debugCallsSupportedOverride = false;
    await pump(tester, _meeting());
    final button = tester.widget<FilledButton>(
      find.byKey(const Key('meeting-join-call')),
    );
    expect(button.onPressed, isNull);
    expect(find.byKey(const Key('meeting-call-web-only')), findsOneWidget);
  });

  testWidgets('moderators see the guest link and can replace the code', (
    tester,
  ) async {
    final cubit = await pump(
      tester,
      _meeting(canModerate: true, guestCode: 'bcd-fghj-kmn'),
    );
    expect(find.text('Guest code: bcd-fghj-kmn'), findsOneWidget);
    expect(find.textContaining('/join/bcd-fghj-kmn'), findsOneWidget);

    await tester.tap(find.byKey(const Key('meeting-guest-code-regenerate')));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('meeting-guest-code-regenerate-confirm')),
    );
    await tester.pumpAndSettle();
    expect(cubit.meeting?.guestCode, 'zzz-zzzz-zzz');
    expect(find.text('Guest code: zzz-zzzz-zzz'), findsOneWidget);
  });

  testWidgets('non-moderators never see a guest code', (tester) async {
    await pump(tester, _meeting());
    expect(find.byKey(const Key('meeting-guest-code')), findsNothing);
  });

  testWidgets('a live meeting tile carries the badge', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: MeetingTile(
            meeting: MeetingListItem.fromJson({
              'id': 'm1',
              'title': 'Standup',
              'meeting_date': '2026-11-30',
              'live_since': '2026-11-30T09:00:00Z',
            }),
            onTap: () {},
          ),
        ),
      ),
    );
    expect(find.byKey(const Key('meeting-live-badge')), findsOneWidget);
  });

  testWidgets('the editor sets guest mode and auto-record', (tester) async {
    MeetingFormValue? value;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => unawaited(
                showMeetingEditDialog(
                  context,
                  initialDate: DateTime(2026, 11, 30),
                  defaultTimezone: 'UTC',
                  initial: _meeting(),
                ).then((v) => value = v),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Guests wait in the lobby'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('meeting-guest-lobby')));
    await tester.tap(find.byKey(const Key('meeting-guest-lobby')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('meeting-auto-record')));
    await tester.tap(find.byKey(const Key('meeting-auto-record')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('meeting-submit')));
    await tester.pumpAndSettle();
    expect(value?.guestMode, GuestMode.direct);
    expect(value?.autoRecord, isTrue);
    final body = value!.toUpdate().toJson();
    expect(body['guest_mode'], 'direct');
    expect(body['auto_record'], isTrue);
  });
}
