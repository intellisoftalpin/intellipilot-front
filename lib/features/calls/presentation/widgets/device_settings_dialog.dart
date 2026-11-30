import 'dart:async';

import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/cubits/call_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A readable name for [device] — browsers hide labels until media
/// permission is granted, so number those instead.
String callDeviceLabel(AppLocalizations t, CallDevice device, int index) {
  if (device.label.trim().isNotEmpty) return device.label;
  return switch (device.kind) {
    CallDeviceKind.microphone => t.callDeviceMicrophoneN(index + 1),
    CallDeviceKind.camera => t.callDeviceCameraN(index + 1),
    CallDeviceKind.speaker => t.callDeviceSpeakerN(index + 1),
  };
}

/// A dropdown of the devices of one kind. [selected] null means the
/// system default.
class CallDevicePicker extends StatelessWidget {
  const CallDevicePicker({
    required this.kind,
    required this.devices,
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final CallDeviceKind kind;
  final List<CallDevice> devices;
  final String? selected;
  final ValueChanged<CallDevice> onSelected;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final ofKind = devices.where((d) => d.kind == kind).toList();
    final (label, icon) = switch (kind) {
      CallDeviceKind.microphone => (t.callDeviceMicrophone, Icons.mic_none),
      CallDeviceKind.camera => (t.callDeviceCamera, Icons.videocam_outlined),
      CallDeviceKind.speaker => (t.callDeviceSpeaker, Icons.volume_up_outlined),
    };
    final current = ofKind.any((d) => d.id == selected) ? selected : null;
    return DropdownMenu<String>(
      key: Key('call-device-${kind.name}'),
      initialSelection: current ?? (ofKind.isEmpty ? null : ofKind.first.id),
      label: Text(label),
      leadingIcon: Icon(icon),
      expandedInsets: EdgeInsets.zero,
      enabled: ofKind.isNotEmpty,
      helperText: ofKind.isEmpty ? t.callDeviceNone : null,
      dropdownMenuEntries: [
        for (final (i, d) in ofKind.indexed)
          DropdownMenuEntry<String>(
            value: d.id,
            label: callDeviceLabel(t, d, i),
          ),
      ],
      onSelected: (id) {
        for (final d in ofKind) {
          if (d.id == id) onSelected(d);
        }
      },
    );
  }
}

/// Microphone, camera and speaker selection during a call.
Future<void> showDeviceSettingsDialog(BuildContext context, CallCubit cubit) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DeviceSettingsDialog(cubit: cubit),
    );

class _DeviceSettingsDialog extends StatefulWidget {
  const _DeviceSettingsDialog({required this.cubit});
  final CallCubit cubit;

  @override
  State<_DeviceSettingsDialog> createState() => _DeviceSettingsDialogState();
}

class _DeviceSettingsDialogState extends State<_DeviceSettingsDialog> {
  List<CallDevice>? _devices;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final devices = await widget.cubit.devices();
    if (mounted) setState(() => _devices = devices);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final devices = _devices;
    final s = widget.cubit.state;
    return AlertDialog(
      title: Text(t.callDeviceSettings),
      content: SizedBox(
        width: 420,
        child: devices == null
            ? const Center(
                heightFactor: 2,
                child: CircularProgressIndicator(),
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CallDevicePicker(
                    kind: CallDeviceKind.microphone,
                    devices: devices,
                    selected: s.microphoneId,
                    onSelected: (d) => unawaited(widget.cubit.selectDevice(d)),
                  ),
                  const SizedBox(height: 16),
                  CallDevicePicker(
                    kind: CallDeviceKind.camera,
                    devices: devices,
                    selected: s.cameraId,
                    onSelected: (d) => unawaited(widget.cubit.selectDevice(d)),
                  ),
                  if (widget.cubit.canSelectSpeaker) ...[
                    const SizedBox(height: 16),
                    CallDevicePicker(
                      kind: CallDeviceKind.speaker,
                      devices: devices,
                      selected: s.speakerId,
                      onSelected: (d) =>
                          unawaited(widget.cubit.selectDevice(d)),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.actionClose),
        ),
      ],
    );
  }
}
