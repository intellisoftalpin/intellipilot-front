import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/device_settings_dialog.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_call_bar.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Copies the link to send to others: for moderators the guest link, which
/// lets anyone in; for everyone else the meeting's page, which invited
/// users can join from.
Future<void> _copyLink(
  BuildContext context,
  String meetingId,
  String? guestCode,
) async {
  final t = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  await Clipboard.setData(
    ClipboardData(
      text: guestCode != null
          ? guestJoinLink(guestCode)
          : meetingPageLink(meetingId),
    ),
  );
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        guestCode != null ? t.callGuestLinkCopied : t.callLinkCopied,
      ),
    ),
  );
}

/// The call's control bar: own media, hand, panels, devices, leave — and
/// "end for everyone" for moderators.
class CallControls extends StatelessWidget {
  const CallControls({
    required this.onLeave,
    required this.onEndForAll,
    super.key,
  });

  final VoidCallback onLeave;
  final VoidCallback onEndForAll;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final cubit = context.read<CallCubit>();
    return BlocBuilder<CallCubit, CallViewState>(
      builder: (context, s) {
        final live = s.phase == CallPhase.connected;
        return Material(
          color: scheme.surfaceContainer,
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 8,
                children: [
                  _Toggle(
                    key: const Key('call-mic'),
                    on: s.micOn,
                    onIcon: Icons.mic,
                    offIcon: Icons.mic_off,
                    tooltip: s.micOn ? t.callMicTurnOff : t.callMicTurnOn,
                    busy: s.micBusy,
                    onPressed: live ? () => unawaited(cubit.toggleMic()) : null,
                  ),
                  _Toggle(
                    key: const Key('call-camera'),
                    on: s.cameraOn,
                    onIcon: Icons.videocam,
                    offIcon: Icons.videocam_off,
                    tooltip: s.cameraOn
                        ? t.callCameraTurnOff
                        : t.callCameraTurnOn,
                    busy: s.cameraBusy,
                    onPressed: live
                        ? () => unawaited(cubit.toggleCamera())
                        : null,
                  ),
                  if (cubit.canShareScreen)
                    _Toggle(
                      key: const Key('call-share'),
                      on: s.sharing,
                      highlightOn: true,
                      onIcon: Icons.stop_screen_share,
                      offIcon: Icons.screen_share_outlined,
                      tooltip: s.sharing ? t.callShareStop : t.callShareStart,
                      busy: s.shareBusy,
                      onPressed: live
                          ? () => unawaited(cubit.toggleScreenShare())
                          : null,
                    ),
                  if (s.canModerate && s.recordingAvailable)
                    _Toggle(
                      key: const Key('call-record'),
                      on: s.recordingActive,
                      highlightOn: true,
                      onIcon: Icons.stop_circle_outlined,
                      offIcon: Icons.fiber_manual_record_outlined,
                      tooltip: s.recordingActive
                          ? t.callRecordStop
                          : t.callRecordStart,
                      busy: s.recordingBusy,
                      onPressed: live && !s.recordingStopping
                          ? () => unawaited(cubit.toggleRecording())
                          : null,
                    ),
                  _Toggle(
                    key: const Key('call-hand'),
                    on: s.handRaised,
                    highlightOn: true,
                    onIcon: Icons.back_hand,
                    offIcon: Icons.back_hand_outlined,
                    tooltip: s.handRaised ? t.callHandLower : t.callHandRaise,
                    onPressed: live
                        ? () => unawaited(cubit.toggleHand())
                        : null,
                  ),
                  const SizedBox(width: 8),
                  _PanelButton(
                    key: const Key('call-participants'),
                    icon: Icons.people_outline,
                    tooltip: t.callParticipantsTitle,
                    selected: s.panel == CallPanel.participants,
                    // Raised hands plus guests waiting in the lobby.
                    badge: s.handQueue.isEmpty && s.lobby.isEmpty
                        ? null
                        : '${s.handQueue.length + s.lobby.length}',
                    onPressed: () => cubit.togglePanel(CallPanel.participants),
                  ),
                  _PanelButton(
                    key: const Key('call-chat'),
                    icon: Icons.chat_bubble_outline,
                    tooltip: t.callChatTitle,
                    selected: s.panel == CallPanel.chat,
                    badge: s.unreadChat == 0 ? null : '${s.unreadChat}',
                    onPressed: () => cubit.togglePanel(CallPanel.chat),
                  ),
                  if (cubit.canCopyLink)
                    IconButton(
                      key: const Key('call-copy-link'),
                      icon: const Icon(Icons.link),
                      tooltip: s.guestCode != null
                          ? t.callGuestLinkCopy
                          : t.callLinkCopy,
                      onPressed: () => unawaited(
                        _copyLink(context, cubit.meetingId, s.guestCode),
                      ),
                    ),
                  IconButton(
                    key: const Key('call-devices'),
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: t.callDeviceSettings,
                    onPressed: () => unawaited(
                      showDeviceSettingsDialog(context, cubit),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (s.canModerate)
                    OutlinedButton.icon(
                      key: const Key('call-end-all'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: scheme.error,
                      ),
                      icon: const Icon(Icons.cancel_presentation_outlined),
                      label: Text(t.callEndForAll),
                      onPressed: onEndForAll,
                    ),
                  FilledButton.icon(
                    key: const Key('call-leave'),
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.error,
                      foregroundColor: scheme.onError,
                    ),
                    icon: const Icon(Icons.call_end),
                    label: Text(t.callLeave),
                    onPressed: onLeave,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// A round on/off button. An "off" microphone or camera is shown as a
/// warning; [highlightOn] marks "on" instead (sharing, hand up).
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.on,
    required this.onIcon,
    required this.offIcon,
    required this.tooltip,
    required this.onPressed,
    this.busy = false,
    this.highlightOn = false,
    super.key,
  });

  final bool on;
  final IconData onIcon;
  final IconData offIcon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool busy;
  final bool highlightOn;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final emphasized = highlightOn ? on : !on;
    final bg = highlightOn
        ? (on ? scheme.primary : scheme.surfaceContainerHighest)
        : (on ? scheme.surfaceContainerHighest : scheme.errorContainer);
    final fg = highlightOn
        ? (on ? scheme.onPrimary : scheme.onSurface)
        : (on ? scheme.onSurface : scheme.onErrorContainer);
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        toggled: on,
        child: SizedBox(
          width: 48,
          height: 48,
          child: IconButton(
            style: IconButton.styleFrom(
              backgroundColor: bg,
              foregroundColor: fg,
              side: emphasized
                  ? null
                  : BorderSide(color: scheme.outlineVariant),
            ),
            onPressed: busy ? null : onPressed,
            icon: busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(on ? onIcon : offIcon),
          ),
        ),
      ),
    );
  }
}

class _PanelButton extends StatelessWidget {
  const _PanelButton({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.onPressed,
    this.badge,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final VoidCallback onPressed;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final label = badge;
    final iconWidget = label == null
        ? Icon(icon)
        : Badge(label: Text(label), child: Icon(icon));
    return IconButton(
      isSelected: selected,
      icon: iconWidget,
      tooltip: tooltip,
      onPressed: onPressed,
    );
  }
}
