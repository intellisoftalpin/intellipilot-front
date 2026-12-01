import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Everyone in the call — raised hands first, in the order they went up —
/// with moderator actions per person and "mute all". Moderators also see
/// the guests waiting in the lobby at the top.
class ParticipantsPanel extends StatelessWidget {
  const ParticipantsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final cubit = context.read<CallCubit>();
    return BlocBuilder<CallCubit, CallViewState>(
      builder: (context, s) {
        final hands = s.handQueue;
        final rest = s.peers.where((p) => !p.handRaised).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CallPanelHeader(
              title: t.callParticipantsCount(s.peers.length),
              onClose: () => cubit.togglePanel(CallPanel.participants),
            ),
            if (s.canModerate)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: OutlinedButton.icon(
                  key: const Key('call-mute-all'),
                  icon: const Icon(Icons.mic_off_outlined),
                  label: Text(t.callMuteAll),
                  onPressed: () =>
                      unawaited(cubit.moderate(CallModeration.muteAll)),
                ),
              ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                children: [
                  if (s.canModerate && s.lobby.isNotEmpty) ...[
                    CallLobbySection(lobby: s.lobby),
                    const Divider(height: 1),
                  ],
                  if (hands.isNotEmpty) ...[
                    _SectionLabel(t.callRaisedHands(hands.length)),
                    for (final (i, p) in hands.indexed)
                      _PeerRow(
                        peer: p,
                        queuePosition: i + 1,
                        canModerate: s.canModerate,
                      ),
                    const Divider(height: 1),
                  ],
                  for (final p in rest)
                    _PeerRow(peer: p, canModerate: s.canModerate),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Guests waiting to be let in, with Admit / Deny each and "Admit all"
/// when more than one waits.
class CallLobbySection extends StatelessWidget {
  const CallLobbySection({required this.lobby, super.key});

  final List<CallLobbyRequest> lobby;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final cubit = context.read<CallCubit>();
    return Column(
      key: const Key('call-lobby'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: _SectionLabel(t.callLobbyTitle(lobby.length))),
            if (lobby.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(0, 8, 12, 0),
                child: TextButton(
                  key: const Key('call-lobby-admit-all'),
                  onPressed: () => unawaited(cubit.admitAll()),
                  child: Text(t.callLobbyAdmitAll),
                ),
              ),
          ],
        ),
        for (final r in lobby)
          ListTile(
            key: Key('call-lobby-${r.id}'),
            dense: true,
            leading: CircleAvatar(
              radius: 16,
              backgroundColor: scheme.tertiaryContainer,
              child: Text(
                callInitials(r.name),
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
            title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(t.callRoleGuest),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  key: Key('call-lobby-deny-${r.id}'),
                  onPressed: () =>
                      unawaited(cubit.decideLobby(r.id, admit: false)),
                  child: Text(t.callLobbyDeny),
                ),
                const SizedBox(width: 4),
                FilledButton.tonal(
                  key: Key('call-lobby-admit-${r.id}'),
                  onPressed: () =>
                      unawaited(cubit.decideLobby(r.id, admit: true)),
                  child: Text(t.callLobbyAdmit),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The header shared by the call's side panels.
class CallPanelHeader extends StatelessWidget {
  const CallPanelHeader({
    required this.title,
    required this.onClose,
    super.key,
  });
  final String title;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close),
            tooltip: t.actionClose,
            onPressed: onClose,
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

enum _Action { mute, muteCamera, askUnmute, lowerHand, remove }

class _PeerRow extends StatelessWidget {
  const _PeerRow({
    required this.peer,
    required this.canModerate,
    this.queuePosition,
  });

  final CallPeer peer;
  final bool canModerate;
  final int? queuePosition;

  String _role(AppLocalizations t) => switch (peer.role) {
    CallRole.host => t.meetingHost,
    CallRole.cohost => t.meetingCohost,
    CallRole.admin => t.callRoleAdmin,
    CallRole.guest => t.callRoleGuest,
    CallRole.participant => '',
  };

  Future<void> _act(BuildContext context, _Action action) async {
    final t = AppLocalizations.of(context);
    final cubit = context.read<CallCubit>();
    switch (action) {
      case _Action.mute:
        await cubit.moderate(
          CallModeration.mute,
          identity: peer.identity,
          source: CallTrackSource.microphone,
        );
      case _Action.muteCamera:
        await cubit.moderate(
          CallModeration.mute,
          identity: peer.identity,
          source: CallTrackSource.camera,
        );
      case _Action.askUnmute:
        await cubit.moderate(CallModeration.askUnmute, identity: peer.identity);
      case _Action.lowerHand:
        await cubit.moderate(CallModeration.lowerHand, identity: peer.identity);
      case _Action.remove:
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(t.callRemoveTitle),
            content: Text(t.callRemoveConfirm(peer.displayName)),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(t.actionCancel),
              ),
              FilledButton.tonal(
                key: const Key('call-remove-confirm'),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(t.callRemove),
              ),
            ],
          ),
        );
        if (ok ?? false) {
          await cubit.moderate(CallModeration.remove, identity: peer.identity);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final role = _role(t);
    final name = peer.isLocal
        ? t.callYouSuffix(peer.displayName)
        : peer.displayName;
    final position = queuePosition;
    return ListTile(
      key: Key('call-peer-${peer.identity}'),
      dense: true,
      leading: CircleAvatar(
        radius: 16,
        backgroundColor: scheme.primaryContainer,
        child: Text(
          callInitials(peer.displayName),
          style: TextStyle(fontSize: 12, color: scheme.onPrimaryContainer),
        ),
      ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: role.isEmpty ? null : Text(role),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (position != null)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.back_hand, size: 16, color: scheme.tertiary),
                  const SizedBox(width: 2),
                  Text('$position'),
                ],
              ),
            ),
          if (peer.screenSharing)
            Icon(
              Icons.screen_share_outlined,
              size: 18,
              semanticLabel: t.callSharingScreen,
            ),
          Icon(
            peer.cameraOn
                ? Icons.videocam_outlined
                : Icons.videocam_off_outlined,
            size: 18,
            color: scheme.onSurfaceVariant,
            semanticLabel: peer.cameraOn ? t.callCameraOn : t.callCameraOff,
          ),
          const SizedBox(width: 4),
          Icon(
            peer.micOn ? Icons.mic_none : Icons.mic_off,
            size: 18,
            color: peer.micOn ? scheme.onSurfaceVariant : scheme.error,
            semanticLabel: peer.micOn ? t.callMicOn : t.callMicOff,
          ),
          if (canModerate && !peer.isLocal)
            PopupMenuButton<_Action>(
              key: Key('call-peer-menu-${peer.identity}'),
              tooltip: t.callModerateTooltip,
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (a) => unawaited(_act(context, a)),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _Action.mute,
                  enabled: peer.micOn,
                  child: Text(t.callMuteMic),
                ),
                PopupMenuItem(
                  value: _Action.muteCamera,
                  enabled: peer.cameraOn,
                  child: Text(t.callStopCamera),
                ),
                PopupMenuItem(
                  value: _Action.askUnmute,
                  enabled: !peer.micOn,
                  child: Text(t.callAskUnmute),
                ),
                PopupMenuItem(
                  value: _Action.lowerHand,
                  enabled: peer.handRaised,
                  child: Text(t.callLowerHand),
                ),
                PopupMenuItem(
                  key: const Key('call-peer-remove'),
                  value: _Action.remove,
                  child: Text(t.callRemove),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
