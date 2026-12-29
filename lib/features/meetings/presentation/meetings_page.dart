import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/core/network/sse/project_events_service.dart';
import 'package:intellipilot/core/ui/empty_state.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';
import 'package:intellipilot/features/meetings/domain/project_access_cache.dart';
import 'package:intellipilot/features/meetings/presentation/cubits/meetings_calendar_cubit.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/instant_meeting_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_agenda.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_edit_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_project_chip.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_tile.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/month_calendar.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/week_calendar.dart';
import 'package:intellipilot/features/profile/domain/profile_repository.dart';
import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/features/projects/domain/permission.dart';
import 'package:intellipilot/features/projects/domain/projects_repository.dart';
import 'package:intellipilot/features/projects/presentation/cubits/project_detail_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// What the meetings screens need to know about the viewer.
class MeetingViewer {
  const MeetingViewer({
    required this.timezone,
    this.access,
    this.me,
    this.projects = const [],
  });

  /// Rights in the project whose calendar is shown; null on the global
  /// calendar and on a meeting page (the meeting carries its own rights).
  final ProjectAccess? access;

  /// The viewer's own time zone (profile setting) — the default for new
  /// meetings, and the zone whose meetings need no zone suffix.
  final String timezone;

  /// The signed-in user, shown as the host of a meeting they create.
  final UserRef? me;

  /// The projects the viewer can see — names and colors of meetings, and the
  /// choices of the project picker and filter.
  final List<Project> projects;

  Project? projectById(String? id) {
    if (id == null) return null;
    for (final p in projects) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Names and colors only decorate the calendar: an unreadable list just
  /// leaves meetings undecorated.
  static Future<List<Project>> _listProjects() async {
    if (!getIt.isRegistered<ProjectsRepository>()) return const [];
    try {
      return (await getIt<ProjectsRepository>().listProjects()).valueOrNull ??
          const [];
    } on Object {
      return const [];
    }
  }

  static Future<MeetingViewer> load({String? projectId}) async {
    // All in flight at once; awaited separately to keep their types.
    final accessFuture = projectId == null
        ? null
        : getIt<ProjectAccessCache>().access(projectId);
    final profileFuture = getIt<ProfileRepository>().getProfile();
    final projectsFuture = _listProjects();
    final access = await accessFuture;
    final profile = (await profileFuture).valueOrNull;
    final projects = await projectsFuture;
    return MeetingViewer(
      access: access,
      timezone: profile?.timezone ?? 'UTC',
      me: profile == null
          ? null
          : UserRef(
              id: profile.id,
              username: profile.username,
              fullName: profile.fullName,
              email: profile.email,
              card: profile.card,
            ),
      projects: [...projects]
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
    );
  }
}

/// Resolves the viewer, then builds [builder]. With a [projectId] and
/// [requireView], someone without `meeting.view` there gets a "no access"
/// notice instead.
class MeetingViewerGate extends StatefulWidget {
  const MeetingViewerGate({
    required this.builder,
    this.projectId,
    this.requireView = true,
    super.key,
  });

  final String? projectId;
  final bool requireView;
  final Widget Function(BuildContext context, MeetingViewer viewer) builder;

  @override
  State<MeetingViewerGate> createState() => _MeetingViewerGateState();
}

class _MeetingViewerGateState extends State<MeetingViewerGate> {
  late Future<MeetingViewer> _viewer = MeetingViewer.load(
    projectId: widget.projectId,
  );

  @override
  void didUpdateWidget(covariant MeetingViewerGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.projectId != widget.projectId) {
      _viewer = MeetingViewer.load(projectId: widget.projectId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<MeetingViewer>(
      future: _viewer,
      builder: (context, snap) {
        final viewer = snap.data;
        if (viewer == null) {
          return const Center(child: CircularProgressIndicator());
        }
        final access = viewer.access;
        if (widget.requireView &&
            access != null &&
            !access.has(Permission.meetingView)) {
          final t = AppLocalizations.of(context);
          return EmptyState(
            icon: Icons.lock_outline,
            title: t.meetingsNoAccess,
          );
        }
        return widget.builder(context, viewer);
      },
    );
  }
}

/// The meetings dashboard: a month calendar and the selected day's meetings.
///
/// With a [projectId] it is that project's tab (its meetings only); without
/// one it is the top-level Meetings page across projects and meetings
/// without a project.
class MeetingsPage extends StatelessWidget {
  const MeetingsPage({this.projectId, super.key});

  final String? projectId;

