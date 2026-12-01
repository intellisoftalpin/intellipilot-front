import 'dart:async';

import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/datetime/timezones.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/widgets/user_avatar.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/invitee_picker.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/recurrence_editor.dart';
import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A user known only by id — until the lookup answers, or when it can't
/// (an inactive account).
UserRef _placeholderUser(String id) => UserRef(
  id: id,
  username: '',
  fullName: '',
  email: '',
  card: const UserCard(),
);

/// What the meeting details dialog produced.
class MeetingFormValue {
  const MeetingFormValue({
    required this.title,
    required this.date,
    required this.timezone,
    this.startTime,
    this.endTime,
    this.location = '',
    this.description = '',
    this.projectId,
    this.projectChanged = false,
    this.hostId,
    this.inviteeIds = const [],
    this.cohostIds = const [],
    this.guestMode = GuestMode.lobby,
    this.autoRecord = false,
    this.recurrence,
    this.recurrenceChanged = false,
    this.dateChanged = false,
  });

  final String title;
  final DateTime date;
  final MeetingTime? startTime;
  final MeetingTime? endTime;
  final String timezone;
  final String location;
  final String description;

  /// Null for a meeting without a project.
  final String? projectId;

  /// Editing only: the project differs from the meeting's current one.
  final bool projectChanged;

  /// Editing only: the meeting's host, kept among the participants.
  final String? hostId;

  /// Everyone invited besides the host.
  final List<String> inviteeIds;
  final List<String> cohostIds;

  /// How guests with the meeting's code get into the call.
  final GuestMode guestMode;

  /// Record the call automatically when it starts.
  final bool autoRecord;

  /// The repeat rule, or null for a one-off meeting.
  final MeetingRecurrence? recurrence;

  /// Editing only: the rule differs from the meeting's (started, changed or
  /// stopped).
  final bool recurrenceChanged;

  /// Editing only: the meeting moved to another day.
  final bool dateChanged;

  CreateMeetingRequest toCreate() => CreateMeetingRequest(
    title: title,
    date: date,
    startTime: startTime,
    endTime: endTime,
    timezone: timezone,
    location: location,
    description: description,
    projectId: projectId,
    participantIds: inviteeIds,
    cohostIds: cohostIds,
    guestMode: guestMode,
    autoRecord: autoRecord,
    recurrence: recurrence,
  );

  /// Sends every field, so emptied ones are cleared on the server too.
  UpdateMeetingRequest toUpdate() => UpdateMeetingRequest(
    title: title,
    date: date,
    setTimes: true,
    startTime: startTime,
    endTime: endTime,
    timezone: timezone,
    location: location,
    description: description,
    setProject: projectChanged,
    projectId: projectId,
    participantIds: [?hostId, ...inviteeIds],
    cohostIds: cohostIds,
    guestMode: guestMode,
    autoRecord: autoRecord,
    setRecurrence: recurrenceChanged,
    recurrence: recurrence,
  );
}

/// Opens the create (when [initial] is null) or edit dialog.
///
/// [projects] are the ones offered in the project picker; [initialProjectId]
/// preselects one for a new meeting. [me] is shown as the host of a new
/// meeting (the server makes the creator its host).
Future<MeetingFormValue?> showMeetingEditDialog(
  BuildContext context, {
  required DateTime initialDate,
  required String defaultTimezone,
  Meeting? initial,
  List<Project> projects = const [],
  String? initialProjectId,
  UserRef? me,
}) => showDialog<MeetingFormValue>(
  context: context,
  builder: (_) => MeetingEditDialog(
    initialDate: initialDate,
    defaultTimezone: defaultTimezone,
    initial: initial,
    projects: projects,
    initialProjectId: initialProjectId,
    me: me,
  ),
);

class MeetingEditDialog extends StatefulWidget {
  const MeetingEditDialog({
    required this.initialDate,
    required this.defaultTimezone,
    this.initial,
    this.projects = const [],
    this.initialProjectId,
    this.me,
    super.key,
  });

  final DateTime initialDate;
  final String defaultTimezone;
  final Meeting? initial;
  final List<Project> projects;
  final String? initialProjectId;
  final UserRef? me;

