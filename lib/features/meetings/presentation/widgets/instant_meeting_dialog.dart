import 'dart:async';

import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/widgets/user_avatar.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/invitee_picker.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// The request for a meeting without a project that starts this minute.
///
/// The start is sent in UTC: the app does not know the device's IANA zone,
/// and a start in the wrong zone would be hours off (and never ring).
CreateMeetingRequest instantMeetingRequest({
  required String title,
  required DateTime now,
  List<String> participantIds = const [],
  GuestMode guestMode = GuestMode.direct,
}) {
  final utc = now.toUtc();
  return CreateMeetingRequest(
    title: title,
    date: DateTime(utc.year, utc.month, utc.day),
    startTime: MeetingTime(utc.hour, utc.minute),
    timezone: 'UTC',
    participantIds: participantIds,
    guestMode: guestMode,
  );
}

/// "Instant meeting, 28 Dec 16:40" in the viewer's language and local time.
String instantMeetingTitle(BuildContext context, DateTime now) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  final when = DateFormat.MMMd(locale).add_Hm().format(now.toLocal());
  return AppLocalizations.of(context).meetingInstantTitle(when);
}

/// What the "start with people" dialog returns.
class InstantMeetingValue {
  const InstantMeetingValue({
    required this.title,
    required this.invitees,
    required this.guestMode,
  });

  final String title;
  final List<UserRef> invitees;
  final GuestMode guestMode;
}

/// Asks for the title, the people to ring and how guests get in, for a
/// meeting that starts as soon as it is confirmed. Null when cancelled.
Future<InstantMeetingValue?> showInstantMeetingDialog(
  BuildContext context, {
  required String initialTitle,
  UserRef? me,
}) => showDialog<InstantMeetingValue>(
  context: context,
  builder: (_) => _InstantMeetingDialog(initialTitle: initialTitle, me: me),
);

class _InstantMeetingDialog extends StatefulWidget {
  const _InstantMeetingDialog({required this.initialTitle, this.me});

  final String initialTitle;
  final UserRef? me;

  @override
  State<_InstantMeetingDialog> createState() => _InstantMeetingDialogState();
}

class _InstantMeetingDialogState extends State<_InstantMeetingDialog> {
  late final _title = TextEditingController(text: widget.initialTitle);
  List<UserRef> _invitees = const [];
  GuestMode _guestMode = GuestMode.lobby;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final picked = await showInviteePicker(
      context,
      projectId: null,
      exclude: {?widget.me?.id, for (final u in _invitees) u.id},
    );
    if (picked == null || !mounted) return;
    setState(() => _invitees = [..._invitees, picked]);
  }

  void _submit() {
    final title = _title.text.trim();
    Navigator.of(context).pop(
      InstantMeetingValue(
        title: title.isEmpty ? widget.initialTitle : title,
        invitees: _invitees,
        guestMode: _guestMode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(t.meetingInstantDialogTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  key: const Key('instant-meeting-title'),
                  controller: _title,
                  autofocus: true,
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _submit(),
                  decoration: InputDecoration(labelText: t.meetingFieldTitle),
                ),
                const SizedBox(height: 16),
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
                      key: const Key('instant-meeting-invite-add'),
                      onPressed: () => unawaited(_add()),
                      icon: const Icon(Icons.person_add_alt, size: 18),
                      label: Text(t.meetingInviteAdd),
                    ),
                  ],
                ),
                if (_invitees.isEmpty)
                  Text(
                    t.meetingInstantNoInvitees,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                for (final u in _invitees)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      children: [
                        UserAvatar(user: u, size: 28, enableHover: false),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            u.displayName,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          key: Key('instant-meeting-invite-remove-${u.id}'),
                          tooltip: t.meetingInstantRemoveInvitee,
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(
                            () => _invitees = [
                              for (final x in _invitees)
                                if (x.id != u.id) x,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                SwitchListTile(
                  key: const Key('instant-meeting-guest-lobby'),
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
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.actionCancel),
        ),
        FilledButton.icon(
          key: const Key('instant-meeting-start'),
          onPressed: _submit,
          icon: const Icon(Icons.videocam),
          label: Text(t.meetingInstantStart),
        ),
      ],
    );
  }
}
