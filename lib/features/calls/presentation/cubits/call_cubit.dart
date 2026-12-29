// Underscore-prefixed fields are clearer than `{required this._repo}` in
// the public constructor — silence the lint at file scope.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/error/app_failure.dart';
import 'package:intellipilot/features/calls/data/dtos/call_dtos.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/domain/call_repository.dart';
import 'package:intellipilot/features/meetings/domain/meetings_repository.dart';

/// Where a call screen is in its life.
enum CallPhase {
  /// Picking devices before joining.
  prejoin,

  /// Asking for a token and connecting.
  joining,
  connected,

  /// The connection dropped; the media client is restoring it.
  reconnecting,

  /// Joining did not work — see [CallViewState.failure].
  failed,

  /// The call is over for this user — see [CallViewState.endReason].
  ended,
}

/// The side panel next to the call.
enum CallPanel { none, chat, participants }

/// A one-off message for the user (shown as a snackbar).
sealed class CallNotice {
  const CallNotice();
}

/// A host turned off this user's microphone or camera.
final class CallMutedByHost extends CallNotice {
  const CallMutedByHost(this.source);
  final CallTrackSource source;
}

/// The microphone, camera or screen could not be captured.
final class CallMediaFailed extends CallNotice {
  const CallMediaFailed(this.source, this.kind);
  final CallTrackSource source;
  final CallMediaErrorKind kind;
}

/// The call started being recorded (or was already, on joining).
final class CallRecordingStarted extends CallNotice {
  const CallRecordingStarted();
}

/// A guest is waiting in the lobby (moderators only).
final class CallLobbyWaiting extends CallNotice {
  const CallLobbyWaiting(this.request);
  final CallLobbyRequest request;
}

/// A server request (moderation, chat) failed.
final class CallActionFailed extends CallNotice {
  const CallActionFailed(this.failure);
  final AppFailure failure;
}

class CallViewState extends Equatable {
  const CallViewState({
    this.phase = CallPhase.prejoin,
    this.title = '',
    this.failure,
    this.endReason,
    this.identity,
    this.canModerate = false,
    this.guestCode,
    this.peers = const [],
    this.lobby = const [],
    this.chat = const [],
    this.unreadChat = 0,
    this.panel = CallPanel.none,
    this.micBusy = false,
    this.cameraBusy = false,
    this.shareBusy = false,
    this.askUnmute = false,
    this.audioBlocked = false,
    this.microphoneId,
    this.cameraId,
    this.speakerId,
    this.recording = false,
    this.recordingAvailable = false,
    this.serverRecording,
    this.recordingBusy = false,
  });

  final CallPhase phase;

  /// The meeting's title, once known.
  final String title;
  final AppFailure? failure;
  final CallEndReason? endReason;

  /// This user's identity in the room.
  final String? identity;
  final bool canModerate;

  /// The code guests join with: only moderators have it.
  final String? guestCode;

  /// Everyone in the room, this user first.
  final List<CallPeer> peers;

  /// Guests waiting to be let in, oldest first. Only moderators see it.
  final List<CallLobbyRequest> lobby;

  /// The chat, oldest first.
  final List<CallChatMessage> chat;

  /// Messages from others that arrived while the chat was closed.
  final int unreadChat;
  final CallPanel panel;
  final bool micBusy;
  final bool cameraBusy;
  final bool shareBusy;

  /// A host asked this user to unmute; waiting for their answer.
  final bool askUnmute;

  /// The browser blocked audio playback until the user interacts.
  final bool audioBlocked;
  final String? microphoneId;
  final String? cameraId;
  final String? speakerId;

  /// The media server records the room right now (everyone knows this).
  final bool recording;

  /// Recording is set up on the instance (known to moderators only).
  final bool recordingAvailable;

  /// The recording as the server tracks it (moderators only); it exists a
  /// moment before the room is flagged and while it is being stopped.
  final CallRecording? serverRecording;

  /// A start or stop request is running.
  final bool recordingBusy;

  /// Recording, or about to: the record button offers "stop".
  bool get recordingActive => recording || serverRecording != null;

  /// The recording is being stopped already.
  bool get recordingStopping =>
      serverRecording?.status == CallRecordingStatus.ending;

  bool get inCall =>
      phase == CallPhase.connected || phase == CallPhase.reconnecting;