  @override
  State<MeetingEditDialog> createState() => _MeetingEditDialogState();
}

class _MeetingEditDialogState extends State<MeetingEditDialog> {
  late final TextEditingController _title;
  late final TextEditingController _location;
  late final TextEditingController _description;
  late DateTime? _date;
  MeetingTime? _start;
  MeetingTime? _end;
  late String _timezone;
  MeetingFormError? _error;

  /// `null` = no project.
  String? _projectId;
  UserRef? _host;
  List<UserRef> _invitees = [];
  final Set<String> _cohosts = {};
  late GuestMode _guestMode;
  late bool _autoRecord;
  MeetingRecurrence? _recurrence;

  @override
  void initState() {
    super.initState();
    final m = widget.initial;
    _projectId = m == null ? widget.initialProjectId : m.projectId;
    if (m == null) {
      _host = widget.me;
    } else {
      final hostId = m.hostId;
      _host = hostId == null ? null : _placeholderUser(hostId);
      _invitees = [
        for (final id in m.participantIds)
          if (id != hostId) _placeholderUser(id),
      ];
      _cohosts.addAll(m.cohostIds.where((id) => id != hostId));
      unawaited(_resolveNames(m.participantIds));
    }
    _title = TextEditingController(text: m?.title ?? '');
    _location = TextEditingController(text: m?.location ?? '');
    _description = TextEditingController(text: m?.description ?? '');
    _date = m?.date ?? widget.initialDate;
    _start = m?.startTime;
    _end = m?.endTime;
    _timezone = m?.timezone ?? widget.defaultTimezone;
    _guestMode = m?.guestMode ?? GuestMode.lobby;
    _autoRecord = m?.autoRecord ?? false;
    _recurrence = m?.recurrence;
  }

  /// Swap the id-only placeholders for real names and avatars.
  Future<void> _resolveNames(List<String> ids) async {
    if (ids.isEmpty || !getIt.isRegistered<MeetingsRepository>()) return;
    final res = await getIt<MeetingsRepository>().usersByIds(ids);
    final users = {for (final u in res.valueOrNull ?? <UserRef>[]) u.id: u};
    if (!mounted || users.isEmpty) return;
    setState(() {
      final host = _host;
      if (host != null) _host = users[host.id] ?? host;
      _invitees = [for (final u in _invitees) users[u.id] ?? u];
    });
  }

  Future<void> _addInvitee() async {
    final picked = await showInviteePicker(
      context,
      projectId: _projectId,
      exclude: {?_host?.id, for (final u in _invitees) u.id},
    );
    if (picked == null || !mounted) return;
    setState(() => _invitees = [..._invitees, picked]);
  }

  bool get _projectChanged {
    final m = widget.initial;
    return m != null && m.projectId != _projectId;
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(now.year - 20),
      lastDate: DateTime(now.year + 20),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<MeetingTime?> _pickTime(
    MeetingTime? current,
    MeetingTime fallback,
  ) async {
    final initial = current ?? fallback;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    );
    return picked == null ? null : MeetingTime(picked.hour, picked.minute);
  }

