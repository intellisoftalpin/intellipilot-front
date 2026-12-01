import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/calls/data/dtos/guest_dtos.dart';
import 'package:intellipilot/features/calls/data/guest_call_repository.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/guest_repository.dart';
import 'package:intellipilot/features/calls/presentation/call_page.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/cubits/guest_join_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/prejoin_view.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// `/join/:code` — the public page a guest opens from the meeting's link:
/// the meeting, his name, devices, the lobby and then the call. Works
/// without an account (and for signed-in users the same way).
class GuestJoinPage extends StatelessWidget {
  const GuestJoinPage({required this.code, super.key});

  final String code;

  @override
  Widget build(BuildContext context) {
    final guests = getIt<GuestRepository>();
    return BlocProvider<GuestJoinCubit>(
      create: (_) {
        final c = GuestJoinCubit(guests: guests, code: code);
        unawaited(c.load());
        return c;
      },
      child: GuestJoinView(guests: guests, media: () => getIt<CallMedia>()),
    );
  }
}

/// The guest page for the [GuestJoinCubit] above it. Each try at the call
/// gets its own `CallCubit` with a fresh [media] connection.
class GuestJoinView extends StatefulWidget {
  const GuestJoinView({required this.guests, required this.media, super.key});

  final GuestRepository guests;
  final CallMedia Function() media;

  @override
  State<GuestJoinView> createState() => _GuestJoinViewState();
}

class _GuestJoinViewState extends State<GuestJoinView> {
  CallCubit? _call;
  GuestCallRepository? _callRepo;

  @override
  void dispose() {
    unawaited(_call?.close());
    super.dispose();
  }

  /// The call cubit for the next try: reused while it has not joined yet,
  /// replaced once it has been used.
  CallCubit _freshCall(String title) {
    final current = _call;
    if (current != null && current.state.phase == CallPhase.prejoin) {
      return current;
    }
    unawaited(current?.close());
    final repo = GuestCallRepository(widget.guests);
    final call = CallCubit(
      calls: repo,
      media: widget.media(),
      meetingId: '',
      title: title,
      lobbyPollInterval: null,
    );
    _callRepo = repo;
    _call = call;
    return call;
  }