  CallPeer? get local {
    for (final p in peers) {
      if (p.isLocal) return p;
    }
    return null;
  }

  bool get micOn => local?.micOn ?? false;
  bool get cameraOn => local?.cameraOn ?? false;
  bool get sharing => local?.screenSharing ?? false;
  bool get handRaised => local?.handRaised ?? false;

  /// The person whose screen takes the stage — the first one sharing.
  CallPeer? get presenter {
    for (final p in peers) {
      if (p.screenSharing && p.screen != null) return p;
    }
    return null;
  }

  /// Raised hands, first raised first.
  List<CallPeer> get handQueue =>
      peers.where((p) => p.handRaised).toList()
        ..sort((a, b) => a.handRaisedAt!.compareTo(b.handRaisedAt!));

  CallViewState copyWith({
    CallPhase? phase,
    String? title,
    AppFailure? failure,
    CallEndReason? endReason,
    String? identity,
    bool? canModerate,
    String? guestCode,
    List<CallPeer>? peers,
    List<CallLobbyRequest>? lobby,
    List<CallChatMessage>? chat,
    int? unreadChat,
    CallPanel? panel,
    bool? micBusy,
    bool? cameraBusy,
    bool? shareBusy,
    bool? askUnmute,
    bool? audioBlocked,
    String? microphoneId,
    String? cameraId,
    String? speakerId,
    bool? recording,
    bool? recordingAvailable,
    CallRecording? serverRecording,
    bool clearServerRecording = false,
    bool? recordingBusy,
  }) => CallViewState(
    phase: phase ?? this.phase,
    title: title ?? this.title,
    failure: failure ?? this.failure,
    endReason: endReason ?? this.endReason,
    identity: identity ?? this.identity,
    canModerate: canModerate ?? this.canModerate,
    guestCode: guestCode ?? this.guestCode,
    peers: peers ?? this.peers,
    lobby: lobby ?? this.lobby,
    chat: chat ?? this.chat,
    unreadChat: unreadChat ?? this.unreadChat,
    panel: panel ?? this.panel,
    micBusy: micBusy ?? this.micBusy,
    cameraBusy: cameraBusy ?? this.cameraBusy,
    shareBusy: shareBusy ?? this.shareBusy,
    askUnmute: askUnmute ?? this.askUnmute,
    audioBlocked: audioBlocked ?? this.audioBlocked,
    microphoneId: microphoneId ?? this.microphoneId,
    cameraId: cameraId ?? this.cameraId,
    speakerId: speakerId ?? this.speakerId,
    recording: recording ?? this.recording,
    recordingAvailable: recordingAvailable ?? this.recordingAvailable,
    serverRecording: clearServerRecording
        ? null
        : serverRecording ?? this.serverRecording,
    recordingBusy: recordingBusy ?? this.recordingBusy,
  );

  @override
  List<Object?> get props => [
    phase,
    title,
    failure,
    endReason,
    identity,
    canModerate,
    guestCode,
    peers,
    lobby,
    chat,
    unreadChat,
    panel,
    micBusy,
    cameraBusy,
    shareBusy,
    askUnmute,
    audioBlocked,
    microphoneId,
    cameraId,
    speakerId,
    recording,
    recordingAvailable,
    serverRecording,
    recordingBusy,
  ];
}

/// One user's side of a meeting call: joining, their own media, the room's
/// people, chat and moderation. Media goes through [CallMedia]; everything
/// that needs rights goes through the server ([CallRepository]).
///
/// A guest has no account: [meetings] is null (there is no meeting to load,
/// [title] comes from the join page) and [calls] is a guest repository that
/// only knows his admission and the chat. Guests never moderate, so the
/// moderator parts (actions, lobby) simply stay unused.
class CallCubit extends Cubit<CallViewState> {
  CallCubit({
    required CallRepository calls,
    required CallMedia media,
    required this.meetingId,
    MeetingsRepository? meetings,
    String title = '',
    DateTime Function()? clock,
    Duration? lobbyPollInterval = const Duration(seconds: 10),
  }) : _calls = calls,
       _meetings = meetings,
       _media = media,
       _clock = clock ?? DateTime.now,
       _lobbyPollInterval = lobbyPollInterval,
       super(CallViewState(title: title));

