import 'dart:async';

import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/models/user_ref.dart';
import 'package:intellipilot/core/widgets/user_avatar.dart';
import 'package:intellipilot/features/activity/data/project_lookups_cache.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The project's members, or an empty list when they can't be read.
Future<List<UserRef>> projectMembers(String projectId) async {
  if (!getIt.isRegistered<ProjectLookupsCache>()) return const [];
  final lookups = await getIt<ProjectLookupsCache>().get(projectId);
  final members = [
    for (final m in lookups?.membersById.values ?? const <UserRef>[])
      if (m.id.isNotEmpty) m,
  ];
  members.sort(
    (a, b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()),
  );
  return members;
}

/// Picks one person to invite. With a [projectId] the choice is that
/// project's members (filtered locally); without one it searches every
/// active user on the server as the user types. [exclude] are already
/// invited.
Future<UserRef?> showInviteePicker(
  BuildContext context, {
  required String? projectId,
  Set<String> exclude = const {},
}) => showDialog<UserRef>(
  context: context,
  builder: (_) => _InviteePickerDialog(projectId: projectId, exclude: exclude),
);

class _InviteePickerDialog extends StatefulWidget {
  const _InviteePickerDialog({required this.projectId, required this.exclude});

  final String? projectId;
  final Set<String> exclude;

  @override
  State<_InviteePickerDialog> createState() => _InviteePickerDialogState();
}

class _InviteePickerDialogState extends State<_InviteePickerDialog> {
  String _query = '';
  Timer? _debounce;
  bool _loading = false;
  List<UserRef> _members = const [];
  List<UserRef> _found = const [];
  int _seq = 0;

  bool get _searchesServer => widget.projectId == null;

  @override
  void initState() {
    super.initState();
    final pid = widget.projectId;
    if (pid != null) {
      _loading = true;
      unawaited(
        projectMembers(pid).then((m) {
          if (mounted) {
            setState(() {
              _members = m;
              _loading = false;
            });
          }
        }),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _onChanged(String v) {
    setState(() => _query = v);
    if (!_searchesServer) return;
    _debounce?.cancel();
    final q = v.trim();
    if (q.isEmpty) {
      setState(() {
        _found = const [];
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      final seq = ++_seq;
      setState(() => _loading = true);
      final res = await getIt<MeetingsRepository>().searchUsers(q);
      if (!mounted || seq != _seq) return;
      setState(() {
        _found = res.valueOrNull ?? const [];
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final q = _query.trim().toLowerCase();
    final source = _searchesServer
        ? _found
        : _members
              .where(
                (m) =>
                    q.isEmpty ||
                    m.displayName.toLowerCase().contains(q) ||
                    m.username.toLowerCase().contains(q),
              )
              .toList();
    final shown = source.where((u) => !widget.exclude.contains(u.id)).toList();
    final hint = _searchesServer && q.isEmpty
        ? t.meetingInviteSearchHint
        : t.meetingInviteNoResults;
    return AlertDialog(
      title: Text(t.meetingInviteAdd),
      content: SizedBox(
        width: 480,
        height: 420,
        child: Column(
          children: [
            TextField(
              key: const Key('meeting-invitee-search'),
              autofocus: true,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: t.meetingInviteSearchHint,
              ),
              onChanged: _onChanged,
            ),
            const SizedBox(height: 8),
            if (_loading) const LinearProgressIndicator(minHeight: 2),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Text(
                        _loading ? '' : hint,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : ListView.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, i) {
                        final u = shown[i];
                        return ListTile(
                          dense: true,
                          leading: UserAvatar(user: u, size: 28),
                          title: Text(
                            u.displayName,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: u.username.isEmpty
                              ? null
                              : Text('@${u.username}'),
                          onTap: () => Navigator.of(context).pop(u),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.actionCancel),
        ),
      ],
    );
  }
}
