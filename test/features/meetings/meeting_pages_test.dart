import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/network/sse/project_events_service.dart';
import 'package:intellipilot/core/result/result.dart';
import 'package:intellipilot/core/storage/hive_boxes.dart';
import 'package:intellipilot/features/activity/data/dtos/activity_dtos.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_page.dart';
import 'package:intellipilot/features/meetings/presentation/meetings_page.dart';
import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/features/projects/domain/permission.dart';
import 'package:intellipilot/features/projects/domain/projects_repository.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/fake_auth_repository.dart';
import '../../helpers/fake_profile_repository.dart';
import 'fake_meetings_repository.dart';

class _Projects extends Fake implements ProjectsRepository {
  _Projects(this.permissions);
  final Set<Permission> permissions;

  @override
  Future<Result<List<Membership>, AppFailure>> listMembers(
    String projectId,
  ) async => Ok([
    Membership(
      id: 'mem',
      projectId: projectId,
      userId: 'u1',
      roleId: 'r1',
      roleSlug: 'dev',
      createdAt: DateTime(2026),
    ),
  ]);

  @override
  Future<Result<List<Role>, AppFailure>> listRoles(String projectId) async =>
      Ok([
        Role(
          id: 'r1',
          projectId: projectId,
          slug: 'dev',
          name: 'Dev',
          order: 0,
          isAdmin: false,
          permissions: permissions,
        ),
      ]);
}

class _Events extends Fake implements ProjectEventsService {
  final _controller = StreamController<LiveEvent>.broadcast();
  @override
  Stream<LiveEvent> watch(String projectId) => _controller.stream;
}

final _today = DateTime.now();
final _day = DateTime(_today.year, _today.month, _today.day);

Meeting _meeting({
  String? projectId = 'p1',
  bool canDelete = false,
  bool callsEnabled = false,
}) => Meeting(
  callsEnabled: callsEnabled,
  id: 'm1',
  projectId: projectId,
  hostId: 'u1',
  participantIds: const ['u1'],
  canModify: true,
  canDelete: canDelete,
  title: 'Sprint review',
  date: _day,
  startTime: const MeetingTime(9, 30),
  endTime: const MeetingTime(10, 30),
  timezone: 'UTC',
  location: 'https://meet.example/x',
  summary: '## Decisions\n- ship it',
  transcript: 'Alice: hello\nBob: budget talk',
  version: 2,
  createdAt: DateTime(2026),
  modifiedAt: DateTime(2026),
  artifacts: [
    Attachment(
      id: 'a1',
      projectId: 'p1',
      targetType: 'meeting',
      targetId: 'm1',
      filename: 'call.mp4',
      contentType: 'video/mp4',
      sizeBytes: 5 * 1024 * 1024,
      sha256: '',
      createdAt: DateTime(2026),
      kind: 'recording',
    ),
    Attachment(
      id: 'a2',
      projectId: 'p1',
      targetType: 'meeting',
      targetId: 'm1',
      filename: 'slides.pdf',
      contentType: 'application/pdf',
      sizeBytes: 2048,
      sha256: '',
      createdAt: DateTime(2026),
      kind: 'other',
    ),
  ],
);

late FakeMeetingsRepository _repo;

Future<void> _setUp(Set<Permission> permissions) async {
  await resetDependencies();
  _repo = FakeMeetingsRepository()
    ..rows = [meetingRow('m1', _day, title: 'Sprint review')]
    ..detail = _meeting();
  await configureForTests(
    settingsStorage: InMemoryKeyValueStorage(),
    uiStorage: InMemoryKeyValueStorage(),
    authRepository: FakeAuthRepository(),
    profileRepository: FakeProfileRepository(),
    projectsRepository: _Projects(permissions),
    meetingsRepository: _repo,
  );
  getIt.registerSingleton<ProjectEventsService>(_Events());
}

Future<void> _pump(WidgetTester tester, Widget page, Size size) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: page),
    ),
  );
  await tester.pumpAndSettle();
}