  void _onStage(BuildContext context, GuestJoinState s) {
    final t = AppLocalizations.of(context);
    switch (s.stage) {
      case GuestStage.prejoin:
        _freshCall(s.title);
      case GuestStage.admitted:
        final call = _call ?? _freshCall(s.title);
        _callRepo?.admission = s.admission;
        unawaited(call.join(s.options));
      case GuestStage.left:
        unawaited(_call?.close());
        _call = null;
        _callRepo = null;
      case GuestStage.loading ||
          GuestStage.invalidLink ||
          GuestStage.unavailable ||
          GuestStage.loadFailed ||
          GuestStage.name ||
          GuestStage.requesting ||
          GuestStage.waiting ||
          GuestStage.rejected ||
          GuestStage.expired:
        break;
    }
    final failure = s.failure;
    if (failure != null &&
        (s.stage == GuestStage.prejoin || s.stage == GuestStage.name)) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(guestFailureMessage(t, failure))),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final cubit = context.read<GuestJoinCubit>();
    return BlocConsumer<GuestJoinCubit, GuestJoinState>(
      listenWhen: (a, b) => a.stage != b.stage || a.failure != b.failure,
      listener: _onStage,
      buildWhen: (a, b) => a.stage != b.stage,
      builder: (context, s) {
        final call = _call;
        if (s.stage == GuestStage.admitted && call != null) {
          return BlocProvider<CallCubit>.value(
            value: call,
            child: CallView(
              key: ValueKey(call),
              onExit: cubit.leftCall,
              exitLabel: t.actionClose,
            ),
          );
        }
        if (s.stage == GuestStage.prejoin && call != null) {
          return Scaffold(
            body: SafeArea(
              child: BlocProvider<CallCubit>.value(
                value: call,
                child: PrejoinView(
                  key: ValueKey(call),
                  onCancel: cubit.editName,
                  cancelLabel: t.guestChangeName,
                  onJoin: (o) => unawaited(cubit.request(o)),
                ),
              ),
            ),
          );
        }
        return Scaffold(
          body: SafeArea(child: _body(context, t, cubit, s)),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    AppLocalizations t,
    GuestJoinCubit cubit,
    GuestJoinState s,
  ) {
    if (!callsSupportedHere) {
      return GuestMessage(
        key: const Key('guest-unsupported'),
        icon: Icons.desktop_windows_outlined,
        text: t.callWebOnly,
      );
    }
    return switch (s.stage) {
      GuestStage.loading ||
      GuestStage.requesting ||
      GuestStage.prejoin ||
      GuestStage.admitted => GuestMessage(
        key: const Key('guest-busy'),
        busy: true,
        text: s.stage == GuestStage.loading ? '' : t.callJoining,
      ),
      GuestStage.invalidLink => GuestMessage(
        key: const Key('guest-invalid'),
        icon: Icons.link_off,
        text: t.guestLinkInvalid,
      ),
      GuestStage.unavailable => GuestMessage(
        key: const Key('guest-unavailable'),
        icon: Icons.videocam_off_outlined,
        title: s.title,
        text: t.guestCallsUnavailable,
      ),
      GuestStage.loadFailed => GuestMessage(
        key: const Key('guest-load-failed'),
        icon: Icons.error_outline,
        text: t.guestLoadFailed,
        actions: [
          FilledButton(
            key: const Key('guest-reload'),
            onPressed: () => unawaited(cubit.load()),
            child: Text(t.actionRetry),
          ),
        ],
      ),
      GuestStage.name => GuestNameForm(state: s),
      GuestStage.waiting => GuestMessage(
        key: const Key('guest-waiting'),
        busy: true,
        title: s.title,
        text: t.guestLobbyWaiting,
        hint: t.guestLobbyHint,
        actions: [
          OutlinedButton(
            key: const Key('guest-cancel'),
            onPressed: cubit.cancel,
            child: Text(t.actionCancel),
          ),
        ],
      ),
      GuestStage.rejected => GuestMessage(
        key: const Key('guest-rejected'),
        icon: Icons.block,
        title: s.title,
        text: t.guestRejected,
      ),
      GuestStage.expired => GuestMessage(
        key: const Key('guest-expired'),
        icon: Icons.timer_off_outlined,
        title: s.title,
        text: t.guestRequestExpired,
        actions: [
          FilledButton(
            key: const Key('guest-try-again'),
            onPressed: cubit.tryAgain,
            child: Text(t.actionRetry),
          ),
        ],
      ),
      GuestStage.left => GuestMessage(
        key: const Key('guest-left'),
        icon: Icons.call_end,
        title: s.title,
        text: t.callLeft,
        actions: [
          FilledButton.icon(
            key: const Key('guest-rejoin'),
            icon: const Icon(Icons.call),
            onPressed: cubit.tryAgain,
            label: Text(t.guestRejoin),
          ),
        ],
      ),
    };
  }
}

/// Why a guest's join request failed, in words.
String guestFailureMessage(AppLocalizations t, AppFailure failure) {
  if (failure.problem?.code == 'lobby_full') return t.guestLobbyFull;
  return switch (failure) {
    RateLimitedFailure() => t.guestRateLimited,
    ValidationFailure() => t.guestNameInvalid,
    _ => callFailureMessage(t, failure),
  };
}

/// The meeting, when it starts and the guest's name.
class GuestNameForm extends StatefulWidget {
  const GuestNameForm({required this.state, super.key});

  final GuestJoinState state;

  @override
  State<GuestNameForm> createState() => _GuestNameFormState();
}

class _GuestNameFormState extends State<GuestNameForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.state.name);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (!(_form.currentState?.validate() ?? false)) return;
    context.read<GuestJoinCubit>().submitName(_name.text);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final info = widget.state.info;
    final starts = info?.startsAt;
    final locale = Localizations.localeOf(context).toLanguageTag();
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t.guestJoinTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.state.title,
                  key: const Key('guest-meeting-title'),
                  style: theme.textTheme.titleMedium,
                ),
                if (starts != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    t.guestStartsAt(
                      DateFormat.yMMMMEEEEd(
                        locale,
                      ).add_Hm().format(starts.toLocal()),
                    ),
                    key: const Key('guest-meeting-start'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
                const SizedBox(height: 20),
                TextFormField(
                  key: const Key('guest-name'),
                  controller: _name,
                  autofocus: true,
                  maxLength: kGuestNameMaxLength,
                  textInputAction: TextInputAction.go,
                  decoration: InputDecoration(
                    labelText: t.guestNameLabel,
                    helperText: t.guestNameHelper,
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) => cleanGuestName(v ?? '') == null
                      ? t.guestNameInvalid
                      : null,
                  onFieldSubmitted: (_) => _submit(),
                ),
                const SizedBox(height: 8),
                Text(
                  t.guestJoinAsGuest,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 20),
                Align(
                  alignment: Alignment.centerRight,
                  child: FilledButton(
                    key: const Key('guest-continue'),
                    onPressed: _submit,
                    child: Text(t.actionContinue),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A centered message on the guest page, with an optional meeting title
/// above it and buttons below.
class GuestMessage extends StatelessWidget {
  const GuestMessage({
    required this.text,
    this.title = '',
    this.hint,
    this.icon,
    this.busy = false,
    this.actions = const [],
    super.key,
  });

  final String text;
  final String title;
  final String? hint;
  final IconData? icon;
  final bool busy;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hint = this.hint;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title.isNotEmpty) ...[
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (busy)
                const CircularProgressIndicator()
              else if (icon != null)
                Icon(icon, size: 48, color: scheme.onSurfaceVariant),
              if (text.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  text,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ],
              if (hint != null) ...[
                const SizedBox(height: 8),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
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
