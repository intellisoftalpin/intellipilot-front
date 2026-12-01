// Underscore-prefixed fields are clearer than `{required this._sound}` in
// the public constructor — silence the lint at file scope.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';
import 'package:intellipilot/features/calls/ring/active_calls.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';

class CallRingState extends Equatable {
  const CallRingState({required this.access, this.ring});

  /// The meeting ringing now, or null.
  final MeetingRing? ring;

  /// Whether background notifications are possible / allowed.
  final NotificationAccess access;

  @override
  List<Object?> get props => [ring?.meetingId, ring?.title, access];
}

/// The text of a ring's system notification.
typedef RingNotificationText =
    ({String title, String body}) Function(
      MeetingRing ring,
    );

/// Rings for meetings starting now: shows the ring (state), loops the
/// sound, notifies when the page is hidden, and stops after [ringFor], on
/// dismiss, on join, or when the meeting's call screen opens. Never rings
/// for a meeting whose call is already open here. Lobby requests for
/// meetings not open here come out of [lobbyRequests].
class CallRingCubit extends Cubit<CallRingState> {
  CallRingCubit({
    required Stream<MeEvent> events,
    required RingSound sound,
    required CallNotifications notifications,
    required this.onOpenCall,
    ActiveCalls? activeCalls,
    this.ringFor = const Duration(seconds: 60),
    this.notificationText,
  }) : _sound = sound,
       _notifications = notifications,
       _active = activeCalls ?? ActiveCalls.instance,
       super(CallRingState(access: notifications.access)) {
    _sub = events.listen(_onEvent);
    _active.addListener(_onActiveChanged);
  }

  final RingSound _sound;
  final CallNotifications _notifications;
  final ActiveCalls _active;

  /// Opens a meeting's call (pre-join) — from a notification click.
  final void Function(MeetingRing ring) onOpenCall;
  final Duration ringFor;
  RingNotificationText? notificationText;

  final _lobby = StreamController<LobbyRequested>.broadcast();
  late final StreamSubscription<MeEvent> _sub;
  Timer? _timeout;

  Stream<LobbyRequested> get lobbyRequests => _lobby.stream;

  void _onEvent(MeEvent e) {
    if (isClosed) return;
    switch (e) {
      case MeetingRing():
        _ring(e);
      case LobbyRequested(:final meetingId):
        if (!_active.isOpen(meetingId) && !_lobby.isClosed) _lobby.add(e);
      case MeetingLiveChanged() || MeEventsGap():
        break;
    }
  }

  void _ring(MeetingRing ring) {
    if (_active.isOpen(ring.meetingId)) return;
    emit(CallRingState(ring: ring, access: _notifications.access));
    unawaited(_sound.play());
    _timeout?.cancel();
    _timeout = Timer(ringFor, dismiss);
    final text = notificationText;
    if (_notifications.pageHidden && text != null) {
      final t = text(ring);
      _notifications.show(
        title: t.title,
        body: t.body,
        tag: 'ring-${ring.meetingId}',
        onClick: () {
          dismiss();
          onOpenCall(ring);
        },
      );
    }
  }

  void _onActiveChanged() {
    final ring = state.ring;
    if (ring != null && _active.isOpen(ring.meetingId)) dismiss();
  }

  /// Stops ringing.
  void dismiss() {
    _timeout?.cancel();
    _timeout = null;
    _sound.stop();
    if (!isClosed && state.ring != null) {
      emit(CallRingState(access: state.access));
    }
  }

  /// Stops ringing and returns the ring to join, if any.
  MeetingRing? join() {
    final ring = state.ring;
    dismiss();
    return ring;
  }

  /// Asks for notification permission (from the user's click).
  Future<void> enableNotifications() async {
    final access = await _notifications.request();
    if (!isClosed) {
      emit(CallRingState(ring: state.ring, access: access));
    }
  }

  @override
  @mustCallSuper
  Future<void> close() async {
    _timeout?.cancel();
    _sound.stop();
    _active.removeListener(_onActiveChanged);
    await _sub.cancel();
    await _lobby.close();
    return super.close();
  }
}
