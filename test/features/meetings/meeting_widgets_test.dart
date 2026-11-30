import 'package:flutter_test/flutter_test.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_edit_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/month_calendar.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/transcript_view.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

void main() {
  group('validateMeetingForm', () {
    final day = DateTime(2026, 9, 22);
    test('needs a title and a date', () {
      expect(
        validateMeetingForm(title: ' ', date: day, start: null, end: null),
        MeetingFormError.titleRequired,
      );
      expect(
        validateMeetingForm(title: 'x', date: null, start: null, end: null),
        MeetingFormError.dateRequired,
      );
      expect(
        validateMeetingForm(title: 'x', date: day, start: null, end: null),
        isNull,
      );
    });

    test('an end time needs a start and must come after it', () {
      const nine = MeetingTime(9, 0);
      const ten = MeetingTime(10, 0);
      expect(
        validateMeetingForm(title: 'x', date: day, start: null, end: ten),
        MeetingFormError.endNeedsStart,
      );
      expect(
        validateMeetingForm(title: 'x', date: day, start: ten, end: nine),
        MeetingFormError.endBeforeStart,
      );
      expect(
        validateMeetingForm(title: 'x', date: day, start: ten, end: ten),
        MeetingFormError.endBeforeStart,
      );
      expect(
        validateMeetingForm(title: 'x', date: day, start: nine, end: ten),
        isNull,
      );
      // A start alone is fine.
      expect(
        validateMeetingForm(title: 'x', date: day, start: nine, end: null),
        isNull,
      );
    });
  });

  group('MeetingEditDialog', () {
    testWidgets('refuses an empty title, then returns the form', (
      tester,
    ) async {
      MeetingFormValue? result;
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showMeetingEditDialog(
                  context,
                  initialDate: DateTime(2026, 9, 22),
                  defaultTimezone: 'Europe/Zurich',
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('meeting-submit')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('meeting-form-error')), findsOneWidget);
      expect(find.text('Enter a title.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('meeting-title')), ' Sync ');
      await tester.tap(find.byKey(const Key('meeting-submit')));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(result!.title, 'Sync');
      expect(result!.date, DateTime(2026, 9, 22));
      expect(result!.timezone, 'Europe/Zurich');
      expect(result!.startTime, isNull);
    });

    testWidgets('editing a meeting whose end precedes its start is refused', (
      tester,
    ) async {
      final bad = Meeting(
        id: 'm1',
        projectId: 'p1',
        title: 'Bad',
        date: DateTime(2026, 9, 22),
        startTime: const MeetingTime(11, 0),
        endTime: const MeetingTime(10, 0),
        timezone: 'UTC',
        version: 1,
        createdAt: DateTime(2026),
        modifiedAt: DateTime(2026),
      );
      await tester.pumpWidget(
        _app(
          MeetingEditDialog(
            initialDate: bad.date,
            defaultTimezone: 'UTC',
            initial: bad,
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('meeting-submit')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The end time must be after the start time, on the same day.',
        ),
        findsOneWidget,
      );
    });
  });

  group('MonthCalendar.gridDays', () {
    test('starts on the configured weekday and spans six weeks', () {
      // September 2026 starts on a Tuesday.
      final monday = MonthCalendar.gridDays(DateTime(2026, 9), 1);
      expect(monday.first, DateTime(2026, 8, 31));
      expect(monday, hasLength(42));
      final sunday = MonthCalendar.gridDays(DateTime(2026, 9), 0);
      expect(sunday.first, DateTime(2026, 8, 30));
    });
  });

  group('MonthCalendar week maths', () {
    test('ISO week numbers, across year boundaries', () {
      expect(MonthCalendar.isoWeekNumber(DateTime(2026)), 1); // Thursday
      expect(MonthCalendar.isoWeekNumber(DateTime(2025, 12, 29)), 1);
      expect(MonthCalendar.isoWeekNumber(DateTime(2026, 11, 30)), 49);
      expect(MonthCalendar.isoWeekNumber(DateTime(2027)), 53); // Friday
      expect(MonthCalendar.isoWeekNumber(DateTime(2027, 1, 4)), 1);
      expect(MonthCalendar.isoWeekNumber(DateTime(2024, 12, 30)), 1);
    });

    test('a row takes the ISO week of its Monday', () {
      // A Sunday-first row: Sun 29 Nov … Sat 5 Dec 2026.
      final row = [
        for (var i = 0; i < 7; i++) DateTime(2026, 11, 29 + i),
      ];
      expect(MonthCalendar.weekOfRow(row), 49);
    });

    test('November 2026 starts with ISO week 44 on Monday 26 October', () {
      final days = MonthCalendar.gridDays(
        DateTime(2026, 11),
        MonthCalendar.isoFirstDayIndex,
      );
      final first = days.sublist(0, 7);
      expect(first.first, DateTime(2026, 10, 26));
      expect(first.last, DateTime(2026, 11));
      expect(MonthCalendar.weekOfRow(first), 44);
      expect(MonthCalendar.weekOfRow(days.sublist(7, 14)), 45);
      expect(MonthCalendar.weekCount(DateTime(2026, 11), 1), 6);
    });

    test('2026 has 53 ISO weeks; the year boundary rows are right', () {
      expect(MonthCalendar.isoWeekNumber(DateTime(2026, 12, 28)), 53);
      expect(MonthCalendar.isoWeekNumber(DateTime(2027, 1, 3)), 53);
      expect(MonthCalendar.isoWeekNumber(DateTime(2027, 1, 4)), 1);

      // December 2026: last row Mon 28 Dec … Sun 3 Jan 2027 is W53.
      final dec = MonthCalendar.gridDays(DateTime(2026, 12), 1);
      final decWeeks = MonthCalendar.weekCount(DateTime(2026, 12), 1);
      final lastDec = dec.sublist((decWeeks - 1) * 7, decWeeks * 7);
      expect(lastDec.first, DateTime(2026, 12, 28));
      expect(lastDec.last, DateTime(2027, 1, 3));
      expect(MonthCalendar.weekOfRow(lastDec), 53);

      // January 2027 opens on that same week 53, then week 1.
      final jan = MonthCalendar.gridDays(DateTime(2027), 1);
      expect(jan.first, DateTime(2026, 12, 28));
      expect(MonthCalendar.weekOfRow(jan.sublist(0, 7)), 53);
      expect(MonthCalendar.weekOfRow(jan.sublist(7, 14)), 1);
    });

    test('a day sorts untimed first, then by start, then by title', () {
      MeetingListItem m(String id, String title, [MeetingTime? start]) =>
          MeetingListItem(
            id: id,
            title: title,
            date: DateTime(2026, 11, 30),
            timezone: 'UTC',
            startTime: start,
          );
      final sorted = MonthCalendar.sortForDay([
        m('retro', 'Retro', const MeetingTime(16, 0)),
        m('review', 'Release review', const MeetingTime(10, 0)),
        m('b', 'beta', const MeetingTime(10, 0)),
        m('allday', 'Offsite'),
        m('allday2', 'Away day'),
      ]);
      expect(sorted.map((x) => x.id), [
        'allday2',
        'allday',
        'b',
        'review',
        'retro',
      ]);
    });

    test('a month needs only the rows it touches', () {
      expect(MonthCalendar.weekCount(DateTime(2026, 9), 1), 5);
      expect(MonthCalendar.weekCount(DateTime(2027, 2), 1), 4);
      expect(MonthCalendar.weekCount(DateTime(2026, 8), 1), 6);
    });

    test('chip capacity leaves room for a "+N more" line', () {
      expect(MonthCalendar.chipCapacity(200, 2), (2, false));
      final (shown, more) = MonthCalendar.chipCapacity(102, 5);
      expect(more, isTrue);
      expect(shown, lessThan(5));
      expect(MonthCalendar.chipCapacity(30, 3), (0, true));
    });
  });

  testWidgets('MonthCalendar draws meeting chips and reports taps', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    DateTime? tapped;
    MeetingListItem? opened;
    final busy = [
      for (var i = 0; i < 6; i++)
        MeetingListItem(
          id: 'm$i',
          title: 'Meeting $i',
          date: DateTime(2026, 9, 10),
          timezone: 'UTC',
          startTime: MeetingTime(9 + i, 0),
        ),
    ];
    await tester.pumpWidget(
      _app(
        MonthCalendar(
          month: DateTime(2026, 9),
          selectedDay: DateTime(2026, 9, 22),
          today: DateTime(2026, 9, 22),
          meetingsOn: (d) =>
              d == DateTime(2026, 9, 10) ? busy.reversed.toList() : const [],
          colorOf: (_) => Colors.teal,
          onSelect: (d) => tapped = d,
          onOpen: (m) => opened = m,
          onPrevious: () {},
          onNext: () {},
          onToday: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // Monday-first whatever the locale (the test locale is en_US).
    final header = tester.getTopLeft(find.text('Monday'));
    expect(header.dx, lessThan(tester.getTopLeft(find.text('Sunday')).dx));
    // Week numbers down the side; September 2026 starts in ISO week 36.
    expect(find.text('36'), findsWidgets);
    // Chips are ordered by start time, not by the order given.
    expect(
      tester.getTopLeft(find.byKey(const Key('meetings-chip-m0'))).dy,
      lessThan(tester.getTopLeft(find.byKey(const Key('meetings-chip-m1'))).dy),
    );
    // Chips for what fits, then "+N more".
    expect(find.byKey(const Key('meetings-chip-m0')), findsOneWidget);
    expect(find.byKey(const Key('meetings-chip-m5')), findsNothing);
    expect(find.textContaining('more'), findsOneWidget);

    await tester.tap(find.byKey(const Key('meetings-chip-m0')));
    expect(opened?.id, 'm0');

    await tester.tap(find.byKey(const Key('meetings-day-2026-09-15')));
    expect(tapped, DateTime(2026, 9, 15));
  });

  testWidgets('MonthCalendar labels November 2026 rows from week 44', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      _app(
        MonthCalendar(
          month: DateTime(2026, 11),
          selectedDay: DateTime(2026, 11, 30),
          today: DateTime(2026, 11, 30),
          meetingsOn: (_) => const [],
          colorOf: (_) => Colors.teal,
          onSelect: (_) {},
          onOpen: (_) {},
          onPrevious: () {},
          onNext: () {},
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final labels = [
      for (var w = 0; w < 6; w++)
        tester.widget<Text>(find.byKey(Key('meetings-week-$w'))).data,
    ];
    expect(labels, ['44', '45', '46', '47', '48', '49']);
    // Row 0 begins on Monday 26 October, left of Sunday 1 November.
    expect(
      tester.getTopLeft(find.byKey(const Key('meetings-day-2026-10-26'))).dx,
      lessThan(
        tester.getTopLeft(find.byKey(const Key('meetings-day-2026-11-01'))).dx,
      ),
    );
  });

  testWidgets('MonthCalendar falls back to dots on a phone', (tester) async {
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final five = [
      for (var i = 0; i < 5; i++)
        MeetingListItem(
          id: 'm$i',
          title: 'Meeting $i',
          date: DateTime(2026, 9, 10),
          timezone: 'UTC',
        ),
    ];
    await tester.pumpWidget(
      _app(
        SingleChildScrollView(
          child: MonthCalendar(
            month: DateTime(2026, 9),
            selectedDay: DateTime(2026, 9, 22),
            today: DateTime(2026, 9, 22),
            meetingsOn: (d) => d == DateTime(2026, 9, 10) ? five : const [],
            colorOf: (_) => Colors.teal,
            onSelect: (_) {},
            onOpen: (_) {},
            onPrevious: () {},
            onNext: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('meetings-chip-m0')), findsNothing);
    // More than three meetings show as a number.
    expect(
      find.descendant(
        of: find.bySemanticsLabel(RegExp('5 meetings')),
        matching: find.text('5'),
      ),
      findsOneWidget,
    );
  });

  group('transcript search', () {
    test('findTranscriptMatches is case-insensitive and non-overlapping', () {
      final lines = ['Alice: Budget review', 'Bob: the BUDGET, budget!', ''];
      final hits = findTranscriptMatches(lines, 'budget');
      expect(hits, const [
        TranscriptMatch(0, 7),
        TranscriptMatch(1, 9),
        TranscriptMatch(1, 17),
      ]);
      expect(findTranscriptMatches(lines, '  '), isEmpty);
      expect(findTranscriptMatches(['aaaa'], 'aa'), hasLength(2));
    });

    testWidgets('the view counts and steps through matches', (tester) async {
      await tester.pumpWidget(
        _app(
          const TranscriptView(
            text: 'Alice: budget first\nBob: no\nCarol: budget again',
          ),
        ),
      );
      await tester.enterText(
        find.byKey(const Key('transcript-search')),
        'budget',
      );
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2'), findsOneWidget);

      await tester.tap(find.byTooltip('Next match'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('transcript-search')),
        'zebra',
      );
      await tester.pumpAndSettle();
      expect(find.text('No matches'), findsOneWidget);
    });
  });
}
