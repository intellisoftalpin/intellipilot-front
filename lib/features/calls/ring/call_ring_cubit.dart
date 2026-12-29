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

/// What the banner needs to know about a meeting beyond its id.
class MeetingBrief extends Equatable {
  const MeetingBrief({
    required this.title,
    this.projectId,
    this.startsAt,
    this.liveSince,
    this.description = '',
    this.canJoin = true,
  });

  final String title;
  final String? projectId;
  final DateTime? startsAt;

  /// When the call started; null when nobody is in it.
  final DateTime? liveSince;
  final String description;

  /// Whether the signed-in user may join the call.
  final bool canJoin;

  bool get isLive => liveSince != null;

  @override
  List<Object?> get props => [
    title,
    projectId,
    startsAt,
    liveSince,
    description,
    canJoin,
  ];
}

/// Loads one meeting for its banner; null when it cannot be read.
typedef MeetingBriefLoader = Future<MeetingBrief?> Function(String meetingId);

/// The meetings the user is invited to whose call is live right now.
typedef LiveMeetingsLoader = Future<Map<String, MeetingBrief>> Function();

/// A meeting the user is invited to that starts now ([ringing]) or whose
/// call is running ([live]).
class LiveBanner extends Equatable {
  const LiveBanner({
    required this.meetingId,
    required this.title,
    this.projectId,
    this.startsAt,
    this.liveSince,
    this.description = '',
    this.ringing = false,
    this.live = false,
  });

  final String meetingId;
  final String? projectId;
  final String title;
  final DateTime? startsAt;
  final DateTime? liveSince;
  final String description;

  /// The start time was just reached: the sound plays.
  final bool ringing;

  /// The call is running.
  final bool live;

  LiveBanner copyWith({
    String? title,
    String? projectId,
    DateTime? startsAt,
    DateTime? liveSince,
    String? description,
    bool? ringing,
    bool? live,
  }) => LiveBanner(
    meetingId: meetingId,
    title: title ?? this.title,
    projectId: projectId ?? this.projectId,
    startsAt: startsAt ?? this.startsAt,
    liveSince: liveSince ?? this.liveSince,
    description: description ?? this.description,
    ringing: ringing ?? this.ringing,
    live: live ?? this.live,
  );

  @override
  List<Object?> get props => [
    meetingId,
    projectId,
    title,
    startsAt,
    liveSince,
    description,
    ringing,
    live,
  ];
}

class CallRingState extends Equatable {
  const CallRingState({required this.access, this.banners = const []});

  /// The meetings to show, oldest first.
  final List<LiveBanner> banners;

  /// Whether background notifications are possible / allowed.
  final NotificationAccess access;

  /// The meeting ringing now, or null.
  MeetingRing? get ring {
    for (final b in banners) {
      if (b.ringing) {
        return MeetingRing(
          meetingId: b.meetingId,
          projectId: b.projectId,
          title: b.title,
          startsAt: b.startsAt,
        );
      }
    }
    return null;
  }

  @override
  List<Object?> get props => [banners, access];
}

/// The text of a ring's system notification.
typedef RingNotificationText =
    ({String title, String body}) Function(
      MeetingRing ring,
    );

