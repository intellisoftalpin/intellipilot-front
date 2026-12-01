import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/core/ui/fullscreen.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/call_controls.dart';
import 'package:intellipilot/features/calls/presentation/widgets/chat_panel.dart';
import 'package:intellipilot/features/calls/presentation/widgets/participant_grid.dart';
import 'package:intellipilot/features/calls/presentation/widgets/participants_panel.dart';
import 'package:intellipilot/features/calls/presentation/widgets/prejoin_view.dart';
import 'package:intellipilot/features/calls/presentation/widgets/screen_stage.dart';
import 'package:intellipilot/features/calls/ring/active_calls.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A meeting's call, full screen. [contextProjectId] is the project whose
/// meeting page the user came from; it decides where "back" leads.
class CallPage extends StatelessWidget {
  const CallPage({required this.meetingId, this.contextProjectId, super.key});

  final String meetingId;
  final String? contextProjectId;

  @override
  Widget build(BuildContext context) {
    final pid = contextProjectId;
    final back = pid == null
        ? Routes.globalMeetingFor(meetingId)
        : Routes.meetingFor(pid, meetingId);
    return BlocProvider<CallCubit>(
      create: (_) {
        final c = CallCubit(
          calls: getIt<CallRepository>(),
          meetings: getIt<MeetingsRepository>(),
          media: getIt<CallMedia>(),
          meetingId: meetingId,
        );
        unawaited(c.loadMeeting());
        return c;
      },
      child: ActiveCallMarker(
        meetingId: meetingId,
        child: CallView(onExit: () => context.go(back)),
      ),
    );
  }
}

/// Marks [meetingId]'s call as open in this window while it is shown, so
/// nothing rings for it.
class ActiveCallMarker extends StatefulWidget {
  const ActiveCallMarker({
    required this.meetingId,
    required this.child,
    super.key,
  });

  final String meetingId;
  final Widget child;

  @override
  State<ActiveCallMarker> createState() => _ActiveCallMarkerState();
}

class _ActiveCallMarkerState extends State<ActiveCallMarker> {
  @override
  void initState() {
    super.initState();
    ActiveCalls.instance.opened(widget.meetingId);
  }