  final CallRepository _calls;
  final MeetingsRepository? _meetings;
  final CallMedia _media;
  final DateTime Function() _clock;
  final String meetingId;

  /// How often a moderator in the call refetches the lobby, in case a
  /// `pilot.lobby` message was missed. Null: only on messages and when the
  /// participants panel opens.
  final Duration? _lobbyPollInterval;
  Timer? _lobbyTimer;

  /// Lobby requests already announced with a notice.
  final _announcedLobby = <String>{};

  final _notices = StreamController<CallNotice>.broadcast();
  StreamSubscription<CallMediaEvent>? _sub;
  bool _leaving = false;

  /// What the user last asked for. A track that goes off while the user
  /// wants it on, with no request of theirs running, was turned off by a
  /// host.
  bool _wantMic = false;
  bool _wantCamera = false;

  /// One-off messages for snackbars.
  Stream<CallNotice> get notices => _notices.stream;

  /// Signed-in users can copy a link to the meeting; a guest has none to
  /// give (he came in with someone else's).
  bool get canCopyLink => _meetings != null;

  bool get canShareScreen => _media.canShareScreen;
  bool get canSelectSpeaker => _media.canSelectSpeaker;

  void _notify(CallNotice n) {
    if (!_notices.isClosed) _notices.add(n);
  }

  /// Loads the meeting's title and the user's rights (signed-in users).
  Future<void> loadMeeting() async {
    final meetings = _meetings;
    if (meetings == null) return;
    final res = await meetings.get(meetingId);
    if (isClosed) return;
    final m = res.valueOrNull;
    if (m == null) return;
    emit(
      state.copyWith(
        title: m.title,
        canModerate: m.canModerate,
        guestCode: m.guestCode,
      ),
    );
    _syncLobbyWatch();
    unawaited(refreshCallState());
  }

  // ---- pre-join ----

  Future<List<CallDevice>> devices() async {
    try {
      return await _media.listDevices();
    } on Object {
      return const [];
    }
  }

  Future<CallVideoHandle> startPreview({String? cameraId}) =>
      _media.startPreview(cameraId: cameraId);

  Future<void> stopPreview() => _media.stopPreview();

  // ---- joining and leaving ----

  Future<void> join(CallJoinOptions options) async {
    if (state.phase != CallPhase.prejoin && state.phase != CallPhase.failed) {
      return;
    }
    emit(
      state.copyWith(
        phase: CallPhase.joining,
        microphoneId: options.microphoneId,
        cameraId: options.cameraId,
        speakerId: options.speakerId,
      ),
    );
    await _media.stopPreview();
    final res = await _calls.join(meetingId);
    if (isClosed) return;
    final failure = res.failureOrNull;
    if (failure != null) {
      emit(_failed(failure));
      return;
    }
    final info = res.valueOrNull!;
    _sub ??= _media.events.listen(_onMedia);
    try {
      await _media.connect(info.serverUrl, info.token);
    } on Object catch (e) {
      if (!isClosed) emit(_failed(NetworkFailure(cause: e)));
      return;
    }
    if (isClosed) return;
    final wasRecording = state.recording;
    final recording = _media.recording;
    emit(
      state.copyWith(
        phase: CallPhase.connected,
        identity: info.identity,
        canModerate: info.canModerate,
        peers: _media.peers,
        recording: recording,
      ),
    );
    if (recording && !wasRecording) _notify(const CallRecordingStarted());
    unawaited(_loadChat());
    _syncLobbyWatch();
    unawaited(refreshCallState());
    if (options.speakerId case final id?) {
      unawaited(
        _selectQuietly(
          CallDevice(id: id, label: '', kind: CallDeviceKind.speaker),
        ),
      );
    }
    if (options.micOn) {
      await _setMic(true, deviceId: options.microphoneId);
    }
    if (options.cameraOn) {
      await _setCamera(true, deviceId: options.cameraId);
    }
  }

  /// Back to the device choice after a failed join.
  void retry() {
    if (state.phase == CallPhase.failed) {
      emit(state.copyWith(phase: CallPhase.prejoin));
    }
  }

  /// A fresh state for a failed join, keeping the title.
  CallViewState _failed(AppFailure failure) => CallViewState(
    phase: CallPhase.failed,
    title: state.title,
    failure: failure,
    canModerate: state.canModerate,
    microphoneId: state.microphoneId,
    cameraId: state.cameraId,
    speakerId: state.speakerId,
  );

