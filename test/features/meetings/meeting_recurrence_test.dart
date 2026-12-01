import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/core/error/problem.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/cubits/meetings_calendar_cubit.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_agenda.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_edit_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/recurrence_editor.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/series_scope_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/week_calendar.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intellipilot/l10n/generated/app_localizations_en.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_meetings_repository.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  setUpAll(() => initializeDateFormatting('en'));
  final t = AppLocalizationsEn();

  group('recurrence DTOs', () {
    test('a rule reads and writes', () {
      final r = MeetingRecurrence.fromJson({
        'freq': 'weekly',
        'interval': 2,
        'weekdays': [3, 1],
        'until': '2027-01-31',
        'count': null,
      });
      expect(r.freq, RecurrenceFreq.weekly);
      expect(r.weekdays, [1, 3]);
      expect(r.until, DateTime(2027, 1, 31));
      expect(r.toJson(), {
        'freq': 'weekly',
        'interval': 2,
        'weekdays': [1, 3],
        'until': '2027-01-31',
        'count': null,
      });
      // Weekdays only travel with weekly rules.
      expect(
        const MeetingRecurrence(
          freq: RecurrenceFreq.daily,
          weekdays: [1],
          count: 5,
        ).toJson()['weekdays'],
        isEmpty,
      );
      expect(
        r,
        MeetingRecurrence(
          freq: RecurrenceFreq.weekly,
          interval: 2,
          weekdays: const [3, 1],
          until: DateTime(2027, 1, 31),
        ),
      );
    });

    test('meetings and list rows carry the series', () {
      final m = Meeting.fromJson({
        'id': 'm1',
        'title': 'Standup',
        'meeting_date': '2026-12-01',
        'created_at': '2026-01-01T00:00:00Z',
        'modified_at': '2026-01-01T00:00:00Z',
        'series_id': 's1',
        'recurrence': {'freq': 'daily', 'interval': 1, 'weekdays': <int>[]},
      });
      expect(m.isRecurring, isTrue);
      expect(m.recurrence?.freq, RecurrenceFreq.daily);
      final row = MeetingListItem.fromJson({
        'id': 'm1',
        'meeting_date': '2026-12-01',
        'series_id': 's1',
        'starts_at': '2026-12-01T08:00:00Z',
      });
      expect(row.isRecurring, isTrue);
      expect(row.startsAt, DateTime.utc(2026, 12, 1, 8));
    });

    test('create sends a rule; update starts, changes or stops it', () {
      final create = CreateMeetingRequest(
        title: 'T',
        date: DateTime(2026, 12, 1),
        recurrence: const MeetingRecurrence(freq: RecurrenceFreq.monthly),
      ).toJson();
      expect((create['recurrence'] as Map)['freq'], 'monthly');
      expect(
        CreateMeetingRequest(title: 'T', date: DateTime(2026)).toJson(),
        isNot(contains('recurrence')),
      );
      expect(const UpdateMeetingRequest(title: 'x').toJson(), {'title': 'x'});
      expect(const UpdateMeetingRequest(setRecurrence: true).toJson(), {
        'recurrence': null,
      });
    });
  });

  group('formatting', () {
    test('a rule in words', () {
      String s(MeetingRecurrence r, [DateTime? start]) =>
          recurrenceSummary(t, r, locale: 'en', start: start);
      expect(
        s(
          MeetingRecurrence(
            freq: RecurrenceFreq.weekly,
            interval: 2,
            weekdays: const [1, 3],
            until: DateTime(2027, 1, 31),
          ),
        ),
        'Every 2 weeks on Mon, Wed, until Jan 31, 2027',
      );
      // No weekday named: the first meeting's.
      expect(
        s(
          const MeetingRecurrence(freq: RecurrenceFreq.weekly),
          DateTime(2026, 12, 4),
        ),
        'Weekly on Fri',
      );
      expect(
        s(
          const MeetingRecurrence(freq: RecurrenceFreq.monthly),
          DateTime(2026, 12, 15),
        ),
        'Monthly on day 15',
      );
      expect(
        s(const MeetingRecurrence(freq: RecurrenceFreq.daily, count: 5)),
        'Daily, 5 times',
      );
      expect(
        s(const MeetingRecurrence(freq: RecurrenceFreq.daily, interval: 3)),
        'Every 3 days',
      );
    });

    test('times in local time, the planned zone noted when different', () {
      final startsAt = DateTime.utc(2026, 12, 1, 14);
      final local = startsAt.toLocal();
      final end = local.add(const Duration(hours: 1));
      final label = meetingLocalTimeLabel(
        t,
        startsAt: startsAt,
        start: const MeetingTime(9, 0),
        end: const MeetingTime(10, 0),
        timezone: 'America/New_York',
        viewerTimezone: 'Europe/Zurich',
      );
      expect(
        label,
        '${hhmm(local)}–${hhmm(end)} (09:00–10:00 America/New_York)',
      );
      expect(
        meetingLocalTimeLabel(
          t,
          startsAt: startsAt,
          start: const MeetingTime(9, 0),
          end: null,
          timezone: 'Europe/Zurich',
          viewerTimezone: 'Europe/Zurich',
        ),
        hhmm(local),
      );
      // Without an instant (an older server) the entered time stays.
      expect(
        meetingLocalTimeLabel(
          t,
          startsAt: null,
          start: const MeetingTime(9, 0),
          end: null,
          timezone: 'UTC',
          viewerTimezone: 'UTC',
        ),
        '09:00',
      );
    });

    test('series errors are explained', () {
      AppFailure fail(String detail) => ValidationFailure(
        fieldErrors: const [],
        problem: Problem(
          type: 'https://intellipilot.dev/problems/invalid_recurrence',
          title: 'Validation failed',
          status: 422,
          detail: detail,
        ),
      );
      expect(
        meetingFailureMessage(
          t,
          fail('changing the repeat rule needs apply=following'),
        ),
        t.meetingErrRecurrenceRule,
      );
      expect(
        meetingFailureMessage(
          t,
          fail(
            'the date of this and following occurrences cannot be changed '
            'at once',
          ),
        ),
        t.meetingErrRecurrenceDate,
      );
      expect(
        meetingFailureMessage(t, fail('interval must be 1-52')),
        t.meetingErrRecurrence,
      );
    });

    test('which scopes an occurrence edit may use', () {
      expect(seriesEditChoices(ruleChanged: false, dateChanged: false), [
        MeetingApply.thisMeeting,
        MeetingApply.following,
      ]);
      expect(seriesEditChoices(ruleChanged: true, dateChanged: false), [
        MeetingApply.following,
      ]);
      expect(seriesEditChoices(ruleChanged: false, dateChanged: true), [
        MeetingApply.thisMeeting,
      ]);
      expect(seriesEditChoices(ruleChanged: true, dateChanged: true), isEmpty);
    });

    test('presets recognise simple rules', () {
      final fri = DateTime(2026, 12, 4);
      expect(presetOf(null, fri), RecurrencePreset.none);
      expect(
        presetOf(const MeetingRecurrence(freq: RecurrenceFreq.daily), fri),
        RecurrencePreset.daily,
      );
      expect(
        presetOf(
          const MeetingRecurrence(freq: RecurrenceFreq.weekly, weekdays: [5]),
          fri,
        ),
        RecurrencePreset.weekly,
      );
      expect(
        presetOf(
          const MeetingRecurrence(freq: RecurrenceFreq.weekly, interval: 2),
          fri,
        ),
        RecurrencePreset.custom,
      );
    });
  });

  group('calendar modes', () {
    test('week paging moves a week; modes switch without reloading', () async {
      final repo = FakeMeetingsRepository();
      final c = MeetingsCalendarCubit(
        repo: repo,
        now: () => DateTime(2026, 12, 2),
        initialMode: CalendarMode.week,
      );
      addTearDown(c.close);
      expect(c.state.mode, CalendarMode.week);
      expect(c.state.weekStart, DateTime(2026, 11, 30));
      await c.load();
      await c.shift(1);
      expect(c.state.selectedDay, DateTime(2026, 12, 9));
      expect(repo.rangeCalls, hasLength(1));
      await c.shift(4);
      // Into January: the month follows and loads.
      expect(c.state.selectedDay, DateTime(2027, 1, 6));
      expect(c.state.month, DateTime(2027));
      expect(repo.rangeCalls, hasLength(2));
      c.setMode(CalendarMode.agenda);
      expect(c.state.mode, CalendarMode.agenda);
      await c.shift(-1);
      expect(c.state.month, DateTime(2026, 12));
      expect(repo.rangeCalls, hasLength(3));
    });

    test('timed meetings fall on their local start day', () {
      final startsAt = DateTime.utc(2026, 12, 1, 12);
      final local = startsAt.toLocal();
      final row = meetingRow(
        'a',
        DateTime(2026, 12, 1),
        start: const MeetingTime(12, 0),
        startsAt: startsAt,
      );
      expect(
        meetingLocalDay(row),
        DateTime(local.year, local.month, local.day),
      );
      expect(
        meetingLocalDay(meetingRow('b', DateTime(2026, 12, 3))),
        DateTime(2026, 12, 3),
      );
    });

    test('overlapping meetings share the day column', () {
      DateTime at(int h, int m) => DateTime(2026, 12, 1, h, m).toUtc();
      final slots = WeekCalendar.layoutDay([
        meetingRow(
          'a',
          DateTime(2026, 12, 1),
          start: const MeetingTime(9, 0),
          end: const MeetingTime(10, 0),
          startsAt: at(9, 0),
        ),
        meetingRow(
          'b',
          DateTime(2026, 12, 1),
          start: const MeetingTime(9, 30),
          end: const MeetingTime(10, 30),
          startsAt: at(9, 30),
        ),
        meetingRow(
          'c',
          DateTime(2026, 12, 1),
          start: const MeetingTime(11, 0),
          startsAt: at(11, 0),
        ),
        // No time: the all-day strip, not the grid.
        meetingRow('d', DateTime(2026, 12, 1)),
      ]);
      final byId = {for (final s in slots) s.meeting.id: s};
      expect(byId.keys, unorderedEquals(['a', 'b', 'c']));
      expect((byId['a']!.lane, byId['a']!.lanes), (0, 2));
      expect((byId['b']!.lane, byId['b']!.lanes), (1, 2));
      expect((byId['c']!.lane, byId['c']!.lanes), (0, 1));
      expect(byId['a']!.startMinute, 9 * 60);
      expect(byId['a']!.endMinute, 10 * 60);
      // Without an end: half an hour.
      expect(byId['c']!.endMinute, 11 * 60 + 30);
    });
  });

  group('views', () {
    final monday = DateTime(2026, 11, 30);
    DateTime at(int day, int h) => DateTime(2026, 12, day, h).toUtc();
    final rows = [
      meetingRow(
        'standup',
        DateTime(2026, 12, 1),
        title: 'Standup',
        start: const MeetingTime(9, 0),
        end: const MeetingTime(9, 30),
        startsAt: at(1, 9),
        seriesId: 's1',
        liveSince: DateTime.utc(2026, 12, 1, 8),
      ),
      meetingRow('offsite', DateTime(2026, 12, 3), title: 'Offsite'),
      meetingRow(
        'planning',
        DateTime(2026, 12, 2),
        title: 'Planning',
        start: const MeetingTime(11, 0),
        end: const MeetingTime(12, 0),
        startsAt: at(2, 11),
      ),
      meetingRow(
        'review',
        DateTime(2026, 12, 3),
        title: 'Review',
        start: const MeetingTime(14, 0),
        startsAt: at(3, 14),
      ),
    ];
    List<MeetingListItem> on(DateTime d) => [
      for (final m in rows)
        if (meetingLocalDay(m) == d) m,
    ];

    testWidgets('week: blocks on the time axis, all-day strip, badges', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <String>[];
      await tester.pumpWidget(
        _app(
          WeekCalendar(
            weekStart: monday,
            selectedDay: DateTime(2026, 12, 1),
            today: DateTime(2026, 12, 1),
            meetingsOn: on,
            colorOf: (_) => Colors.blue,
            onSelect: (_) {},
            onOpen: (m) => opened.add(m.id),
            onPrevious: () {},
            onNext: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('meetings-week-allday')), findsOneWidget);
      expect(find.byKey(const Key('meetings-week-offsite')), findsOneWidget);
      expect(
        find.byKey(const Key('meetings-week-live-standup')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('meetings-week-repeat-standup')),
        findsOneWidget,
      );
      // Tuesday's column holds the standup, Thursday's the review.
      final standup = tester.getTopLeft(
        find.byKey(const Key('meetings-week-standup')),
      );
      final review = tester.getTopLeft(
        find.byKey(const Key('meetings-week-review')),
      );
      expect(review.dx, greaterThan(standup.dx));
      expect(review.dy, greaterThan(standup.dy));
      // Half an hour has room for one line: "09:00 Standup".
      expect(
        find.byKey(const Key('meetings-week-oneline-standup')),
        findsOneWidget,
      );
      final line = tester.widget<Text>(
        find.byKey(const Key('meetings-week-oneline-standup')),
      );
      expect(line.textSpan!.toPlainText(), '09:00 Standup');
      // An hour: title above the time range.
      expect(
        find.byKey(const Key('meetings-week-oneline-planning')),
        findsNothing,
      );
      expect(find.text('11:00–12:00'), findsOneWidget);
      await tester.tap(find.byKey(const Key('meetings-week-standup')));
      expect(opened, ['standup']);
    });

    testWidgets('agenda: grouped by day with times and badges', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          MeetingAgenda(
            month: DateTime(2026, 12),
            meetings: [...rows.reversed],
            today: DateTime(2026, 12, 1),
            viewerTimezone: 'UTC',
            onOpen: (_) {},
            onPrevious: () {},
            onNext: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final dec1 = find.byKey(const Key('meetings-agenda-day-2026-12-01'));
      final dec3 = find.byKey(const Key('meetings-agenda-day-2026-12-03'));
      expect(dec1, findsOneWidget);
      expect(dec3, findsOneWidget);
      expect(
        tester.getTopLeft(dec1).dy,
        lessThan(tester.getTopLeft(dec3).dy),
      );
      // Untimed first on its day, then by time.
      expect(
        tester.getTopLeft(find.text('Offsite')).dy,
        lessThan(tester.getTopLeft(find.text('Review')).dy),
      );
      expect(find.text(hhmm(at(1, 9).toLocal())), findsOneWidget);
      expect(find.byKey(const Key('meeting-live-badge')), findsOneWidget);
      expect(
        find.byKey(const Key('meeting-tile-repeat-standup')),
        findsOneWidget,
      );
    });

    testWidgets('agenda: an empty month says so', (tester) async {
      await tester.pumpWidget(
        _app(
          MeetingAgenda(
            month: DateTime(2027),
            meetings: rows,
            today: DateTime(2026, 12, 1),
            onOpen: (_) {},
            onPrevious: () {},
            onNext: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meetings-agenda-empty')), findsOneWidget);
    });
  });

  group('recurrence editor', () {
    Future<void> choose(WidgetTester tester, String label) async {
      await tester.ensureVisible(find.byKey(const Key('meeting-recurrence')));
      await tester.tap(find.byKey(const Key('meeting-recurrence')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    Future<void> submit(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('meeting-submit')));
      await tester.tap(find.byKey(const Key('meeting-submit')));
      await tester.pumpAndSettle();
    }

    testWidgets('weekly preset', (tester) async {
      tester.view
        ..physicalSize = const Size(1200, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      MeetingFormValue? value;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                value = await showMeetingEditDialog(
                  context,
                  initialDate: DateTime(2026, 12, 4),
                  defaultTimezone: 'UTC',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Does not repeat'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('meeting-title')), 'Sync');
      await choose(tester, 'Weekly');
      expect(find.text('Weekly on Fri'), findsOneWidget);
      await submit(tester);
      expect(
        value?.recurrence,
        const MeetingRecurrence(freq: RecurrenceFreq.weekly),
      );
      expect(value?.toCreate().toJson()['recurrence'], isNotNull);
    });

    testWidgets('custom: every 2 weeks on Mon and Wed, 5 times', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1200, 1600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      MeetingFormValue? value;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                value = await showMeetingEditDialog(
                  context,
                  initialDate: DateTime(2026, 12, 4),
                  defaultTimezone: 'UTC',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('meeting-title')), 'Sync');
      await choose(tester, 'Custom…');
      await tester.enterText(find.byKey(const Key('recurrence-interval')), '2');
      await tester.tap(find.byKey(const Key('recurrence-day-1')));
      await tester.tap(find.byKey(const Key('recurrence-day-3')));
      await tester.tap(find.byKey(const Key('recurrence-end-count')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('recurrence-count')), '5');
      await tester.pumpAndSettle();
      expect(
        find.text('Every 2 weeks on Mon, Wed, 5 times'),
        findsOneWidget,
      );
      await submit(tester);
      expect(
        value?.recurrence,
        const MeetingRecurrence(
          freq: RecurrenceFreq.weekly,
          interval: 2,
          weekdays: [1, 3],
          count: 5,
        ),
      );
    });

    testWidgets('editing: stopping a series marks the rule changed', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(1200, 1400)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      MeetingFormValue? value;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                value = await showMeetingEditDialog(
                  context,
                  initialDate: DateTime(2026, 12, 4),
                  defaultTimezone: 'UTC',
                  initial: Meeting(
                    id: 'm1',
                    title: 'Standup',
                    date: DateTime(2026, 12, 4),
                    timezone: 'UTC',
                    version: 1,
                    createdAt: DateTime(2026),
                    modifiedAt: DateTime(2026),
                    seriesId: 's1',
                    recurrence: const MeetingRecurrence(
                      freq: RecurrenceFreq.daily,
                    ),
                  ),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Daily'), findsWidgets);
      await choose(tester, 'Does not repeat');
      await submit(tester);
      expect(value?.recurrence, isNull);
      expect(value?.recurrenceChanged, isTrue);
      expect(value?.dateChanged, isFalse);
      expect(value?.toUpdate().toJson()['recurrence'], isNull);
      expect(value?.toUpdate().toJson(), contains('recurrence'));
    });
  });
}
