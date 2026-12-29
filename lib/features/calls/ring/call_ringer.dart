import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/features/calls/ring/call_ring_cubit.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Sits above every screen of the signed-in app: shows a red banner (title,
/// time, the first lines of the description and a big Join button) for each
/// meeting the user is invited to that starts now or whose call is live,
/// rings for the ones starting now (a looping sound and — in a hidden tab —
/// a system notification), and announces guests waiting in the lobby of the
/// user's meetings. When [userId] changes (sign-out, another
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
    this.loadMeeting,
    this.loadLive,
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

  /// How banners get a meeting's details and the calls live already; by
  /// default from the app's `MeetingsRepository`, when there is one.
  final MeetingBriefLoader? loadMeeting;
  final LiveMeetingsLoader? loadLive;

  @override
  State<CallRinger> createState() => _CallRingerState();
}

class _CallRingerState extends State<CallRinger> {
  late final CallRingCubit _cubit = CallRingCubit(
    events: widget.service.events,
    sound: widget.sound ?? platformRingSound(),
    notifications: widget.notifications ?? platformCallNotifications(),
    onOpenCall: (r) => widget.onOpenCall(r.meetingId, r.projectId),
    loadMeeting: widget.loadMeeting ?? _repoLoadMeeting(),
    loadLive: widget.loadLive ?? _repoLoadLive(),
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

  /// Another user (or nobody): drop the previous user's banners and lobby
  /// notice, then look up the new user's live calls.
  void _onUserChanged() {
    _cubit.clear();
    _lobbySnack?.close();
    _lobbySnack = null;
    if (widget.userId.value != null) unawaited(_cubit.resync());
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
            if (s.banners.isEmpty) return const SizedBox.shrink();
            // Newest first; more than three would cover the page.
            final shown = s.banners.reversed.take(3).toList();
            return Positioned(
              top: 16,
              right: 16,
              left: MediaQuery.sizeOf(context).width < 480 ? 16 : null,
              child: SafeArea(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final (i, b) in shown.indexed)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 12),
                        child: _LiveBannerCard(
                          banner: b,
                          first: i == 0,
                          access: s.access,
                          onJoin: () {
                            final j = _cubit.joinMeeting(b.meetingId);
                            if (j != null) {
                              widget.onOpenCall(j.meetingId, j.projectId);
                            }
                          },
                          onDismiss: () => _cubit.dismissMeeting(b.meetingId),
                          onEnableNotifications: () =>
                              unawaited(_cubit.enableNotifications()),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }
}

MeetingBrief _briefOf(Meeting m) => MeetingBrief(
  title: m.title,
  projectId: m.projectId,
  startsAt: m.startsAt,
  liveSince: m.liveSince,
  description: m.description,
  canJoin: m.canJoin && m.callsEnabled,
);

MeetingBriefLoader? _repoLoadMeeting() {
  if (!getIt.isRegistered<MeetingsRepository>()) return null;
  return (id) async {
    final res = await getIt<MeetingsRepository>().get(id);
    final m = res.valueOrNull;
    return m == null ? null : _briefOf(m);
  };
}

/// The live calls among the meetings the user is invited to around today
/// (a call can run past midnight, and days differ between time zones).
LiveMeetingsLoader? _repoLoadLive() {
  if (!getIt.isRegistered<MeetingsRepository>()) return null;
  return () async {
    final repo = getIt<MeetingsRepository>();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final res = await repo.listRange(
      from: today.subtract(const Duration(days: 1)),
      to: today.add(const Duration(days: 1)),
    );
    final range = res.valueOrNull;
    if (range == null) return const {};
    final live = <String, MeetingBrief>{};
    for (final item in range.meetings.where((m) => m.isLive)) {
      final m = (await repo.get(item.id)).valueOrNull;
      if (m != null && m.isLive) live[m.id] = _briefOf(m);
    }
    return live;
  };
}

/// The banner's red: the same in light and dark themes, so it reads as an
/// alarm on any background.
const _bannerRed = Color(0xFFD81E2C);
const _bannerOn = Colors.white;

class _LiveBannerCard extends StatelessWidget {
  const _LiveBannerCard({
    required this.banner,
    required this.first,
    required this.access,
    required this.onJoin,
    required this.onDismiss,
    required this.onEnableNotifications,
  });

  final LiveBanner banner;

  /// The topmost banner carries the plain keys; the others add the meeting.
  final bool first;
  final NotificationAccess access;
  final VoidCallback onJoin;
  final VoidCallback onDismiss;
  final VoidCallback onEnableNotifications;

  Key _key(String name) => Key(first ? name : '$name-${banner.meetingId}');

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final starts = banner.startsAt?.toLocal();
    final since = banner.liveSince?.toLocal();
    final description = banner.description.trim();
    final title = banner.live || !banner.ringing
        ? banner.title
        : t.callRingTitle(banner.title);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Material(
        key: _key('call-ring'),
        elevation: 12,
        color: _bannerRed,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 12, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.videocam, color: _bannerOn, size: 22),
                  const SizedBox(width: 8),
                  if (banner.live)
                    Container(
                      key: _key('call-ring-live'),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: _bannerOn,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        t.callBannerLive,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: _bannerRed,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                  if (banner.live) const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      banner.live && since != null
                          ? t.callBannerSince(hhmm(since))
                          : starts != null
                          ? t.callBannerStarts(hhmm(starts))
                          : t.callRingBody,
                      key: _key('call-ring-time'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: _bannerOn,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  // No tooltip: the banner sits above the app's Navigator,
                  // where there is no Overlay to show one in.
                  IconButton(
                    key: _key('call-ring-dismiss'),
                    onPressed: onDismiss,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.close,
                      color: _bannerOn,
                      semanticLabel: t.callDismiss,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: _bannerOn,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),
              if (description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6, right: 6),
                  child: Text(
                    description,
                    key: _key('call-ring-description'),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: _bannerOn.withValues(alpha: 0.92),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: FilledButton.icon(
                  key: _key('call-ring-join'),
                  style: FilledButton.styleFrom(
                    backgroundColor: _bannerOn,
                    foregroundColor: _bannerRed,
                    minimumSize: const Size.fromHeight(52),
                    textStyle: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.call, size: 24),
                  label: Text(t.callBannerJoin),
                  onPressed: onJoin,
                ),
              ),
              if (access == NotificationAccess.notAsked)
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    key: _key('call-ring-notify'),
                    style: TextButton.styleFrom(foregroundColor: _bannerOn),
                    onPressed: onEnableNotifications,
                    child: Text(t.callRingEnableNotifications),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
