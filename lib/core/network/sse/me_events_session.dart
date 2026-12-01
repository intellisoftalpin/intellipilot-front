// The private fields are set from public named parameters, which initializing
// formals cannot express.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:intellipilot/core/network/sse/me_events_service.dart';

/// Ties the personal event stream to whoever is signed in.
///
/// Access tokens are opaque, so a new token may belong to someone else (a
/// re-login, an account switch, another tab signing in as another user and
/// sharing the session). On every token change the stream is closed at once;
/// it reopens only after [whoAmI] has said whose token it is. [userId] says
/// who the stream belongs to — null while signed out or unknown — so
/// whatever showed the previous user's events can drop them.
class MeEventsSession {
  MeEventsSession({
    required MeEventsService service,
    required Stream<String?> tokens,
    required Future<String?> Function() whoAmI,
    String? initialToken,
  }) : _service = service,
       _whoAmI = whoAmI {
    _sub = tokens.listen((t) => unawaited(_onToken(t)));
    unawaited(_onToken(initialToken));
  }

  final MeEventsService _service;
  final Future<String?> Function() _whoAmI;
  late final StreamSubscription<String?> _sub;

  /// Whose events the stream carries; null when signed out or not known yet.
  final ValueNotifier<String?> userId = ValueNotifier(null);

  String? _token;
  int _seq = 0;

  Future<void> _onToken(String? token) async {
    if (token == _token) return;
    _token = token;
    final seq = ++_seq;
    // Whose token this is is unknown until asked: nothing of the previous
    // connection may arrive meanwhile.
    _service.stop();
    if (token == null) {
      userId.value = null;
      return;
    }
    String? id;
    try {
      id = await _whoAmI();
    } on Object {
      id = null;
    }
    if (seq != _seq) return;
    if (id != userId.value) userId.value = id;
    if (id != null) _service.start();
  }

  Future<void> dispose() async {
    _seq++;
    await _sub.cancel();
    _service.stop();
    userId.dispose();
  }
}