  @override
  Widget build(BuildContext context) {
    return MeetingViewerGate(
      projectId: projectId,
      builder: (context, viewer) => BlocProvider<MeetingsCalendarCubit>(
        create: (_) {
          final c = MeetingsCalendarCubit(
            repo: getIt<MeetingsRepository>(),
            projectId: projectId,
            events: getIt.isRegistered<ProjectEventsService>()
                ? getIt<ProjectEventsService>()
                : null,
            meEvents: getIt.isRegistered<MeEventsService>()
                ? getIt<MeEventsService>().events
                : null,
            // Phones start with the list: a month grid of dots says little.
            initialMode: MediaQuery.sizeOf(context).width < 600
                ? CalendarMode.agenda
                : CalendarMode.month,
          );
          unawaited(c.load());
          return c;
        },
        child: MeetingsView(projectId: projectId, viewer: viewer),
      ),
    );
  }
}

/// Where a meeting opens from a calendar: inside the project's navigation
/// on a project tab, at its global address otherwise.
String meetingRouteFrom(String? projectTab, String meetingId) =>
    projectTab == null
    ? Routes.globalMeetingFor(meetingId)
    : Routes.meetingFor(projectTab, meetingId);

class MeetingsView extends StatelessWidget {
  const MeetingsView({required this.viewer, this.projectId, super.key});

  final String? projectId;
  final MeetingViewer viewer;

  bool get _global => projectId == null;

  Future<void> _create(BuildContext context) async {
    final t = AppLocalizations.of(context);
    final cubit = context.read<MeetingsCalendarCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final value = await showMeetingEditDialog(
      context,
      initialDate: cubit.state.selectedDay,
      defaultTimezone: viewer.timezone,
      projects: viewer.projects,
      initialProjectId: projectId ?? _filteredProject(cubit.state),
      me: viewer.me,
    );
    if (value == null) return;
    final res = await getIt<MeetingsRepository>().create(value.toCreate());
    res.when(
      ok: (m) => router.go(
        projectId != null && m.projectId == projectId
            ? Routes.meetingFor(projectId!, m.id)
            : Routes.globalMeetingFor(m.id),
      ),
      err: (f) => messenger.showSnackBar(
        SnackBar(content: Text(meetingFailureMessage(t, f))),
      ),
    );
  }

  /// Starts a meeting right now and opens its call. Without [withPeople] it
  /// is one click: nobody is invited and guests with the link join straight
  /// away. With it, a small dialog asks for the title, the people to ring
  /// and how guests get in.
  Future<void> _startNow(
    BuildContext context, {
    required bool withPeople,
  }) async {
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final now = DateTime.now();
    var title = instantMeetingTitle(context, now);
    var invitees = const <String>[];
    var guestMode = GuestMode.direct;
    if (withPeople) {
      final value = await showInstantMeetingDialog(
        context,
        initialTitle: title,
        me: viewer.me,
      );
      if (value == null) return;
      title = value.title;
      invitees = [for (final u in value.invitees) u.id];
      guestMode = value.guestMode;
    }
    final res = await getIt<MeetingsRepository>().create(
      instantMeetingRequest(
        title: title,
        // The dialog may have been open for a while.
        now: DateTime.now(),
        participantIds: invitees,
        guestMode: guestMode,
      ),
    );
    res.when(
      ok: (m) {
        if (m.callsEnabled) {
          router.go(Routes.meetingCallFor(m.id));
        } else {
          router.go(Routes.globalMeetingFor(m.id));
          messenger.showSnackBar(
            SnackBar(content: Text(t.meetingInstantCallsOff)),
          );
        }
      },
      err: (f) => messenger.showSnackBar(
        SnackBar(content: Text(meetingFailureMessage(t, f))),
      ),
    );
  }

  /// A project picked in the global filter preselects it for a new meeting.
  String? _filteredProject(MeetingsCalendarState s) {
    final f = s.projectFilter;
    return f == null || f == kNoProjectFilter ? null : f;
  }

  Color _colorOf(ColorScheme scheme, MeetingListItem m) => meetingAccent(
    scheme,
    viewer.projectById(m.projectId),
    hasProject: m.projectId != null,
  );

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final access = viewer.access;
    final canCreate =
        _global || (access != null && access.has(Permission.meetingCreate));

