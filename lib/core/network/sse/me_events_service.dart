// The private fields are set from public named parameters, which initializing
// formals cannot express.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:intellipilot/core/network/sse/project_events_service.dart';
import 'package:intellipilot/core/network/sse/sse_frame.dart';
import 'package:intellipilot/core/network/sse/sse_transport_stub.dart'
    if (dart.library.io) 'package:intellipilot/core/network/sse/sse_transport_io.dart'
    if (dart.library.js_interop) 'package:intellipilot/core/network/sse/sse_transport_web.dart';

/// Something from the signed-in user's personal stream
/// (`GET /api/v1/me/events`).
sealed class MeEvent {
  const MeEvent();

  /// Reads one `event` frame's JSON; null for anything unknown.
  static MeEvent? parse(String data) {
    final Object? json;
    try {
      json = jsonDecode(data);
    } on FormatException {
      return null;
    }
    if (json is! Map<String, dynamic>) return null;
    final meetingId = json['meeting_id'];
    if (meetingId is! String || meetingId.isEmpty) return null;
    final title = json['title'] as String? ?? '';
    switch (json['event']) {
      case 'meeting.ring':
        final starts = json['starts_at'];
        return MeetingRing(
          meetingId: meetingId,
          projectId: json['project_id'] as String?,
          title: title,
          startsAt: starts is String ? DateTime.tryParse(starts) : null,
        );
      case 'meeting.live':
        return MeetingLiveChanged(meetingId, live: true);
      case 'meeting.ended':
        return MeetingLiveChanged(meetingId, live: false);
      case 'lobby.request':
        return LobbyRequested(
          meetingId: meetingId,
          title: title,
          name: json['name'] as String? ?? '',
        );
    }
    return null;
  }
}

/// A meeting the user is invited to starts now.
final class MeetingRing extends MeEvent {
  const MeetingRing({
    required this.meetingId,
    required this.title,
    this.projectId,
    this.startsAt,
  });

  final String meetingId;
  final String? projectId;
  final String title;
  final DateTime? startsAt;
}

/// A meeting's call went live ([live]) or ended.
final class MeetingLiveChanged extends MeEvent {
  const MeetingLiveChanged(this.meetingId, {required this.live});
  final String meetingId;
  final bool live;
}

/// A guest waits in the lobby of a meeting the user hosts.
final class LobbyRequested extends MeEvent {
  const LobbyRequested({
    required this.meetingId,
    required this.title,
    required this.name,
  });

  final String meetingId;
  final String title;
  final String name;
}

/// The stream (re)connected or lagged: events may have been missed, so
/// whatever shows live state should refetch it.
final class MeEventsGap extends MeEvent {
  const MeEventsGap();
}

typedef SseConnect = Stream<SseFrame> Function(Uri url, {String? bearerToken});

/// Keeps the personal event stream open while the user is signed in:
/// [start] on sign-in, [stop] on sign-out. Reconnects with backoff (at once
/// after a healthy connection: the server ends streams at the token
/// lifetime) and exposes the parsed [events].
class MeEventsService {
  MeEventsService({
    required String Function() baseUrl,
    required AccessTokenProvider tokenProvider,
    SseConnect? connect,
    Future<void> Function(Duration)? delay,
  }) : _baseUrl = baseUrl,
       _tokenProvider = tokenProvider,
       _connect = connect ?? connectSse,
       _delayFn = delay,
       _enabled = true;

  /// A service that never connects (demo mode).
  MeEventsService.disabled()
    : _baseUrl = (() => ''),
      _tokenProvider = (() => null),
      _connect = connectSse,
      _delayFn = null,
      _enabled = false;

  final String Function() _baseUrl;
  final AccessTokenProvider _tokenProvider;
  final SseConnect _connect;
  final Future<void> Function(Duration)? _delayFn;
  final bool _enabled;

  // Synchronous: an event is handed on while its connection is checked to
  // be current, never queued past a [stop] (another user's events must not
  // reach whoever signed in next).
  final _events = StreamController<MeEvent>.broadcast(sync: true);
  StreamSubscription<SseFrame>? _connection;
  Completer<void>? _wake;
  Completer<void>? _done;
  bool _running = false;
  int _generation = 0;

  Stream<MeEvent> get events => _events.stream;
  bool get isRunning => _running;

  /// The backoff after a failed attempt number [failures] (1-based):
  /// 2 s, 4 s, 8 s … at most 30 s.
  @visibleForTesting
  static Duration backoff(int failures) =>
      Duration(seconds: math.min(30, 2 << math.min(failures - 1, 4)));

  void start() {
    if (!_enabled || _running) return;
    _running = true;
    unawaited(_loop(++_generation));
  }

  void stop() {
    if (!_running) return;
    _running = false;
    _generation++;
    unawaited(_connection?.cancel());
    _connection = null;
    for (final c in [_wake, _done]) {
      if (c != null && !c.isCompleted) c.complete();
    }
  }

  Future<void> _delay(Duration d) async {
    final custom = _delayFn;
    if (custom != null) return custom(d);
    final w = _wake = Completer<void>();
    final timer = Timer(d, () {
      if (!w.isCompleted) w.complete();
    });
    await w.future;
    timer.cancel();
  }

  Future<void> _loop(int generation) async {
    var failures = 0;
    bool live() => _running && generation == _generation;
    while (live()) {
      var sawFrame = false;
      try {
        final frames = _connect(
          Uri.parse('${_baseUrl()}/api/v1/me/events'),
          bearerToken: _tokenProvider(),
        );
        final done = _done = Completer<void>();
        _connection = frames.listen(
          (frame) {
            if (!live()) return;
            sawFrame = true;
            switch (frame.event) {
              case 'event':
                final e = MeEvent.parse(frame.data);
                if (e != null) _emit(e);
              case 'resync':
                _emit(const MeEventsGap());
              default:
                break; // heartbeats
            }
          },
          onError: (Object _) {
            if (!done.isCompleted) done.complete();
          },
          onDone: () {
            if (!done.isCompleted) done.complete();
          },
          cancelOnError: true,
        );
        // Whatever happened while disconnected is unknown.
        _emit(const MeEventsGap());
        await done.future;
      } on Object {
        // Could not connect: back off below.
      }
      await _connection?.cancel();
      _connection = null;
      if (!live()) break;
      if (sawFrame) {
        failures = 0;
        await _delay(const Duration(seconds: 1));
      } else {
        failures++;
        await _delay(backoff(failures));
      }
    }
  }

  void _emit(MeEvent e) {
    if (!_events.isClosed) _events.add(e);
  }

  Future<void> dispose() async {
    stop();
    await _events.close();
  }
}