  Future<void> _selectQuietly(CallDevice d) async {
    try {
      await _media.selectDevice(d);
    } on Object {
      // The default output plays; nothing to tell the user.
    }
  }

  /// Leaves the call (it goes on for the others).
  Future<void> leave() async {
    if (state.phase == CallPhase.ended) return;
    _leaving = true;
    _stopLobbyWatch();
    await _media.disconnect();
    if (!isClosed && state.phase != CallPhase.ended) {
      emit(
        state.copyWith(phase: CallPhase.ended, endReason: CallEndReason.left),
      );
    }
  }

  /// Ends the call for everyone (moderators). Returns the failure, if any.
  Future<AppFailure?> endForAll() async {
    final res = await _calls.moderate(
      meetingId,
      const CallModerationRequest(CallModeration.end),
    );
    final failure = res.failureOrNull;
    if (failure != null) return failure;
    await leave();
    return null;
  }

  // ---- own media ----

  Future<void> _setMic(bool on, {String? deviceId}) async {
    emit(state.copyWith(micBusy: true));
    try {
      await _media.setMicrophoneEnabled(on, deviceId: deviceId);
      _wantMic = on;
    } on CallMediaException catch (e) {
      _wantMic = false;
      _notify(CallMediaFailed(CallTrackSource.microphone, e.kind));
    }
    if (!isClosed) emit(state.copyWith(micBusy: false, peers: _media.peers));
  }

  Future<void> _setCamera(bool on, {String? deviceId}) async {
    emit(state.copyWith(cameraBusy: true));
    try {
      await _media.setCameraEnabled(on, deviceId: deviceId);
      _wantCamera = on;
    } on CallMediaException catch (e) {
      _wantCamera = false;
      _notify(CallMediaFailed(CallTrackSource.camera, e.kind));
    }
    if (!isClosed) {
      emit(state.copyWith(cameraBusy: false, peers: _media.peers));
    }
  }

  Future<void> toggleMic() async {
    if (!state.inCall || state.micBusy) return;
    await _setMic(!state.micOn, deviceId: state.microphoneId);
  }

  Future<void> toggleCamera() async {
    if (!state.inCall || state.cameraBusy) return;
    await _setCamera(!state.cameraOn, deviceId: state.cameraId);
  }

  Future<void> toggleScreenShare() async {
    if (!state.inCall || state.shareBusy) return;
    emit(state.copyWith(shareBusy: true));
    try {
      await _media.setScreenShareEnabled(!state.sharing);
    } on CallMediaException catch (e) {
      // Closing the browser's picker is not an error worth a message.
      if (e.kind != CallMediaErrorKind.permissionDenied) {
        _notify(CallMediaFailed(CallTrackSource.screenShare, e.kind));
      }
    }
    if (!isClosed) {
      emit(state.copyWith(shareBusy: false, peers: _media.peers));
    }
  }

  /// Raises the hand at the current time, or lowers it.
  Future<void> toggleHand() async {
    if (!state.inCall) return;
    try {
      await _media.setHandRaised(state.handRaised ? null : _clock().toUtc());
    } on Object {
      // The room is going away; nothing to raise a hand in.
    }
    if (!isClosed) emit(state.copyWith(peers: _media.peers));
  }

  /// Switches microphone, camera or speaker.
  Future<void> selectDevice(CallDevice device) async {
    try {
      await _media.selectDevice(device);
    } on CallMediaException catch (e) {
      _notify(
        CallMediaFailed(
          device.kind == CallDeviceKind.camera
              ? CallTrackSource.camera
              : CallTrackSource.microphone,
          e.kind,
        ),
      );
      return;
    }
    if (isClosed) return;
    emit(
      switch (device.kind) {
        CallDeviceKind.microphone => state.copyWith(microphoneId: device.id),
        CallDeviceKind.camera => state.copyWith(cameraId: device.id),
        CallDeviceKind.speaker => state.copyWith(speakerId: device.id),
      },
    );
  }

  /// Starts audio after a click, when the browser blocked autoplay.
  Future<void> startAudio() async {
    try {
      await _media.startAudio();
    } on Object {
      return;
    }
    if (!isClosed) emit(state.copyWith(audioBlocked: false));
  }

