import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/features/calls/ring/call_ring_cubit.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Sits above every screen of the signed-in app: rings for meetings
/// starting now ("<title> is starting" with Join / Dismiss, a looping sound and — in
/// a hidden tab — a system notification), and announces guests waiting in
/// the lobby of the user's meetings. When [userId] changes (sign-out, another
/// account) everything shown for the previous user goes away.
///
/// The stream itself is run by a `MeEventsSession`.
class CallRinger extends StatefulWidget {
  const CallRinger({
    required this.child,
    required this.service,
    required this.userId,
    required this.onOpenCall,
    this.sound,
    this.notifications,
    super.key,
  });

  final Widget child;
  final MeEventsService service;

  /// Whose events [service] carries (null: nobody's).
  final ValueListenable<String?> userId;

  /// Opens a meeting's call (its pre-join screen).
  final void Function(String meetingId, String? projectId) onOpenCall;
  final RingSound? sound;
  final CallNotifications? notifications;

  @override
  State<CallRinger> createState() => _CallRingerState();
}

class _CallRingerState extends State<CallRinger> {
  late final CallRingCubit _cubit = CallRingCubit(
    events: widget.service.events,
    sound: widget.sound ?? platformRingSound(),
    notifications: widget.notifications ?? platformCallNotifications(),
    onOpenCall: (r) => widget.onOpenCall(r.meetingId, r.projectId),
  );
  StreamSubscription<LobbyRequested>? _lobby;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _lobbySnack;

  @override
  void initState() {
    super.initState();
    widget.userId.addListener(_onUserChanged);
    _lobby = _cubit.lobbyRequests.listen(_onLobby);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final t = AppLocalizations.of(context);
    _cubit.notificationText = (ring) =>
        (title: t.callRingTitle(ring.title), body: t.callRingBody);
  }

  @override
  void dispose() {
    widget.userId.removeListener(_onUserChanged);
    unawaited(_lobby?.cancel());
    unawaited(_cubit.close());
    super.dispose();
  }

  /// Another user (or nobody): drop the previous user's ring and lobby
  /// notice.
  void _onUserChanged() {
    _cubit.dismiss();
    _lobbySnack?.close();
    _lobbySnack = null;
  }

  void _onLobby(LobbyRequested e) {
    if (!mounted) return;
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;
    messenger.hideCurrentSnackBar();
    _lobbySnack = messenger.showSnackBar(
      SnackBar(
        key: const Key('call-lobby-request'),
        content: Text(t.callLobbyRequest(e.name, e.title)),
        duration: const Duration(seconds: 10),
        persist: false,
        action: SnackBarAction(
          label: t.callLobbyOpen,
          onPressed: () => widget.onOpenCall(e.meetingId, null),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        BlocBuilder<CallRingCubit, CallRingState>(
          bloc: _cubit,
          builder: (context, s) {
            final ring = s.ring;
            if (ring == null) return const SizedBox.shrink();
            return Positioned(
              top: 16,
              right: 16,
              left: MediaQuery.sizeOf(context).width < 480 ? 16 : null,
              child: SafeArea(
                child: _RingCard(
                  ring: ring,
                  access: s.access,
                  onJoin: () {
                    final r = _cubit.join();
                    if (r != null) widget.onOpenCall(r.meetingId, r.projectId);
                  },
                  onDismiss: _cubit.dismiss,
                  onEnableNotifications: () =>
                      unawaited(_cubit.enableNotifications()),
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

class _RingCard extends StatelessWidget {
  const _RingCard({
    required this.ring,
    required this.access,
    required this.onJoin,
    required this.onDismiss,
    required this.onEnableNotifications,
  });

  final MeetingRing ring;
  final NotificationAccess access;
  final VoidCallback onJoin;
  final VoidCallback onDismiss;
  final VoidCallback onEnableNotifications;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 380),
      child: Material(
        key: const Key('call-ring'),
        elevation: 8,
        color: scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  CircleAvatar(
                    backgroundColor: scheme.primaryContainer,
                    child: Icon(
                      Icons.videocam,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.callRingTitle(ring.title),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          t.callRingBody,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  if (access == NotificationAccess.notAsked)
                    TextButton(
                      key: const Key('call-ring-notify'),
                      onPressed: onEnableNotifications,
                      child: Text(t.callRingEnableNotifications),
                    ),
                  TextButton(
                    key: const Key('call-ring-dismiss'),
                    onPressed: onDismiss,
                    child: Text(t.callDismiss),
                  ),
                  FilledButton.icon(
                    key: const Key('call-ring-join'),
                    icon: const Icon(Icons.call),
                    label: Text(t.callJoin),
                    onPressed: onJoin,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
