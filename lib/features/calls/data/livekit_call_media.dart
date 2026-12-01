import 'dart:async';
import 'dart:typed_data';

import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

/// A LiveKit video track as a [CallVideoHandle].
class LiveKitVideoHandle implements CallVideoHandle {
  LiveKitVideoHandle(this.track, {this.mirror = false});
  final lk.VideoTrack track;

  /// The local camera is shown mirrored, like a mirror.
  final bool mirror;
}

/// [CallMedia] over a LiveKit [lk.Room].
class LiveKitCallMedia implements CallMedia {
  LiveKitCallMedia();

  final _events = StreamController<CallMediaEvent>.broadcast();
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  lk.LocalVideoTrack? _preview;
  bool _leaving = false;

  /// Handles are cached per track so the UI keeps the same renderer while
  /// nothing about a stream changes.
  final _handles = Expando<LiveKitVideoHandle>();

  LiveKitVideoHandle? _handle(lk.VideoTrack? track, {bool mirror = false}) {
    if (track == null) return null;
    return _handles[track] ??= LiveKitVideoHandle(track, mirror: mirror);
  }

  @override
  Stream<CallMediaEvent> get events => _events.stream;

  @override
  bool get canShareScreen => !lk.lkPlatformIsWebMobile();

  @override
  bool get canSelectSpeaker => !lk.lkPlatformIsMobile();

  @override
  bool get recording => _room?.isRecording ?? false;