  /// The user's answer to a host's "please unmute".
  Future<void> answerUnmute({required bool unmute}) async {
    emit(state.copyWith(askUnmute: false));
    if (unmute && !state.micOn) await toggleMic();
  }

  // ---- panels and chat ----

  /// Opens [panel], or closes it when it is the open one.
  void togglePanel(CallPanel panel) {
    final next = state.panel == panel ? CallPanel.none : panel;
    emit(
      state.copyWith(
        panel: next,
        unreadChat: next == CallPanel.chat ? 0 : state.unreadChat,
      ),
    );
    if (next == CallPanel.participants) unawaited(refreshLobby());
  }

  Future<void> _loadChat() async {
    final res = await _calls.chat(meetingId);
    if (isClosed) return;
    for (final m in res.valueOrNull ?? const <CallChatMessage>[]) {
      _addChat(m, live: false);
    }
  }

  void _addChat(CallChatMessage m, {required bool live}) {
    if (state.chat.any((x) => x.id == m.id)) return;
    final chat = [...state.chat, m]
      ..sort((a, b) => a.sentAt.compareTo(b.sentAt));
    final fromOther = m.identity != state.identity;
    final unread = live && fromOther && state.panel != CallPanel.chat
        ? state.unreadChat + 1
        : state.unreadChat;
    emit(state.copyWith(chat: chat, unreadChat: unread));
  }

  /// Sends a chat message. Returns the failure, or null when sent (or when
  /// there was nothing to send).
  Future<AppFailure?> sendChat(String text) async {
    final body = text.trim();
    if (body.isEmpty || body.length > kCallChatMaxLength) return null;
    final res = await _calls.sendChat(meetingId, body);
    if (isClosed) return null;
    return res.when(
      ok: (m) {
        _addChat(m, live: false);
        return null;
      },
      err: (f) => f,
    );
  }

  // ---- moderation ----

  /// A moderator action on [identity] (or the whole call). Failures are
  /// also announced as a notice.
  Future<AppFailure?> moderate(
    CallModeration action, {
    String? identity,
    CallTrackSource? source,
  }) async {
    final res = await _calls.moderate(
      meetingId,
      CallModerationRequest(action, identity: identity, source: source),
    );
    final failure = res.failureOrNull;
    if (failure != null) _notify(CallActionFailed(failure));
    return failure;
  }

  // ---- recording (moderators) ----

  /// Rereads whether recording is available and running (moderators; the
  /// call state is not open to others).
  Future<void> refreshCallState() async {
    if (!state.canModerate || !state.inCall) return;
    final res = await _calls.roster(meetingId);
    if (isClosed || !state.inCall) return;
    final roster = res.valueOrNull;
    if (roster == null) return;
    final rec = roster.recording;
    emit(
      state.copyWith(
        recordingAvailable: roster.recordingAvailable,
        serverRecording: rec,
        clearServerRecording: rec == null,
      ),
    );
  }

  /// Starts the recording, or stops the running one. Returns the failure,
  /// if any (also announced as a notice).
  Future<AppFailure?> toggleRecording() async {
    if (!state.inCall || !state.canModerate || state.recordingBusy) {
      return null;
    }
    final start = !state.recordingActive;
    emit(state.copyWith(recordingBusy: true));
    final res = await _calls.setRecording(meetingId, start: start);
    if (isClosed) return null;
    final failure = res.failureOrNull;
    if (failure != null) {
      emit(state.copyWith(recordingBusy: false));
      _notify(CallActionFailed(failure));
      unawaited(refreshCallState());
      return failure;
    }
    final rec = res.valueOrNull;
    emit(
      state.copyWith(
        recordingBusy: false,
        serverRecording: rec,
        clearServerRecording: !start,
      ),
    );
    unawaited(refreshCallState());
    return null;
  }

  // ---- lobby (moderators) ----

  /// Refetches the guests waiting in the lobby; new ones are announced
  /// with a [CallLobbyWaiting] notice. Does nothing for non-moderators.
  Future<void> refreshLobby() async {
    if (!state.canModerate || !state.inCall) return;
    final res = await _calls.lobby(meetingId);
    if (isClosed || !state.inCall) return;
    final list = res.valueOrNull;
    if (list == null) return;
    for (final r in list) {
      if (_announcedLobby.add(r.id)) _notify(CallLobbyWaiting(r));
    }
    emit(state.copyWith(lobby: list));
  }