    return BlocBuilder<MeetingsCalendarCubit, MeetingsCalendarState>(
      builder: (context, state) {
        final cubit = context.read<MeetingsCalendarCubit>();
        void open(MeetingListItem m) =>
            context.go(meetingRouteFrom(projectId, m.id));
        final calendar = MonthCalendar(
          month: state.month,
          selectedDay: state.selectedDay,
          today: DateTime.now(),
          meetingsOn: state.meetingsOn,
          colorOf: (m) => _colorOf(scheme, m),
          onSelect: (d) => unawaited(cubit.selectDay(d)),
          onOpen: open,
          onPrevious: () => unawaited(cubit.shiftMonth(-1)),
          onNext: () => unawaited(cubit.shiftMonth(1)),
          onToday: () => unawaited(cubit.today()),
        );
        final week = WeekCalendar(
          weekStart: state.weekStart,
          selectedDay: state.selectedDay,
          today: DateTime.now(),
          meetingsOn: state.meetingsOn,
          colorOf: (m) => _colorOf(scheme, m),
          onSelect: (d) => unawaited(cubit.selectDay(d)),
          onOpen: open,
          onPrevious: () => unawaited(cubit.shift(-1)),
          onNext: () => unawaited(cubit.shift(1)),
          onToday: () => unawaited(cubit.today()),
        );
        final agenda = MeetingAgenda(
          month: state.month,
          meetings: state.meetings,
          today: DateTime.now(),
          viewerTimezone: viewer.timezone,
          showProject: _global,
          projectOf: viewer.projectById,
          onOpen: open,
          onPrevious: () => unawaited(cubit.shift(-1)),
          onNext: () => unawaited(cubit.shift(1)),
          onToday: () => unawaited(cubit.today()),
        );
        final dayList = _DayMeetings(
          state: state,
          viewer: viewer,
          showProject: _global,
          onOpen: open,
          onRetry: () => unawaited(cubit.load()),
        );

        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                t.meetingsTitle,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ModeToggle(mode: state.mode, onChanged: cubit.setMode),
                  if (_global) ...[
                    _ScopeToggle(
                      scope: state.scope,
                      onChanged: (s) => unawaited(cubit.setScope(s)),
                    ),
                    _ProjectFilter(
                      projects: viewer.projects,
                      value: state.projectFilter,
                      onChanged: (v) => unawaited(cubit.setProjectFilter(v)),
                    ),
                  ],
                  if (canCreate) ...[
                    Tooltip(
                      message: t.meetingsStartNowTooltip,
                      child: FilledButton.tonalIcon(
                        key: const Key('meetings-start-now'),
                        onPressed: () => unawaited(
                          _startNow(context, withPeople: false),
                        ),
                        icon: const Icon(Icons.bolt),
                        label: Text(t.meetingsStartNow),
                      ),
                    ),
                    Tooltip(
                      message: t.meetingsStartWithTooltip,
                      child: OutlinedButton.icon(
                        key: const Key('meetings-start-with'),
                        onPressed: () => unawaited(
                          _startNow(context, withPeople: true),
                        ),
                        icon: const Icon(Icons.group_add_outlined),
                        label: Text(t.meetingsStartWith),
                      ),
                    ),
                  ],
                  if (canCreate)
                    FilledButton.icon(
                      key: const Key('meetings-new'),
                      onPressed: () => unawaited(_create(context)),
                      icon: const Icon(Icons.add),
                      label: Text(t.meetingsNew),
                    ),
                ],
              ),
            ],
          ),
        );

        return LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 900;
            final progress = state.loading
                ? const LinearProgressIndicator(minHeight: 2)
                : const SizedBox(height: 2);
            if (wide && state.mode != CalendarMode.month) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  progress,
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                      child: state.mode == CalendarMode.week
                          ? week
                          : Center(
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  maxWidth: 900,
                                ),
                                child: agenda,
                              ),
                            ),
                    ),
                  ),
                ],
              );
            }
            if (!wide && state.mode != CalendarMode.month) {
              return CustomScrollView(
                slivers: [
                  SliverToBoxAdapter(child: header),
                  SliverToBoxAdapter(child: progress),
                  SliverToBoxAdapter(
                    child: state.mode == CalendarMode.week
                        ? Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                            child: SizedBox(height: 640, child: week),
                          )
                        : agenda,
                  ),
                ],
              );
            }
            if (wide) {
              final panelWidth = constraints.maxWidth >= 1400 ? 400.0 : 340.0;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  progress,
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                            child: calendar,
                          ),
                        ),
                        const VerticalDivider(width: 1),
                        SizedBox(width: panelWidth, child: dayList),
                      ],
                    ),
                  ),
                ],
              );
            }
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(child: header),
                SliverToBoxAdapter(child: progress),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  sliver: SliverToBoxAdapter(child: calendar),
                ),
                const SliverToBoxAdapter(child: Divider(height: 24)),
                SliverToBoxAdapter(child: dayList),
              ],
            );
          },
        );
      },
    );
  }
}