  @override
  void dispose() {
    ActiveCalls.instance.closed(widget.meetingId);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The call screen for the [CallCubit] above it. [onExit] leaves the screen
/// (back to the meeting); [exitLabel] names that button ("Back to the
/// meeting" when null — guests have no meeting page to go back to).
class CallView extends StatefulWidget {
  const CallView({required this.onExit, this.exitLabel, super.key});

  final VoidCallback onExit;
  final String? exitLabel;

  @override
  State<CallView> createState() => _CallViewState();
}

class _CallViewState extends State<CallView> {
  StreamSubscription<CallNotice>? _notices;

  @override
  void initState() {
    super.initState();
    _notices = context.read<CallCubit>().notices.listen(_onNotice);
  }

  @override
  void dispose() {
    unawaited(_notices?.cancel());
    unawaited(BrowserFullscreen.exit());
    super.dispose();
  }

  void _onNotice(CallNotice n) {
    if (!mounted) return;
    final t = AppLocalizations.of(context);
    if (n is CallLobbyWaiting) {
      _onLobbyWaiting(t, n.request);
      return;
    }
    final text = switch (n) {
      CallMutedByHost(:final source) =>
        source == CallTrackSource.camera
            ? t.callMutedCameraByHost
            : t.callMutedByHost,
      CallMediaFailed(:final source, :final kind) => callMediaErrorMessage(
        t,
        source,
        kind,
      ),
      CallActionFailed(:final failure) => callFailureMessage(t, failure),
      CallRecordingStarted() => t.callRecordingStarted,
      CallLobbyWaiting() => '',
    };
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  /// "Ann is waiting in the lobby" with a quick "Admit".
  void _onLobbyWaiting(AppLocalizations t, CallLobbyRequest request) {
    final cubit = context.read<CallCubit>();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          key: const Key('call-lobby-snackbar'),
          content: Text(t.callLobbyArrived(request.name)),
          duration: const Duration(seconds: 8),
          // It covers the controls: let it go even though it has an action.
          persist: false,
          action: SnackBarAction(
            label: t.callLobbyAdmit,
            onPressed: () =>
                unawaited(cubit.decideLobby(request.id, admit: true)),
          ),
        ),
      );
  }

  Future<void> _leave() async {
    await context.read<CallCubit>().leave();
  }

  Future<void> _endForAll() async {
    final t = AppLocalizations.of(context);
    final cubit = context.read<CallCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.callEndForAllTitle),
        content: Text(t.callEndForAllConfirm),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.actionCancel),
          ),
          FilledButton(
            key: const Key('call-end-all-confirm'),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.callEndForAll),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    final failure = await cubit.endForAll();
    if (failure != null) {
      messenger.showSnackBar(
        SnackBar(content: Text(callFailureMessage(t, failure))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final exitLabel = widget.exitLabel ?? t.callBackToMeeting;
    return BlocConsumer<CallCubit, CallViewState>(
      listenWhen: (a, b) => a.phase != b.phase,
      listener: (context, s) {
        if (s.phase == CallPhase.ended && s.endReason == CallEndReason.left) {
          widget.onExit();
        }
      },
      buildWhen: (a, b) => a.phase != b.phase,
      builder: (context, s) => Scaffold(
        body: SafeArea(
          child: switch (s.phase) {
            _ when !callsSupportedHere => _Message(
              key: const Key('call-unsupported'),
              icon: Icons.desktop_windows_outlined,
              text: t.callWebOnly,
              actions: [
                FilledButton(
                  onPressed: widget.onExit,
                  child: Text(exitLabel),
                ),
              ],
            ),
            CallPhase.prejoin => PrejoinView(onCancel: widget.onExit),
            CallPhase.joining => _Message(
              key: const Key('call-joining'),
              busy: true,
              text: t.callJoining,
            ),
            CallPhase.failed => _Message(
              key: const Key('call-failed'),
              icon: Icons.error_outline,
              text: s.failure == null
                  ? t.errUnknown
                  : callFailureMessage(t, s.failure!),
              actions: [
                TextButton(
                  onPressed: widget.onExit,
                  child: Text(exitLabel),
                ),
                if (s.failure?.problem?.code != 'calls_disabled')
                  FilledButton(
                    key: const Key('call-retry'),
                    onPressed: context.read<CallCubit>().retry,
                    child: Text(t.actionRetry),
                  ),
              ],
            ),
            CallPhase.ended => _Message(
              key: const Key('call-ended'),
              icon: Icons.call_end,
              text: switch (s.endReason) {
                CallEndReason.removed => t.callEndedRemoved,
                CallEndReason.ended => t.callEndedByHost,
                CallEndReason.joinedElsewhere => t.callEndedElsewhere,
                CallEndReason.connectionLost => t.callEndedConnectionLost,
                CallEndReason.left || null => t.callLeft,
              },
              actions: [
                FilledButton(
                  key: const Key('call-back'),
                  onPressed: widget.onExit,
                  child: Text(exitLabel),
                ),
              ],
            ),
            CallPhase.connected || CallPhase.reconnecting => _Room(
              onLeave: () => unawaited(_leave()),
              onEndForAll: () => unawaited(_endForAll()),
            ),
          },
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    this.icon,
    this.busy = false,
    this.actions = const [],
    super.key,
  });

  final String text;
  final IconData? icon;
  final bool busy;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy)
                const CircularProgressIndicator()
              else if (icon != null)
                Icon(icon, size: 48, color: theme.colorScheme.onSurfaceVariant),
              const SizedBox(height: 16),
              Text(
                text,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(height: 20),
                Wrap(spacing: 8, runSpacing: 8, children: actions),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The call while connected: banners, the grid or stage, side panel and
/// controls.
class _Room extends StatefulWidget {
  const _Room({required this.onLeave, required this.onEndForAll});

  final VoidCallback onLeave;
  final VoidCallback onEndForAll;

  @override
  State<_Room> createState() => _RoomState();
}

class _RoomState extends State<_Room> {
  bool _maximized = false;
  StreamSubscription<bool>? _fullscreen;

  @override
  void initState() {
    super.initState();
    // Escape (or the browser's own control) leaves full screen: follow it.
    _fullscreen = BrowserFullscreen.changes.listen((active) {
      if (!active && mounted && _maximized) setState(() => _maximized = false);
    });
  }

  @override
  void dispose() {
    unawaited(_fullscreen?.cancel());
    super.dispose();
  }

  Future<void> _toggleMaximized() async {
    final next = !_maximized;
    setState(() => _maximized = next);
    if (next) {
      await BrowserFullscreen.enter();
    } else {
      await BrowserFullscreen.exit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CallCubit, CallViewState>(
      builder: (context, s) {
        final presenter = s.presenter;
        final maximized = _maximized && presenter != null;
        final main = presenter == null
            ? ParticipantGrid(peers: s.peers)
            : ScreenStage(
                presenter: presenter,
                peers: s.peers,
                maximized: maximized,
                onToggleMaximized: () => unawaited(_toggleMaximized()),
              );
        if (maximized) return main;
        final panel = switch (s.panel) {
          CallPanel.none => null,
          CallPanel.chat => const ChatPanel(),
          CallPanel.participants => const ParticipantsPanel(),
        };
        return Column(
          children: [
            _TopBar(state: s),
            Expanded(
              child: LayoutBuilder(
                builder: (context, box) {
                  final narrow = box.maxWidth < 760;
                  if (panel != null && narrow) {
                    return Material(
                      color: Theme.of(context).colorScheme.surface,
                      child: panel,
                    );
                  }
                  return Row(
                    children: [
                      Expanded(child: main),
                      if (panel != null) ...[
                        const VerticalDivider(width: 1),
                        SizedBox(width: 340, child: panel),
                      ],
                    ],
                  );
                },
              ),
            ),
            CallControls(
              onLeave: widget.onLeave,
              onEndForAll: widget.onEndForAll,
            ),
          ],
        );
      },
    );
  }
}

/// Title, the recording slot and the banners that need the user: a lost
/// connection, blocked audio, a host's "please unmute".
class _TopBar extends StatelessWidget {
  const _TopBar({required this.state});

  final CallViewState state;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cubit = context.read<CallCubit>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              Icon(Icons.videocam, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  state.title.isEmpty ? t.callTitle : state.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const CallRecordingIndicator(),
            ],
          ),
        ),
        if (state.phase == CallPhase.reconnecting)
          MaterialBanner(
            key: const Key('call-reconnecting'),
            leading: const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            content: Text(t.callReconnecting),
            actions: const [SizedBox.shrink()],
          ),
        if (state.audioBlocked)
          MaterialBanner(
            key: const Key('call-audio-blocked'),
            leading: const Icon(Icons.volume_off_outlined),
            content: Text(t.callAudioBlocked),
            actions: [
              TextButton(
                onPressed: () => unawaited(cubit.startAudio()),
                child: Text(t.callAudioEnable),
              ),
            ],
          ),
        if (state.askUnmute)
          MaterialBanner(
            key: const Key('call-ask-unmute'),
            leading: const Icon(Icons.mic_none),
            content: Text(t.callAskUnmutePrompt),
            actions: [
              TextButton(
                onPressed: () => unawaited(cubit.answerUnmute(unmute: false)),
                child: Text(t.callDismiss),
              ),
              FilledButton(
                key: const Key('call-ask-unmute-accept'),
                onPressed: () => unawaited(cubit.answerUnmute(unmute: true)),
                child: Text(t.callUnmute),
              ),
            ],
          ),
      ],
    );
  }
}

/// A red dot and "Recording" while the room is being recorded — for
/// everyone in the call, guests included.
class CallRecordingIndicator extends StatelessWidget {
  const CallRecordingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final recording = context.select<CallCubit, bool>(
      (c) => c.state.recording,
    );
    if (!recording) return const SizedBox.shrink();
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('call-recording-indicator'),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: scheme.errorContainer,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: scheme.error),
            const SizedBox(width: 6),
            Text(
              t.callRecording,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: scheme.onErrorContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
