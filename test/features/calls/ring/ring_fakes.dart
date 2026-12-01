import 'package:flutter/foundation.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';

class FakeRingSound implements RingSound {
  int plays = 0;
  int stops = 0;
  bool playing = false;

  @override
  Future<void> play() async {
    plays++;
    playing = true;
  }

  @override
  void stop() {
    stops++;
    playing = false;
  }
}

class FakeNotifications implements CallNotifications {
  NotificationAccess current = NotificationAccess.notAsked;
  NotificationAccess answer = NotificationAccess.granted;
  bool hidden = false;
  int requests = 0;
  final List<({String title, String body, String tag})> shown = [];
  VoidCallback? lastClick;

  @override
  NotificationAccess get access => current;

  @override
  Future<NotificationAccess> request() async {
    requests++;
    return current = answer;
  }

  @override
  bool get pageHidden => hidden;

  @override
  void show({
    required String title,
    required String body,
    required String tag,
    required VoidCallback onClick,
  }) {
    shown.add((title: title, body: body, tag: tag));
    lastClick = onClick;
  }
}
