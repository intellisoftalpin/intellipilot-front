import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/admin/data/dtos/call_settings_dtos.dart';
import 'package:intellipilot/features/admin/domain/admin_repository.dart';
import 'package:intellipilot/features/admin/presentation/cubits/admin_calls_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Admin → Calls: the LiveKit media server meetings call through.
class AdminCallsPage extends StatelessWidget {
  const AdminCallsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider<AdminCallsCubit>(
      create: (_) {
        final c = AdminCallsCubit(getIt<AdminRepository>());
        unawaited(c.load());
        return c;
      },
      child: const AdminCallsView(),
    );
  }
}

class AdminCallsView extends StatelessWidget {
  const AdminCallsView({super.key});

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(t.adminCallsTitle)),
      body: BlocBuilder<AdminCallsCubit, AdminCallsState>(
        builder: (context, state) => switch (state) {
          AdminCallsLoading() => const Center(
            child: CircularProgressIndicator(),
          ),
          AdminCallsFailed(:final failure) => Center(
            child: Text(t.adminCallsLoadFailed(failure.debugLabel)),
          ),
          AdminCallsLoaded(:final settings, :final saving) => _CallsForm(
            key: ValueKey(settings.updatedAt),
            settings: settings,
            saving: saving,
          ),
        },
      ),
    );
  }
}

class _CallsForm extends StatefulWidget {
  const _CallsForm({required this.settings, required this.saving, super.key});
  final CallSettings settings;
  final bool saving;

  @override
  State<_CallsForm> createState() => _CallsFormState();
}

class _CallsFormState extends State<_CallsForm> {
  late bool _enabled;
  late bool _recording;
  late final TextEditingController _serverUrl;
  late final TextEditingController _apiUrl;
  late final TextEditingController _apiKey;
  late final TextEditingController _apiSecret;
  bool _testing = false;

  @override
  void initState() {
    super.initState();
    final s = widget.settings;
    _enabled = s.enabled;
    _recording = s.recordingEnabled;
    _serverUrl = TextEditingController(text: s.serverUrl);
    _apiUrl = TextEditingController(text: s.apiUrl);
    _apiKey = TextEditingController(text: s.apiKey);
    _apiSecret = TextEditingController();
  }

  @override
  void dispose() {
    for (final c in [_serverUrl, _apiUrl, _apiKey, _apiSecret]) {
      c.dispose();
    }
    super.dispose();
  }

  UpdateCallSettingsRequest _build() => UpdateCallSettingsRequest(
    enabled: _enabled,
    serverUrl: _serverUrl.text.trim(),
    apiUrl: _apiUrl.text.trim(),
    apiKey: _apiKey.text.trim(),
    apiSecret: _apiSecret.text.isEmpty ? null : _apiSecret.text,
    recordingEnabled: _recording,
  );

  Future<void> _save() async {
    final t = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final failure = await context.read<AdminCallsCubit>().save(_build());
    if (!mounted) return;
    final message = switch (failure) {
      null => t.adminCallsSaved,
      ValidationFailure(:final problem) => t.adminCallsInvalid(
        problem?.detail ?? problem?.title ?? '',
      ),
      _ => t.adminCallsSaveFailed,
    };
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _test() async {
    setState(() => _testing = true);
    final result = await context.read<AdminCallsCubit>().test(_build());
    if (!mounted) return;
    setState(() => _testing = false);
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        final t = AppLocalizations.of(ctx);
        final ok = result?.ok ?? false;
        return AlertDialog(
          key: const Key('admin-calls-test-result'),
          title: Text(ok ? t.adminCallsTestOk : t.adminCallsTestFailed),
          content: Text(
            result == null
                ? t.adminCallsRequestFailed
                : ok
                ? t.adminCallsTestOkBody
                : (result.error ?? t.adminCallsTestFailed),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(t.actionClose),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final s = widget.settings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(t.adminCallsIntro, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 8),
        SwitchListTile(
          key: const Key('admin-calls-enabled'),
          title: Text(t.adminCallsEnable),
          subtitle: Text(
            s.usable ? t.adminCallsStatusUsable : t.adminCallsStatusNotUsable,
          ),
          value: _enabled,
          onChanged: (v) => setState(() => _enabled = v),
        ),
        const Divider(),
        _field(
          _serverUrl,
          t.adminCallsServerUrl,
          key: const Key('admin-calls-server-url'),
          hint: 'wss://livekit.example.com',
          helper: t.adminCallsServerUrlHelp,
        ),
        _field(
          _apiUrl,
          t.adminCallsApiUrl,
          key: const Key('admin-calls-api-url'),
          hint: 'http://livekit:7880',
          helper: t.adminCallsApiUrlHelp,
        ),
        _field(
          _apiKey,
          t.adminCallsApiKey,
          key: const Key('admin-calls-api-key'),
        ),
        _field(
          _apiSecret,
          t.adminCallsApiSecret,
          key: const Key('admin-calls-api-secret'),
          obscure: true,
          hint: s.apiSecretSet
              ? t.adminCallsApiSecretStored
              : t.adminCallsApiSecretNotSet,
          suffix: s.apiSecretSet
              ? Tooltip(
                  message: t.adminCallsApiSecretStored,
                  child: Icon(
                    Icons.check_circle,
                    key: const Key('admin-calls-secret-set'),
                    color: theme.colorScheme.primary,
                  ),
                )
              : null,
        ),
        const Divider(),
        SwitchListTile(
          key: const Key('admin-calls-recording'),
          title: Text(t.adminCallsRecording),
          subtitle: Text(t.adminCallsRecordingHelp),
          value: _recording,
          onChanged: (v) => setState(() => _recording = v),
        ),
        if (!s.recordingFolderConfigured)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Row(
              key: const Key('admin-calls-recording-no-folder'),
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 20,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    t.adminCallsRecordingNoFolder,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Row(
          children: [
            OutlinedButton.icon(
              key: const Key('admin-calls-test'),
              onPressed: _testing ? null : () => unawaited(_test()),
              icon: _testing
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.network_check),
              label: Text(t.adminCallsTest),
            ),
            const Spacer(),
            FilledButton(
              key: const Key('admin-calls-save'),
              onPressed: widget.saving ? null : () => unawaited(_save()),
              child: widget.saving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(t.actionSave),
            ),
          ],
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController c,
    String label, {
    Key? key,
    String? hint,
    String? helper,
    bool obscure = false,
    Widget? suffix,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: TextField(
      key: key,
      controller: c,
      obscureText: obscure,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        helperText: helper,
        helperMaxLines: 3,
        suffixIcon: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    ),
  );
}
