import 'package:flutter/foundation.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';

/// Tests set this to decide [callsSupportedHere] regardless of platform.
@visibleForTesting
bool? debugCallsSupportedOverride;

/// Calls run on the web and on desktop. The Android and iOS apps get them
/// in a later phase; until then they show meetings without joining.
bool get callsSupportedHere {
  final override = debugCallsSupportedOverride;
  if (override != null) return override;
  if (kIsWeb) return true;
  return switch (defaultTargetPlatform) {
    TargetPlatform.android || TargetPlatform.iOS => false,
    _ => true,
  };
}

/// Why joining (or a call request) failed, in words.
String callFailureMessage(AppLocalizations t, AppFailure failure) {
  switch (failure.problem?.code) {
    case 'calls_disabled':
      return t.callErrDisabled;
    case 'call_server_unavailable':
      return t.callErrServerUnavailable;
    case 'not_in_call':
      return t.callErrNotInCall;
    case 'recording_unavailable':
      return t.callErrRecordingUnavailable;
    case 'recording_running':
      return t.callErrRecordingRunning;
  }
  return switch (failure) {
    ForbiddenFailure() => t.callErrForbidden,
    NotFoundFailure() => t.callErrNotFound,
    NetworkFailure() => t.callErrConnect,
    _ => failure.serverMessage ?? t.errUnknown,
  };
}

/// Why the microphone, camera or screen could not be used.
String callMediaErrorMessage(
  AppLocalizations t,
  CallTrackSource source,
  CallMediaErrorKind kind,
) {
  final device = switch (source) {
    CallTrackSource.microphone => t.callDeviceMicrophone,
    CallTrackSource.camera => t.callDeviceCamera,
    CallTrackSource.screenShare => t.callDeviceScreen,
  };
  return switch (kind) {
    CallMediaErrorKind.permissionDenied => t.callErrPermission(device),
    CallMediaErrorKind.notFound => t.callErrDeviceNotFound(device),
    CallMediaErrorKind.inUse => t.callErrDeviceInUse(device),
    CallMediaErrorKind.unsupported => t.callErrUnsupported(device),
    CallMediaErrorKind.other => t.callErrDeviceFailed(device),
  };
}

/// Initials for an avatar: "Ada Lovelace" → "AL".
String callInitials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty);
  if (parts.isEmpty) return '?';
  String head(String w) => String.fromCharCode(w.runes.first);
  final first = head(parts.first);
  if (parts.length == 1) return first.toUpperCase();
  return (first + head(parts.last)).toUpperCase();
}