  /// Admits or rejects the waiting guest [requestId]. Returns the failure,
  /// if any (also announced as a notice). A request that is gone already
  /// just leaves the list.
  Future<AppFailure?> decideLobby(
    String requestId, {
    required bool admit,
  }) async {
    final res = await _calls.decideLobby(meetingId, requestId, admit: admit);
    if (isClosed) return null;
    final failure = res.failureOrNull;
    if (failure == null || failure is NotFoundFailure) {
      emit(
        state.copyWith(
          lobby: state.lobby.where((r) => r.id != requestId).toList(),
        ),
      );
      return null;
    }
    _notify(CallActionFailed(failure));
    return failure;
  }

  /// Admits everyone waiting in the lobby, oldest first.
  Future<void> admitAll() async {
    for (final r in [...state.lobby]) {
      if (isClosed) return;
      await decideLobby(r.id, admit: true);
    }
  }

  /// Starts or stops the periodic lobby refetch to match the user's rights
  /// and phase.
  void _syncLobbyWatch() {
    final every = _lobbyPollInterval;
    if (every == null || !state.canModerate || !state.inCall) {
      _stopLobbyWatch();
      return;
    }
    if (_lobbyTimer != null) return;
    _lobbyTimer = Timer.periodic(every, (_) => unawaited(refreshLobby()));
    unawaited(refreshLobby());
  }

  void _stopLobbyWatch() {
    _lobbyTimer?.cancel();
    _lobbyTimer = null;
  }

  // ---- room events ----

  void _onMedia(CallMediaEvent e) {
    if (isClosed) return;
    switch (e) {
      case CallPeersChanged():
        _sync();
      case CallReconnecting():
        if (state.phase == CallPhase.connected) {
          emit(state.copyWith(phase: CallPhase.reconnecting));
        }
      case CallReconnected():
        if (state.phase == CallPhase.reconnecting) {
          emit(state.copyWith(phase: CallPhase.connected));
        }
      case CallDisconnected(:final reason):
        if (state.phase == CallPhase.ended) return;
        _stopLobbyWatch();
        emit(
          state.copyWith(
            phase: CallPhase.ended,
            endReason: _leaving ? CallEndReason.left : reason,
            askUnmute: false,
            lobby: const [],
          ),
        );
      case CallAudioPlayback(:final playing):
        emit(state.copyWith(audioBlocked: !playing));
      case CallRecordingChanged(:final recording):
        final was = state.recording;
        emit(state.copyWith(recording: recording));
        if (recording && !was) _notify(const CallRecordingStarted());
        unawaited(refreshCallState());
      case CallDataReceived(:final topic, :final data):
        _onData(topic, data);
    }
  }

  void _onData(String? topic, List<int> data) {
    switch (topic) {
      case CallTopics.chat:
        final m = CallChatMessage.tryDecode(data);
        if (m != null) _addChat(m, live: true);
      case CallTopics.askUnmute:
        if (!state.micOn) emit(state.copyWith(askUnmute: true));
      case CallTopics.roles:
        unawaited(loadMeeting());
      case CallTopics.lobby:
        unawaited(refreshLobby());
    }
  }

  void _sync() {
    final peers = _media.peers;
    CallPeer? local;
    for (final p in peers) {
      if (p.isLocal) local = p;
    }
    if (local != null && state.phase == CallPhase.connected) {
      if (_wantMic && !state.micBusy && !local.micOn) {
        _wantMic = false;
        _notify(const CallMutedByHost(CallTrackSource.microphone));
      }
      if (_wantCamera && !state.cameraBusy && !local.cameraOn) {
        _wantCamera = false;
        _notify(const CallMutedByHost(CallTrackSource.camera));
      }
    }
    final askUnmute = state.askUnmute && !(local?.micOn ?? false);
    emit(state.copyWith(peers: peers, askUnmute: askUnmute));
  }

  @override
  Future<void> close() async {
    _leaving = true;
    _stopLobbyWatch();
    await _sub?.cancel();
    await _notices.close();
    try {
      await _media.dispose();
    } on Object {
      // Already torn down.
    }
    return super.close();
  }
}
