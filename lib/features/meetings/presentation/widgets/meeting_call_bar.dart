import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/core/network/api_config.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/cubits/meeting_detail_cubit.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String _origin() => kIsWeb
    ? Uri.base.origin
    : (getIt.isRegistered<ApiConfig>() ? getIt<ApiConfig>().baseUrl : '');

/// The address a guest opens to join with [code].
String guestJoinLink(String code) => '${_origin()}/join/$code';

/// The address of a meeting's page, for signed-in users invited to it.
String meetingPageLink(String meetingId) =>
    '${_origin()}${Routes.globalMeetingFor(meetingId)}';

/// The meeting's call: a live badge, the Join button and — for moderators —
/// the guest code with its link. Shows nothing when there is no call to
/// offer.
class MeetingCallBar extends StatelessWidget {
  const MeetingCallBar({
    required this.meeting,
    required this.callRoute,
    super.key,
  });

  final Meeting meeting;
  final String callRoute;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final canJoin = meeting.callsEnabled && meeting.canJoin;
    final code = meeting.guestCode;
    final showCode =
        meeting.callsEnabled && meeting.canModerate && code != null;
    if (!canJoin && !meeting.isLive && !showCode) {
      return const SizedBox.shrink();
    }
    final supported = callsSupportedHere;
    return Padding(
      padding: const EdgeInsets.fromLTRB(60, 0, 16, 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (meeting.isLive) const MeetingLiveBadge(),
          if (canJoin)
            FilledButton.icon(
              key: const Key('meeting-join-call'),
              icon: const Icon(Icons.videocam),
              label: Text(t.callJoin),
              onPressed: supported ? () => context.go(callRoute) : null,
            ),
          if (canJoin && !supported)
            Text(
              t.callWebOnly,
              key: const Key('meeting-call-web-only'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          if (showCode) _GuestCode(code: code),
        ],
      ),
    );
  }
}

/// A red "Live" pill.
class MeetingLiveBadge extends StatelessWidget {
  const MeetingLiveBadge({this.compact = false, super.key});

  /// A small dot-and-word version for dense lists.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: const Key('meeting-live-badge'),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 6 : 10,
        vertical: compact ? 1 : 4,
      ),
      decoration: BoxDecoration(
        color: scheme.error,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: compact ? 6 : 8, color: scheme.onError),
          SizedBox(width: compact ? 3 : 6),
          Text(
            t.callLive,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: scheme.onError,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _GuestCode extends StatelessWidget {
  const _GuestCode({required this.code});
  final String code;

  Future<void> _copy(BuildContext context) async {
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: guestJoinLink(code)));
    messenger.showSnackBar(SnackBar(content: Text(t.callGuestLinkCopied)));
  }

  Future<void> _regenerate(BuildContext context) async {
    final t = AppLocalizations.of(context);
    final cubit = context.read<MeetingDetailCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.callGuestCodeRegenerateTitle),
        content: Text(t.callGuestCodeRegenerateConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.actionCancel),
          ),
          FilledButton(
            key: const Key('meeting-guest-code-regenerate-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.callGuestCodeRegenerate),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    final failure = await cubit.regenerateGuestCode();
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(meetingFailureMessage(t, failure))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 2, 4, 2),
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.person_add_alt_outlined,
            size: 18,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  t.callGuestCode(code),
                  key: const Key('meeting-guest-code'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                SelectableText(
                  guestJoinLink(code),
                  key: const Key('meeting-guest-link'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: const Key('meeting-guest-link-copy'),
            icon: const Icon(Icons.copy, size: 18),
            tooltip: t.callGuestLinkCopy,
            onPressed: () => unawaited(_copy(context)),
          ),
          IconButton(
            key: const Key('meeting-guest-code-regenerate'),
            icon: const Icon(Icons.refresh, size: 18),
            tooltip: t.callGuestCodeRegenerate,
            onPressed: () => unawaited(_regenerate(context)),
          ),
        ],
      ),
    );
  }
}