/// Month / Week / Agenda.
class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final CalendarMode mode;
  final ValueChanged<CalendarMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return SegmentedButton<CalendarMode>(
      key: const Key('meetings-mode'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: CalendarMode.month,
          icon: const Icon(Icons.calendar_view_month, size: 18),
          tooltip: t.meetingsViewMonth,
          label: Text(
            t.meetingsViewMonth,
            key: const Key('meetings-mode-month'),
          ),
        ),
        ButtonSegment(
          value: CalendarMode.week,
          icon: const Icon(Icons.calendar_view_week, size: 18),
          tooltip: t.meetingsViewWeek,
          label: Text(t.meetingsViewWeek, key: const Key('meetings-mode-week')),
        ),
        ButtonSegment(
          value: CalendarMode.agenda,
          icon: const Icon(Icons.view_agenda_outlined, size: 18),
          tooltip: t.meetingsViewAgenda,
          label: Text(
            t.meetingsViewAgenda,
            key: const Key('meetings-mode-agenda'),
          ),
        ),
      ],
      selected: {mode},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

/// My meetings / All I can see.
class _ScopeToggle extends StatelessWidget {
  const _ScopeToggle({required this.scope, required this.onChanged});

  final MeetingScope scope;
  final ValueChanged<MeetingScope> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return SegmentedButton<MeetingScope>(
      key: const Key('meetings-scope'),
      showSelectedIcon: false,
      segments: [
        ButtonSegment(
          value: MeetingScope.invited,
          icon: const Icon(Icons.person_outline, size: 18),
          label: Text(t.meetingsScopeMine),
        ),
        ButtonSegment(
          value: MeetingScope.visible,
          icon: const Icon(Icons.visibility_outlined, size: 18),
          label: Text(t.meetingsScopeVisible),
        ),
      ],
      selected: {scope},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

/// All projects / No project / one project.
class _ProjectFilter extends StatelessWidget {
  const _ProjectFilter({
    required this.projects,
    required this.value,
    required this.onChanged,
  });

  final List<Project> projects;
  final String? value;
  final ValueChanged<String?> onChanged;

  static const _all = '';

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return DropdownMenu<String>(
      key: const Key('meetings-project-filter'),
      initialSelection: value ?? _all,
      width: 240,
      leadingIcon: const Icon(Icons.filter_list),
      inputDecorationTheme: const InputDecorationTheme(
        isDense: true,
        border: OutlineInputBorder(),
        contentPadding: EdgeInsets.symmetric(horizontal: 12),
      ),
      menuHeight: 360,
      dropdownMenuEntries: [
        DropdownMenuEntry(value: _all, label: t.meetingsFilterAllProjects),
        DropdownMenuEntry(value: kNoProjectFilter, label: t.meetingNoProject),
        for (final p in projects) DropdownMenuEntry(value: p.id, label: p.name),
      ],
      onSelected: (v) => onChanged(v == null || v == _all ? null : v),
    );
  }
}

class _DayMeetings extends StatelessWidget {
  const _DayMeetings({
    required this.state,
    required this.viewer,
    required this.showProject,
    required this.onOpen,
    required this.onRetry,
  });

  final MeetingsCalendarState state;
  final MeetingViewer viewer;
  final bool showProject;
  final ValueChanged<MeetingListItem> onOpen;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final meetings = MonthCalendar.sortForDay(state.selectedMeetings);
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              meetingDayLabel(context, state.selectedDay),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (meetings.isNotEmpty)
              Text(
                t.meetingsCountOnDay(meetings.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
      if (state.failure != null)
        ListTile(
          leading: Icon(Icons.error_outline, color: theme.colorScheme.error),
          title: Text(t.meetingsLoadFailed),
          trailing: TextButton(onPressed: onRetry, child: Text(t.actionRetry)),
        )
      else if (meetings.isEmpty && !state.loading)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
          child: Column(
            children: [
              Icon(
                Icons.event_available_outlined,
                size: 40,
                color: theme.colorScheme.outline,
              ),
              const SizedBox(height: 8),
              Text(
                t.meetingsNoneOnDay,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      for (final m in meetings)
        MeetingTile(
          meeting: m,
          viewerTimezone: viewer.timezone,
          showProject: showProject,
          project: viewer.projectById(m.projectId),
          onTap: () => onOpen(m),
        ),
      const SizedBox(height: 16),
    ];
    return LayoutBuilder(
      builder: (context, c) => c.maxHeight.isFinite
          ? ListView(children: children)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
    );
  }
}