  void _emit(CallMediaEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  @override
  List<CallPeer> get peers {
    final room = _room;
    if (room == null) return const [];
    final local = room.localParticipant;
    return [
      if (local != null) _peer(local, isLocal: true),
      for (final p in room.remoteParticipants.values) _peer(p),
    ];
  }

  CallPeer _peer(
    lk.Participant<lk.TrackPublication> p, {
    bool isLocal = false,
  }) {
    final meta = CallParticipantMeta.parse(p.metadata);
    final camPub = p.getTrackPublicationBySource(lk.TrackSource.camera);
    final screenPub = p.getTrackPublicationBySource(
      lk.TrackSource.screenShareVideo,
    );
    final camTrack = camPub == null || camPub.muted ? null : camPub.track;
    final screenTrack = screenPub == null || screenPub.muted
        ? null
        : screenPub.track;
    final hand = p.attributes[kHandAttribute];
    return CallPeer(
      identity: p.identity,
      name: p.name,
      userId: meta.userId,
      role: meta.role,
      isLocal: isLocal,
      micOn: p.isMicrophoneEnabled(),
      cameraOn: p.isCameraEnabled(),
      screenSharing: p.isScreenShareEnabled(),
      speaking: p.isSpeaking,
      handRaisedAt: hand == null || hand.isEmpty
          ? null
          : DateTime.tryParse(hand)?.toUtc(),
      camera: _handle(
        camTrack is lk.VideoTrack ? camTrack : null,
        mirror: isLocal,
      ),
      screen: _handle(screenTrack is lk.VideoTrack ? screenTrack : null),
    );
  }

  static CallEndReason _reason(lk.DisconnectReason? r) => switch (r) {
    lk.DisconnectReason.clientInitiated => CallEndReason.left,
    lk.DisconnectReason.participantRemoved => CallEndReason.removed,
    lk.DisconnectReason.roomDeleted => CallEndReason.ended,
    lk.DisconnectReason.duplicateIdentity => CallEndReason.joinedElsewhere,
    _ => CallEndReason.connectionLost,
  };

  void _onRoomEvent(lk.RoomEvent e) {
    switch (e) {
      case lk.RoomReconnectingEvent():
        _emit(const CallReconnecting());
      case lk.RoomReconnectedEvent():
        _emit(const CallReconnected());
        _emit(const CallPeersChanged());
      case lk.RoomDisconnectedEvent(:final reason):
        _emit(
          CallDisconnected(_leaving ? CallEndReason.left : _reason(reason)),
        );
      case lk.DataReceivedEvent(:final topic, :final data):
        _emit(CallDataReceived(topic, Uint8List.fromList(data)));
      case lk.AudioPlaybackStatusChanged(:final isPlaying):
        _emit(CallAudioPlayback(playing: isPlaying));
      case lk.RoomRecordingStatusChanged(:final activeRecording):
        _emit(CallRecordingChanged(recording: activeRecording));
      default:
        // Joins, leaves, tracks, mutes, speakers, attributes, names.
        _emit(const CallPeersChanged());
    }
  }

  @override
  Future<void> connect(String url, String token) async {
    // A retry after a failed attempt starts from a fresh room.
    await _listener?.dispose();
    await _room?.dispose();
    _leaving = false;
    final room = lk.Room(
      roomOptions: const lk.RoomOptions(adaptiveStream: true, dynacast: true),
    );
    _room = room;
    _listener = room.createListener()..listen(_onRoomEvent);
    await room.connect(url, token);
    _emit(const CallPeersChanged());
    if (!room.canPlaybackAudio) {
      _emit(const CallAudioPlayback(playing: false));
    }
    if (room.isRecording) _emit(const CallRecordingChanged(recording: true));
  }

  @override
  Future<void> disconnect() async {
    final room = _room;
    if (room == null || _leaving) return;
    _leaving = true;
    await room.disconnect();
  }

  lk.LocalParticipant get _local {
    final local = _room?.localParticipant;
    if (local == null) throw StateError('not connected');
    return local;
  }

  Future<void> _capture(Future<void> Function() op) async {
    try {
      await op();
    } on Object catch (e) {
      throw CallMediaException.from(e);
    } finally {
      _emit(const CallPeersChanged());
    }
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled, {String? deviceId}) =>
      _capture(
        () => _local.setMicrophoneEnabled(
          enabled,
          audioCaptureOptions: deviceId == null
              ? null
              : lk.AudioCaptureOptions(deviceId: deviceId),
        ),
      );

  @override
  Future<void> setCameraEnabled(bool enabled, {String? deviceId}) => _capture(
    () => _local.setCameraEnabled(
      enabled,
      cameraCaptureOptions: deviceId == null
          ? null
          : lk.CameraCaptureOptions(deviceId: deviceId),
    ),
  );

  @override
  Future<void> setScreenShareEnabled(bool enabled) =>
      _capture(() => _local.setScreenShareEnabled(enabled));

  @override
  Future<void> setHandRaised(DateTime? at) async {
    await _local.setAttributes({
      kHandAttribute: at == null ? '' : at.toUtc().toIso8601String(),
    });
    _emit(const CallPeersChanged());
  }

  static CallDeviceKind? _kind(String kind) => switch (kind) {
    'audioinput' => CallDeviceKind.microphone,
    'videoinput' => CallDeviceKind.camera,
    'audiooutput' => CallDeviceKind.speaker,
    _ => null,
  };

  @override
  Future<List<CallDevice>> listDevices() async {
    final devices = await lk.Hardware.instance.enumerateDevices();
    return [
      for (final d in devices)
        if (_kind(d.kind) case final kind? when d.deviceId.isNotEmpty)
          CallDevice(id: d.deviceId, label: d.label, kind: kind),
    ];
  }

  @override
  Future<void> selectDevice(CallDevice device) async {
    final wire = switch (device.kind) {
      CallDeviceKind.microphone => 'audioinput',
      CallDeviceKind.camera => 'videoinput',
      CallDeviceKind.speaker => 'audiooutput',
    };
    final d = lk.MediaDevice(device.id, device.label, wire, null);
    final room = _room;
    if (room == null) return;
    await _capture(() async {
      switch (device.kind) {
        case CallDeviceKind.microphone:
          await room.setAudioInputDevice(d);
        case CallDeviceKind.camera:
          await room.setVideoInputDevice(d);
        case CallDeviceKind.speaker:
          await room.setAudioOutputDevice(d);
      }
    });
  }

  @override
  Future<void> startAudio() async => _room?.startAudio();

  @override
  Future<CallVideoHandle> startPreview({String? cameraId}) async {
    await stopPreview();
    try {
      final track = await lk.LocalVideoTrack.createCameraTrack(
        lk.CameraCaptureOptions(deviceId: cameraId),
      );
      _preview = track;
      return LiveKitVideoHandle(track, mirror: true);
    } on Object catch (e) {
      throw CallMediaException.from(e);
    }
  }

  @override
  Future<void> stopPreview() async {
    final track = _preview;
    _preview = null;
    if (track == null) return;
    await track.stop();
    await track.dispose();
  }

  @override
  Future<void> dispose() async {
    await stopPreview();
    await disconnect();
    await _listener?.dispose();
    await _room?.dispose();
    _room = null;
    await _events.close();
  }
}