/// Keeps the banners of the meetings the user should join now.
///
/// A meeting reaching its start time rings: its banner appears, the sound
/// loops and — in a hidden tab — a system notification is shown; the sound
/// stops after [ringFor], and the banner goes with it unless the call is
/// live by then. A meeting whose call goes live gets a banner that stays
/// until the call ends, the user joins, or the user closes it. Never shows
/// a meeting whose call is open here. Lobby requests for meetings not open
/// here come out of [lobbyRequests].
class CallRingCubit extends Cubit<CallRingState> {
  CallRingCubit({
    required Stream<MeEvent> events,
    required RingSound sound,
    required CallNotifications notifications,
    required this.onOpenCall,
    ActiveCalls? activeCalls,
    this.ringFor = const Duration(seconds: 60),
    this.notificationText,
    this.loadMeeting,
    this.loadLive,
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

  /// Fills in a banner's details (description, live state). Without it a
  /// banner shows only what the ring carried, and live calls that did not
  /// ring get none.
  final MeetingBriefLoader? loadMeeting;

  /// Finds the calls that are live already, when the stream (re)connects.
  final LiveMeetingsLoader? loadLive;

  final _lobby = StreamController<LobbyRequested>.broadcast();
  late final StreamSubscription<MeEvent> _sub;
  Timer? _timeout;

  /// Banners by meeting, in the order they appeared.
  final _banners = <String, LiveBanner>{};

  /// Meetings the user closed the banner of, or joined: no banner again
  /// until that call has ended.
  final _hidden = <String>{};

  /// Bumped when everything is dropped, so late answers are ignored.
  int _epoch = 0;

  Stream<LobbyRequested> get lobbyRequests => _lobby.stream;

  void _publish() {
    if (isClosed) return;
    emit(
      CallRingState(
        access: _notifications.access,
        banners: List.unmodifiable(_banners.values),
      ),
    );
  }

  void _onEvent(MeEvent e) {
    if (isClosed) return;
    switch (e) {
      case MeetingRing():
        _ring(e);
      case LobbyRequested(:final meetingId):
        if (!_active.isOpen(meetingId) && !_lobby.isClosed) _lobby.add(e);
      case MeetingLiveChanged(:final meetingId, :final live):
        if (live) {
          unawaited(_wentLive(meetingId));
        } else {
          _ended(meetingId);
        }
      case MeEventsGap():
        unawaited(resync());
    }
  }

  void _ring(MeetingRing ring) {
    if (_active.isOpen(ring.meetingId)) return;
    // A new start is worth showing again, even after closing the banner.
    _hidden.remove(ring.meetingId);
    _stopRinging();
    final old = _banners[ring.meetingId];
    _banners[ring.meetingId] =
        (old ?? LiveBanner(meetingId: ring.meetingId, title: ring.title))
            .copyWith(
              title: ring.title,
              projectId: ring.projectId,
              startsAt: ring.startsAt,
              ringing: true,
            );
    _publish();
    unawaited(_sound.play());
    _timeout = Timer(ringFor, () {
      _stopRinging();
      _publish();
    });
    final text = notificationText;
    if (_notifications.pageHidden && text != null) {
      final t = text(ring);
      _notifications.show(
        title: t.title,
        body: t.body,
        tag: 'ring-${ring.meetingId}',
        onClick: () {
          dismissMeeting(ring.meetingId);
          onOpenCall(ring);
        },
      );
    }
    unawaited(_fill(ring.meetingId));
  }

  /// Ends the sound; the banner that rang stays only while its call is live.
  void _stopRinging() {
    _timeout?.cancel();
    _timeout = null;
    _sound.stop();
    for (final b in _banners.values.toList()) {
      if (!b.ringing) continue;
      if (b.live) {
        _banners[b.meetingId] = b.copyWith(ringing: false);
      } else {
        _banners.remove(b.meetingId);
      }
    }
  }

  /// Adds what the ring did not carry to a banner already shown.
  Future<void> _fill(String meetingId) async {
    final load = loadMeeting;
    if (load == null) return;
    final epoch = _epoch;
    final brief = await load(meetingId);
    if (isClosed || epoch != _epoch || brief == null) return;
    final b = _banners[meetingId];
    if (b == null) return;
    _banners[meetingId] = b.copyWith(
      title: brief.title.isEmpty ? null : brief.title,
      projectId: brief.projectId,
      startsAt: brief.startsAt,
      liveSince: brief.liveSince,
      description: brief.description,
      live: b.live || brief.isLive,
    );
    _publish();
  }

  Future<void> _wentLive(String meetingId) async {
    final shown = _banners[meetingId];
    if (shown != null) {
      _banners[meetingId] = shown.copyWith(live: true);
      _publish();
      unawaited(_fill(meetingId));
      return;
    }
    if (_active.isOpen(meetingId) || _hidden.contains(meetingId)) return;
    final load = loadMeeting;
    if (load == null) return;
    final epoch = _epoch;
    final brief = await load(meetingId);
    if (isClosed || epoch != _epoch || brief == null || !brief.canJoin) return;
    if (_active.isOpen(meetingId) || _hidden.contains(meetingId)) return;
    _show(meetingId, brief);
    _publish();
  }

  void _show(String meetingId, MeetingBrief brief) {
    final old = _banners[meetingId];
    _banners[meetingId] = LiveBanner(
      meetingId: meetingId,
      title: brief.title,
      projectId: brief.projectId,
      startsAt: brief.startsAt,
      liveSince: brief.liveSince,
      description: brief.description,
      ringing: old?.ringing ?? false,
      live: true,
    );
  }

  void _ended(String meetingId) {
    _hidden.remove(meetingId);
    final b = _banners.remove(meetingId);
    if (b == null) return;
    if (b.ringing) {
      _timeout?.cancel();
      _timeout = null;
      _sound.stop();
    }
    _publish();
  }

  /// Looks up which calls are live now: when the stream was away, and for
  /// a user who just signed in.
  Future<void> resync() async {
    final load = loadLive;
    if (load == null) return;
    final epoch = _epoch;
    final Map<String, MeetingBrief> live;
    try {
      live = await load();
    } on Object {
      return;
    }
    if (isClosed || epoch != _epoch) return;
    for (final b in _banners.values.toList()) {
      if (!b.ringing && !live.containsKey(b.meetingId)) {
        _banners.remove(b.meetingId);
      }
    }
    _hidden.removeWhere((id) => !live.containsKey(id));
    for (final e in live.entries) {
      if (!e.value.canJoin) continue;
      if (_active.isOpen(e.key) || _hidden.contains(e.key)) continue;
      _show(e.key, e.value);
    }
    _publish();
  }

  void _onActiveChanged() {
    var changed = false;
    for (final id in _banners.keys.toList()) {
      if (!_active.isOpen(id)) continue;
      // Joined here: no banner again for this call, also after leaving.
      _hidden.add(id);
      _remove(id);
      changed = true;
    }
    if (changed) _publish();
  }

  void _remove(String meetingId) {
    final b = _banners.remove(meetingId);
    if (b != null && b.ringing) {
      _timeout?.cancel();
      _timeout = null;
      _sound.stop();
    }
  }

  /// Stops ringing and closes the banner that rang.
  void dismiss() {
    final ringing = [
      for (final b in _banners.values)
        if (b.ringing) b.meetingId,
    ];
    if (ringing.isEmpty) {
      _timeout?.cancel();
      _timeout = null;
      _sound.stop();
      return;
    }
    ringing.forEach(dismissMeeting);
  }

  /// Closes one meeting's banner until its call has ended.
  void dismissMeeting(String meetingId) {
    if (!_banners.containsKey(meetingId)) return;
    _hidden.add(meetingId);
    _remove(meetingId);
    _publish();
  }

  /// Stops ringing and returns the ring to join, if any.
  MeetingRing? join() {
    final ring = state.ring;
    dismiss();
    return ring;
  }

  /// Closes one meeting's banner and returns it, to open its call.
  LiveBanner? joinMeeting(String meetingId) {
    final b = _banners[meetingId];
    dismissMeeting(meetingId);
    return b;
  }

  /// Drops everything shown (another user, or nobody, is signed in).
  void clear() {
    _epoch++;
    _timeout?.cancel();
    _timeout = null;
    _sound.stop();
    _hidden.clear();
    if (_banners.isEmpty) return;
    _banners.clear();
    _publish();
  }

  /// Asks for notification permission (from the user's click).
  Future<void> enableNotifications() async {
    await _notifications.request();
    _publish();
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
