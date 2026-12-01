import 'dart:typed_data';

import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';

/// A video stream the UI can render — opaque here; the media implementation
/// supplies the concrete type and the widget that draws it.
abstract interface class CallVideoHandle {}

/// One person in the room as the media layer sees them right now.
class CallPeer {
  const CallPeer({
    required this.identity,
    required this.name,
    this.userId,
    this.role = CallRole.participant,
    this.isLocal = false,
    this.micOn = false,
    this.cameraOn = false,
    this.screenSharing = false,
    this.speaking = false,
    this.handRaisedAt,
    this.camera,
    this.screen,
  });

  final String identity;
  final String name;

  /// Null for a guest.
  final String? userId;
  final CallRole role;
  final bool isLocal;
  final bool micOn;
  final bool cameraOn;
  final bool screenSharing;

  /// Currently an active speaker.
  final bool speaking;

  /// When the hand went up (UTC); null when it is down.
  final DateTime? handRaisedAt;

  /// The camera stream, when published and received.
  final CallVideoHandle? camera;

  /// The shared screen, when published and received.
  final CallVideoHandle? screen;

  String get displayName => name.trim().isEmpty ? identity : name;

  bool get handRaised => handRaisedAt != null;

  @override
  bool operator ==(Object other) =>
      other is CallPeer &&
      other.identity == identity &&
      other.name == name &&
      other.userId == userId &&
      other.role == role &&
      other.isLocal == isLocal &&
      other.micOn == micOn &&
      other.cameraOn == cameraOn &&
      other.screenSharing == screenSharing &&
      other.speaking == speaking &&
      other.handRaisedAt == handRaisedAt &&
      identical(other.camera, camera) &&
      identical(other.screen, screen);

  @override
  int get hashCode => Object.hash(
    identity,
    name,
    userId,
    role,
    isLocal,
    micOn,
    cameraOn,
    screenSharing,
    speaking,
    handRaisedAt,
    camera,
    screen,
  );
}

/// Kinds of media device.
enum CallDeviceKind { microphone, camera, speaker }

/// A microphone, camera or speaker the platform offers.
class CallDevice {
  const CallDevice({
    required this.id,
    required this.label,
    required this.kind,
  });

  final String id;

  /// May be empty in a browser until the user grants media permission.
  final String label;
  final CallDeviceKind kind;

  @override
  bool operator ==(Object other) =>
      other is CallDevice && other.id == id && other.kind == kind;

  @override
  int get hashCode => Object.hash(id, kind);
}

/// Why the room connection ended.
enum CallEndReason {
  /// This user left (or ended the call for everyone themselves).
  left,

  /// A host removed this user.
  removed,

  /// A host ended the call for everyone.
  ended,

  /// The same account joined the call elsewhere.
  joinedElsewhere,

  /// The connection dropped and could not be restored.
  connectionLost,
}

/// Something that happened in the room.
sealed class CallMediaEvent {
  const CallMediaEvent();
}

/// People, tracks, speaking or attributes changed: re-read
/// [CallMedia.peers].
final class CallPeersChanged extends CallMediaEvent {
  const CallPeersChanged();
}

final class CallReconnecting extends CallMediaEvent {
  const CallReconnecting();
}

final class CallReconnected extends CallMediaEvent {
  const CallReconnected();
}

final class CallDisconnected extends CallMediaEvent {
  const CallDisconnected(this.reason);
  final CallEndReason reason;
}

/// Data published to the room on [topic].
final class CallDataReceived extends CallMediaEvent {
  const CallDataReceived(this.topic, this.data);
  final String? topic;
  final Uint8List data;
}

/// The media server started (true) or stopped (false) recording the room.
final class CallRecordingChanged extends CallMediaEvent {
  const CallRecordingChanged({required this.recording});
  final bool recording;
}

/// The browser blocked (false) or allowed (true) audio playback.
final class CallAudioPlayback extends CallMediaEvent {
  const CallAudioPlayback({required this.playing});
  final bool playing;
}

/// Why a microphone, camera or screen could not be captured.
enum CallMediaErrorKind {
  permissionDenied,
  notFound,
  inUse,
  unsupported,
  other,
}

class CallMediaException implements Exception {
  const CallMediaException(this.kind, [this.cause]);

  /// Classifies a capture error by the names browsers and WebRTC use.
  factory CallMediaException.from(Object error) {
    if (error is CallMediaException) return error;
    final s = error.toString().toLowerCase();
    if (s.contains('notallowed') ||
        s.contains('permission') ||
        s.contains('denied') ||
        s.contains('securityerror')) {
      return CallMediaException(CallMediaErrorKind.permissionDenied, error);
    }
    if (s.contains('notfound') ||
        s.contains('not found') ||
        s.contains('overconstrained')) {
      return CallMediaException(CallMediaErrorKind.notFound, error);
    }
    if (s.contains('notreadable') || s.contains('in use')) {
      return CallMediaException(CallMediaErrorKind.inUse, error);
    }
    if (s.contains('not supported') || s.contains('unsupported')) {
      return CallMediaException(CallMediaErrorKind.unsupported, error);
    }
    return CallMediaException(CallMediaErrorKind.other, error);
  }

  final CallMediaErrorKind kind;
  final Object? cause;

  @override
  String toString() => 'CallMediaException($kind, $cause)';
}

/// Media options picked before joining.
class CallJoinOptions {
  const CallJoinOptions({
    this.micOn = true,
    this.cameraOn = false,
    this.microphoneId,
    this.cameraId,
    this.speakerId,
  });

  final bool micOn;
  final bool cameraOn;
  final String? microphoneId;
  final String? cameraId;
  final String? speakerId;
}

/// The media connection of one call — a seam over the WebRTC client so the
/// call logic can be tested without it. One instance serves one call.
abstract interface class CallMedia {
  Stream<CallMediaEvent> get events;

  /// Everyone in the room, the local participant first.
  List<CallPeer> get peers;

  /// Whether this platform can share its screen.
  bool get canShareScreen;

  /// Whether the speaker (audio output) can be chosen.
  bool get canSelectSpeaker;

  /// Whether the room is being recorded right now (the media server flags
  /// it while a recording runs — known to everyone, guests included).
  bool get recording;

  Future<void> connect(String url, String token);

  /// Leaves the room. Safe to call twice.
  Future<void> disconnect();

  /// These throw a [CallMediaException] when capture fails.
  Future<void> setMicrophoneEnabled(bool enabled, {String? deviceId});
  Future<void> setCameraEnabled(bool enabled, {String? deviceId});
  Future<void> setScreenShareEnabled(bool enabled);

  /// Raises the local hand at [at] (UTC), or lowers it when null.
  Future<void> setHandRaised(DateTime? at);

  Future<List<CallDevice>> listDevices();
  Future<void> selectDevice(CallDevice device);

  /// Starts browser audio after a user gesture when autoplay was blocked.
  Future<void> startAudio();

  /// A local camera preview for the pre-join screen. Throws a
  /// [CallMediaException] when the camera is unavailable.
  Future<CallVideoHandle> startPreview({String? cameraId});
  Future<void> stopPreview();

  /// Releases everything (the room, the preview).
  Future<void> dispose();
}