  Future<void> _submit() async {
    final error = validateMeetingForm(
      title: _title.text,
      date: _date,
      start: _start,
      end: _end,
    );
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (_projectChanged) {
      final t = AppLocalizations.of(context);
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(t.meetingMoveTitle),
          content: Text(t.meetingMoveConfirm),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(t.actionCancel),
            ),
            FilledButton(
              key: const Key('meeting-move-confirm'),
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(t.meetingMoveAction),
            ),
          ],
        ),
      );
      if (!(ok ?? false) || !mounted) return;
    }
    final inviteeIds = [for (final u in _invitees) u.id];
    Navigator.of(context).pop(
      MeetingFormValue(
        title: _title.text.trim(),
        date: _date!,
        startTime: _start,
        endTime: _start == null ? null : _end,
        timezone: _timezone,
        location: _location.text.trim(),
        description: _description.text,
        projectId: _projectId,
        projectChanged: _projectChanged,
        hostId: widget.initial?.hostId,
        inviteeIds: inviteeIds,
        cohostIds: [
          for (final id in inviteeIds)
            if (_cohosts.contains(id)) id,
        ],
        guestMode: _guestMode,
        autoRecord: _autoRecord,
        recurrence: _recurrence,
        recurrenceChanged:
            widget.initial != null && _recurrence != widget.initial!.recurrence,
        dateChanged: widget.initial != null && _date != widget.initial!.date,
      ),
    );
  }

  Widget _callSection(AppLocalizations t) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t.meetingCallSettings,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
        SwitchListTile(
          key: const Key('meeting-guest-lobby'),
          contentPadding: EdgeInsets.zero,
          title: Text(t.meetingGuestLobby),
          subtitle: Text(
            _guestMode == GuestMode.lobby
                ? t.meetingGuestLobbyOn
                : t.meetingGuestLobbyOff,
          ),
          value: _guestMode == GuestMode.lobby,
          onChanged: (v) => setState(
            () => _guestMode = v ? GuestMode.lobby : GuestMode.direct,
          ),
        ),
        SwitchListTile(
          key: const Key('meeting-auto-record'),
          contentPadding: EdgeInsets.zero,
          title: Text(t.meetingAutoRecord),
          subtitle: Text(t.meetingAutoRecordHelp),
          value: _autoRecord,
          onChanged: (v) => setState(() => _autoRecord = v),
        ),
      ],
    );
  }

  Widget _projectPicker(AppLocalizations t) {
    // The meeting's own project stays selectable even when the viewer's
    // project list doesn't carry it.
    final known = {for (final p in widget.projects) p.id: p};
    final current = _projectId;
    return DropdownMenu<String>(
      key: const Key('meeting-project'),
      initialSelection: current ?? '',
      label: Text(t.meetingFieldProject),
      expandedInsets: EdgeInsets.zero,
      enableFilter: true,
      requestFocusOnTap: true,
      menuHeight: 320,
      leadingIcon: const Icon(Icons.folder_outlined),
      dropdownMenuEntries: [
        DropdownMenuEntry<String>(value: '', label: t.meetingNoProject),
        if (current != null && !known.containsKey(current))
          DropdownMenuEntry<String>(value: current, label: '…'),
        for (final p in widget.projects)
          DropdownMenuEntry<String>(value: p.id, label: p.name),
      ],
      onSelected: (v) =>
          setState(() => _projectId = (v ?? '').isEmpty ? null : v),
    );
  }

  Widget _inviteeSection(AppLocalizations t) {
    final theme = Theme.of(context);
    final host = _host;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              t.meetingInvitees,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            TextButton.icon(
              key: const Key('meeting-invite-add'),
              onPressed: () => unawaited(_addInvitee()),
              icon: const Icon(Icons.person_add_alt, size: 18),
              label: Text(t.meetingInviteAdd),
            ),
          ],
        ),
        if (host != null)
          _InviteeRow(
            user: host,
            isYou: widget.me?.id == host.id,
            trailing: _RolePill(label: t.meetingHost, strong: true),
          ),
        for (final u in _invitees)
          _InviteeRow(
            key: ValueKey('invitee-${u.id}'),
            user: u,
            isYou: widget.me?.id == u.id,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilterChip(
                  key: Key('meeting-cohost-${u.id}'),
                  label: Text(t.meetingCohost),
                  selected: _cohosts.contains(u.id),
                  visualDensity: VisualDensity.compact,
                  onSelected: (v) => setState(
                    () => v ? _cohosts.add(u.id) : _cohosts.remove(u.id),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  tooltip: t.actionRemove,
                  onPressed: () => setState(() {
                    _invitees = [
                      for (final x in _invitees)
                        if (x.id != u.id) x,
                    ];
                    _cohosts.remove(u.id);
                  }),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final ml = MaterialLocalizations.of(context);
    final zones = {...kTimezones, _timezone}.toList();
    return AlertDialog(
      title: Text(
        widget.initial == null ? t.meetingCreateTitle : t.meetingEditTitle,
      ),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _projectPicker(t),
              const SizedBox(height: 12),
              TextField(
                key: const Key('meeting-title'),
                controller: _title,
                autofocus: widget.initial == null,
                maxLength: 300,
                decoration: InputDecoration(labelText: t.meetingFieldTitle),
                onSubmitted: (_) => unawaited(_submit()),
              ),
              const SizedBox(height: 8),
              _PickerField(
                key: const Key('meeting-date'),
                label: t.meetingFieldDate,
                value: _date == null ? null : ml.formatMediumDate(_date!),
                icon: Icons.event_outlined,
                onTap: _pickDate,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _PickerField(
                      key: const Key('meeting-start'),
                      label: t.meetingFieldStart,
                      value: _start?.wire,
                      icon: Icons.schedule_outlined,
                      onTap: () async {
                        final v = await _pickTime(
                          _start,
                          const MeetingTime(9, 0),
                        );
                        if (v != null) setState(() => _start = v);
                      },
                      onClear: _start == null
                          ? null
                          : () => setState(() {
                              _start = null;
                              _end = null;
                            }),
                      clearTooltip: t.meetingClearTime,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _PickerField(
                      key: const Key('meeting-end'),
                      label: t.meetingFieldEnd,
                      value: _end?.wire,
                      icon: Icons.schedule_outlined,
                      onTap: () async {
                        final s = _start;
                        final v = await _pickTime(
                          _end,
                          s == null
                              ? const MeetingTime(10, 0)
                              : MeetingTime(
                                  (s.hour + 1).clamp(0, 23),
                                  s.minute,
                                ),
                        );
                        if (v != null) setState(() => _end = v);
                      },
                      onClear: _end == null
                          ? null
                          : () => setState(() => _end = null),
                      clearTooltip: t.meetingClearTime,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              DropdownMenu<String>(
                initialSelection: _timezone,
                label: Text(t.meetingFieldTimezone),
                expandedInsets: EdgeInsets.zero,
                enableFilter: true,
                requestFocusOnTap: true,
                menuHeight: 320,
                dropdownMenuEntries: [
                  for (final tz in zones)
                    DropdownMenuEntry<String>(value: tz, label: tz),
                ],
                onSelected: (v) {
                  if (v != null) setState(() => _timezone = v);
                },
              ),
              const SizedBox(height: 8),
              RecurrenceEditor(
                value: _recurrence,
                start: _date,
                onChanged: (r) => setState(() => _recurrence = r),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _location,
                maxLength: 2000,
                decoration: InputDecoration(
                  labelText: t.meetingFieldLocation,
                  counterText: '',
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _description,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: t.meetingFieldDescription,
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              _inviteeSection(t),
              const SizedBox(height: 12),
              _callSection(t),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  meetingFormErrorText(t, _error!),
                  key: const Key('meeting-form-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.actionCancel),
        ),
        FilledButton(
          key: const Key('meeting-submit'),
          onPressed: () => unawaited(_submit()),
          child: Text(widget.initial == null ? t.actionCreate : t.actionSave),
        ),
      ],
    );
  }
}

/// A read-only field that opens a picker, with an optional clear button.
class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.onClear,
    this.clearTooltip,
    super.key,
  });

  final String label;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;
  final VoidCallback? onClear;
  final String? clearTooltip;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon),
          suffixIcon: onClear == null
              ? null
              : IconButton(
                  icon: const Icon(Icons.clear),
                  tooltip: clearTooltip,
                  onPressed: onClear,
                ),
        ),
        isEmpty: value == null,
        child: Text(value ?? ''),
      ),
    );
  }
}

class _InviteeRow extends StatelessWidget {
  const _InviteeRow({
    required this.user,
    required this.isYou,
    required this.trailing,
    super.key,
  });

  final UserRef user;
  final bool isYou;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final name = user.displayName;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          UserAvatar(user: user, size: 28, enableHover: false),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isYou ? '$name (${t.meetingYou})' : name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          trailing,
        ],
      ),
    );
  }
}

class _RolePill extends StatelessWidget {
  const _RolePill({required this.label, this.strong = false});
  final String label;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(right: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: strong ? scheme.primaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: strong
              ? scheme.onPrimaryContainer
              : scheme.onSecondaryContainer,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
