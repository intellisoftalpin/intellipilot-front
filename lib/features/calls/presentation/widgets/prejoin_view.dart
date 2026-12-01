import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/features/calls/presentation/widgets/call_video_view.dart';
import 'package:intellipilot/features/calls/presentation/widgets/device_settings_dialog.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Before joining: pick microphone and camera, switch them on or off, see
/// the camera, then join.
class PrejoinView extends StatefulWidget {
  const PrejoinView({
    required this.onCancel,
    this.onJoin,
    this.cancelLabel,
    super.key,
  });

  final VoidCallback onCancel;

  /// Replaces joining the [CallCubit] directly — a guest first asks to be
  /// let in. The preview stops when the view goes away.
  final void Function(CallJoinOptions options)? onJoin;

  /// Label of the cancel button; "Cancel" when null.
  final String? cancelLabel;

  @override
  State<PrejoinView> createState() => _PrejoinViewState();
}

class _PrejoinViewState extends State<PrejoinView> {
  late final CallCubit _cubit = context.read<CallCubit>();
  List<CallDevice> _devices = const [];
  bool _micOn = true;
  bool _cameraOn = false;
  String? _micId;
  String? _cameraId;
  String? _speakerId;
  CallVideoHandle? _preview;
  bool _previewBusy = false;
  CallMediaErrorKind? _cameraError;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadDevices());
  }

  @override
  void dispose() {
    if (!_joining) unawaited(_cubit.stopPreview());
    super.dispose();
  }

  Future<void> _loadDevices() async {
    final devices = await _cubit.devices();
    if (!mounted) return;
    setState(() => _devices = devices);
  }

  Future<void> _startPreview() async {
    setState(() {
      _previewBusy = true;
      _cameraError = null;
    });
    try {
      final handle = await _cubit.startPreview(cameraId: _cameraId);
      if (!mounted) return;
      setState(() => _preview = handle);
      // Labels become readable once the browser has granted the camera.
      await _loadDevices();
    } on CallMediaException catch (e) {
      if (!mounted) return;
      setState(() {
        _cameraError = e.kind;
        _cameraOn = false;
      });
    } finally {
      if (mounted) setState(() => _previewBusy = false);
    }
  }

  Future<void> _stopPreview() async {
    setState(() => _preview = null);
    await _cubit.stopPreview();
  }

  Future<void> _setCamera(bool on) async {
    setState(() => _cameraOn = on);
    if (on) {
      await _startPreview();
    } else {
      await _stopPreview();
    }
  }

  void _join() {
    final options = CallJoinOptions(
      micOn: _micOn,
      cameraOn: _cameraOn,
      microphoneId: _micId,
      cameraId: _cameraId,
      speakerId: _speakerId,
    );
    final onJoin = widget.onJoin;
    if (onJoin != null) {
      onJoin(options);
      return;
    }
    _joining = true;
    unawaited(_cubit.join(options));
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final preview = _preview;
    final error = _cameraError;
    final title = context.select<CallCubit, String>((c) => c.state.title);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                t.callPrejoinTitle,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (title.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  title,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 16),
              AspectRatio(
                aspectRatio: 16 / 9,
                child: Container(
                  key: const Key('call-prejoin-preview'),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _previewBusy
                      ? const Center(child: CircularProgressIndicator())
                      : preview != null && _cameraOn
                      ? CallVideoView(preview)
                      : Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.videocam_off_outlined,
                                  size: 40,
                                  color: scheme.onSurfaceVariant,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  error == null
                                      ? t.callCameraOff
                                      : callMediaErrorMessage(
                                          t,
                                          CallTrackSource.camera,
                                          error,
                                        ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: error == null
                                        ? scheme.onSurfaceVariant
                                        : scheme.error,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  FilterChip(
                    key: const Key('call-prejoin-mic'),
                    avatar: Icon(_micOn ? Icons.mic : Icons.mic_off),
                    label: Text(_micOn ? t.callMicOn : t.callMicOff),
                    selected: _micOn,
                    showCheckmark: false,
                    onSelected: (v) => setState(() => _micOn = v),
                  ),
                  FilterChip(
                    key: const Key('call-prejoin-camera'),
                    avatar: Icon(
                      _cameraOn ? Icons.videocam : Icons.videocam_off,
                    ),
                    label: Text(_cameraOn ? t.callCameraOn : t.callCameraOff),
                    selected: _cameraOn,
                    showCheckmark: false,
                    onSelected: _previewBusy
                        ? null
                        : (v) => unawaited(_setCamera(v)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              CallDevicePicker(
                kind: CallDeviceKind.microphone,
                devices: _devices,
                selected: _micId,
                onSelected: (d) => setState(() => _micId = d.id),
              ),
              const SizedBox(height: 12),
              CallDevicePicker(
                kind: CallDeviceKind.camera,
                devices: _devices,
                selected: _cameraId,
                onSelected: (d) {
                  setState(() => _cameraId = d.id);
                  if (_cameraOn) unawaited(_startPreview());
                },
              ),
              if (_cubit.canSelectSpeaker) ...[
                const SizedBox(height: 12),
                CallDevicePicker(
                  kind: CallDeviceKind.speaker,
                  devices: _devices,
                  selected: _speakerId,
                  onSelected: (d) => setState(() => _speakerId = d.id),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                t.callPrejoinPermissionHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 20),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    key: const Key('call-prejoin-cancel'),
                    onPressed: widget.onCancel,
                    child: Text(widget.cancelLabel ?? t.actionCancel),
                  ),
                  FilledButton.icon(
                    key: const Key('call-prejoin-join'),
                    icon: const Icon(Icons.call),
                    label: Text(t.callJoinNow),
                    onPressed: _join,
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