/// The tab bar scrolls on narrow screens: bring the tab into view first.
Future<void> _tapTab(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(resetDependencies);

  group('as a developer', () {
    setUp(
      () => _setUp({
        Permission.meetingView,
        Permission.meetingCreate,
        Permission.meetingModify,
      }),
    );

    for (final size in const [Size(1400, 900), Size(390, 800)]) {
      testWidgets('dashboard lays out at ${size.width.toInt()}px', (
        tester,
      ) async {
        await _pump(tester, const MeetingsPage(projectId: 'p1'), size);
        expect(tester.takeException(), isNull);
        expect(find.text('New meeting'), findsOneWidget);
        // In the day panel, and as a chip in the grid on wide screens.
        expect(find.text('Sprint review'), findsWidgets);
        // A project tab has no scope or project filter.
        expect(find.byKey(const Key('meetings-scope')), findsNothing);
        expect(find.text('09:00–10:00'), findsNothing);
        expect(_repo.rangeCalls, hasLength(1));
      });

      testWidgets('meeting page shows every tab at ${size.width.toInt()}px', (
        tester,
      ) async {
        await _pump(
          tester,
          const MeetingPage(contextProjectId: 'p1', meetingId: 'm1'),
          size,
        );
        expect(tester.takeException(), isNull);
        expect(find.text('Sprint review'), findsOneWidget);
        expect(find.textContaining('09:30–10:30'), findsOneWidget);
        // Edit but no delete: the meeting's own rights decide.
        expect(find.byKey(const Key('meeting-edit')), findsOneWidget);
        expect(find.byKey(const Key('meeting-delete')), findsNothing);

        await _tapTab(tester, 'Transcript');
        expect(find.textContaining('budget talk'), findsOneWidget);

        await _tapTab(tester, 'Recordings (1)');
        expect(find.text('call.mp4'), findsOneWidget);
        expect(find.byKey(const Key('recording-play')), findsOneWidget);
        expect(find.text('Upload recording'), findsOneWidget);

        await _tapTab(tester, 'Files (1)');
        expect(find.text('slides.pdf'), findsOneWidget);

        await _tapTab(tester, 'Links');
        expect(find.text('Participants'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('global meetings', () {
    setUp(() => _setUp({Permission.issueView}));

    Future<void> pumpRouted(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: MeetingsPage()),
          ),
          GoRoute(
            path: '/meetings/:id/call',
            builder: (_, s) =>
                Scaffold(body: Text('call of ${s.pathParameters['id']}')),
          ),
          GoRoute(
            path: '/meetings/:id',
            builder: (_, s) =>
                Scaffold(body: Text('page of ${s.pathParameters['id']}')),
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
    }

    testWidgets('start now: one click creates it and opens the call', (
      tester,
    ) async {
      _repo.detail = _meeting(projectId: null, callsEnabled: true);
      await pumpRouted(tester);
      final before = DateTime.now().toUtc();
      await tester.tap(find.byKey(const Key('meetings-start-now')));
      await tester.pumpAndSettle();
      final body = _repo.creates.single;
      expect(body.title, startsWith('Instant meeting, '));
      expect(body.projectId, isNull);
      expect(body.participantIds, isEmpty);
      // Guests with the link come straight in.
      expect(body.guestMode, GuestMode.direct);
      // Starts this minute, in UTC.
      expect(body.timezone, 'UTC');
      final start = DateTime.utc(
        body.date.year,
        body.date.month,
        body.date.day,
        body.startTime!.hour,
        body.startTime!.minute,
      );
      expect(start.isAfter(before), isFalse);
      expect(before.difference(start), lessThan(const Duration(minutes: 2)));
      expect(find.text('call of m1'), findsOneWidget);
    });

    testWidgets('start with people: title, invitees and the lobby choice', (
      tester,
    ) async {
      _repo
        ..detail = _meeting(projectId: null, callsEnabled: true)
        ..users = const [
          UserRef(
            id: 'u2',
            username: 'ann',
            fullName: 'Ann Lee',
            email: '',
            card: UserCard(),
          ),
        ];
      await pumpRouted(tester);
      await tester.tap(find.byKey(const Key('meetings-start-with')));
      await tester.pumpAndSettle();
      expect(find.text('Start a meeting now'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('instant-meeting-title')),
        'Quick sync',
      );
      await tester.tap(find.byKey(const Key('instant-meeting-invite-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'ann');
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tester.tap(find.text('Ann Lee'));
      await tester.pumpAndSettle();
      expect(find.text('Ann Lee'), findsOneWidget);
      // The lobby is on by default, as for planned meetings; switch it off.
      await tester.tap(find.byKey(const Key('instant-meeting-guest-lobby')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instant-meeting-start')));
      await tester.pumpAndSettle();
      final body = _repo.creates.single;
      expect(body.title, 'Quick sync');
      expect(body.participantIds, ['u2']);
      expect(body.guestMode, GuestMode.direct);
      expect(find.text('call of m1'), findsOneWidget);
    });

    testWidgets('start with people keeps the lobby unless switched off', (
      tester,
    ) async {
      _repo.detail = _meeting(projectId: null, callsEnabled: true);
      await pumpRouted(tester);
      await tester.tap(find.byKey(const Key('meetings-start-with')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('instant-meeting-start')));
      await tester.pumpAndSettle();
      expect(_repo.creates.single.guestMode, GuestMode.lobby);
      expect(_repo.creates.single.title, startsWith('Instant meeting, '));
    });

    testWidgets('cancelling the dialog creates nothing', (tester) async {
      await pumpRouted(tester);
      await tester.tap(find.byKey(const Key('meetings-start-with')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(_repo.creates, isEmpty);
    });

    testWidgets('with calls off the meeting page opens with a note', (
      tester,
    ) async {
      _repo.detail = _meeting(projectId: null);
      await pumpRouted(tester);
      await tester.tap(find.byKey(const Key('meetings-start-now')));
      await tester.pumpAndSettle();
      expect(find.text('page of m1'), findsOneWidget);
      expect(find.textContaining('Calls are not enabled'), findsOneWidget);
    });

    testWidgets('lists my meetings across projects with filters', (
      tester,
    ) async {
      await _pump(tester, const MeetingsPage(), const Size(1400, 900));
      expect(tester.takeException(), isNull);
      // No project permission needed: anyone may create a meeting here.
      expect(find.text('New meeting'), findsOneWidget);
      expect(find.byKey(const Key('meetings-scope')), findsOneWidget);
      expect(find.byKey(const Key('meetings-project-filter')), findsOneWidget);
      expect(_repo.rangeFilters.single, (MeetingScope.invited, null));

      await tester.tap(find.text('All I can see'));
      await tester.pumpAndSettle();
      expect(_repo.rangeFilters.last, (MeetingScope.visible, null));
    });

    testWidgets('month, week and agenda views switch', (tester) async {
      _repo.rows = [
        meetingRow(
          'm1',
          _day,
          title: 'Sprint review',
          start: const MeetingTime(9, 30),
          startsAt: DateTime(_day.year, _day.month, _day.day, 9, 30).toUtc(),
          seriesId: 's1',
        ),
      ];
      await _pump(tester, const MeetingsPage(), const Size(1400, 900));
      expect(find.byKey(const Key('meetings-chip-repeat-m1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('meetings-mode-week')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('meetings-week')), findsOneWidget);
      expect(find.byKey(const Key('meetings-week-m1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('meetings-mode-agenda')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('meetings-agenda')), findsOneWidget);
      expect(find.byKey(const Key('meetings-agenda-m1')), findsOneWidget);
      expect(find.byKey(const Key('meeting-tile-repeat-m1')), findsOneWidget);
      // Only one load: every view shows the loaded month.
      expect(_repo.rangeCalls, hasLength(1));
    });

    testWidgets('phones start with the agenda', (tester) async {
      await _pump(tester, const MeetingsPage(), const Size(390, 800));
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('meetings-agenda')), findsOneWidget);
    });

    Meeting occurrence() => Meeting(
      id: 'm1',
      projectId: null,
      hostId: 'u1',
      participantIds: const ['u1'],
      canModify: true,
      canDelete: true,
      title: 'Standup',
      date: _day,
      timezone: 'UTC',
      version: 1,
      createdAt: DateTime(2026),
      modifiedAt: DateTime(2026),
      seriesId: 's1',
      recurrence: const MeetingRecurrence(freq: RecurrenceFreq.daily),
    );

    Future<void> openEditor(WidgetTester tester) async {
      _repo.detail = occurrence();
      await _pump(
        tester,
        const MeetingPage(meetingId: 'm1'),
        const Size(1400, 1400),
      );
      expect(find.byKey(const Key('meeting-recurring')), findsOneWidget);
      expect(find.text('Daily'), findsOneWidget);
      await tester.tap(find.byKey(const Key('meeting-edit')));
      await tester.pumpAndSettle();
    }

    Future<void> submitEditor(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('meeting-submit')));
      await tester.tap(find.byKey(const Key('meeting-submit')));
      await tester.pumpAndSettle();
    }

    testWidgets('an occurrence edit asks how far it reaches', (tester) async {
      await openEditor(tester);
      await submitEditor(tester);
      expect(find.byKey(const Key('series-scope-dialog')), findsOneWidget);
      expect(find.byKey(const Key('series-scope-this')), findsOneWidget);
      expect(find.byKey(const Key('series-scope-following')), findsOneWidget);
      await tester.tap(find.byKey(const Key('series-scope-following')));
      await tester.tap(find.byKey(const Key('series-scope-ok')));
      await tester.pumpAndSettle();
      expect(_repo.updates.single.$2, MeetingApply.following);
      // The rule did not change: it is not sent.
      expect(_repo.updates.single.$1.toJson(), isNot(contains('recurrence')));
    });

    testWidgets('a rule change only offers this and following', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.ensureVisible(find.byKey(const Key('meeting-recurrence')));
      await tester.tap(find.byKey(const Key('meeting-recurrence')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weekly').last);
      await tester.pumpAndSettle();
      await submitEditor(tester);
      expect(find.byKey(const Key('series-scope-this')), findsNothing);
      await tester.tap(find.byKey(const Key('series-scope-ok')));
      await tester.pumpAndSettle();
      final (body, apply) = _repo.updates.single;
      expect(apply, MeetingApply.following);
      expect((body.toJson()['recurrence'] as Map)['freq'], 'weekly');
    });

    testWidgets('a refused series edit is explained', (tester) async {
      _repo.writeFailure = const ValidationFailure(
        fieldErrors: [],
        problem: Problem(
          type: 'https://intellipilot.dev/problems/invalid_recurrence',
          title: 'Validation failed',
          status: 422,
          detail: 'changing the repeat rule needs apply=following',
        ),
      );
      await openEditor(tester);
      await submitEditor(tester);
      await tester.tap(find.byKey(const Key('series-scope-ok')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('applies to this and the following'),
        findsOneWidget,
      );
    });

    testWidgets('deleting an occurrence asks how far it reaches', (
      tester,
    ) async {
      _repo.detail = occurrence();
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final router = GoRouter(
        initialLocation: '/m',
        routes: [
          GoRoute(
            path: '/m',
            builder: (_, _) =>
                const Scaffold(body: MeetingPage(meetingId: 'm1')),
          ),
          GoRoute(
            path: Routes.meetings,
            builder: (_, _) => const Text('calendar'),
          ),
        ],
      );
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('meeting-delete')));
      await tester.pumpAndSettle();
      expect(find.text('Delete recurring meeting'), findsOneWidget);
      await tester.tap(find.byKey(const Key('series-scope-following')));
      await tester.tap(find.byKey(const Key('series-scope-ok')));
      await tester.pumpAndSettle();
      expect(_repo.deletes.single, ('m1', MeetingApply.following));
      expect(find.text('calendar'), findsOneWidget);
    });

    testWidgets('a meeting without a project has no project links', (
      tester,
    ) async {
      _repo.detail = _meeting(projectId: null, canDelete: true);
      await _pump(
        tester,
        const MeetingPage(meetingId: 'm1'),
        const Size(1400, 900),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('No project'), findsOneWidget);
      expect(find.byKey(const Key('meeting-delete')), findsOneWidget);
      await _tapTab(tester, 'Links');
      expect(find.text('Participants'), findsOneWidget);
      expect(find.text('Issues'), findsNothing);
      expect(
        find.textContaining('once the meeting belongs to a project'),
        findsOneWidget,
      );
    });
  });

  group('without meeting.view', () {
    setUp(() => _setUp({Permission.issueView}));

    testWidgets('the dashboard says so and loads nothing', (tester) async {
      await _pump(
        tester,
        const MeetingsPage(projectId: 'p1'),
        const Size(1200, 800),
      );
      expect(
        find.text("You don't have access to this project's meetings."),
        findsOneWidget,
      );
      expect(_repo.rangeCalls, isEmpty);
    });
  });
}
