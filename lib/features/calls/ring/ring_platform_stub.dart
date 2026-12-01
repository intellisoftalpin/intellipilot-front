import 'package:flutter/foundation.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';

RingSound platformRingSound() => const _SilentRing();

CallNotifications platformCallNotifications() => const _NoNotifications();

class _SilentRing implements RingSound {
  const _SilentRing();

  @override
  Future<void> play() async {}

  @override
  void stop() {}
}

class _NoNotifications implements CallNotifications {
  const _NoNotifications();

  @override
  NotificationAccess get access => NotificationAccess.unsupported;

  @override
  Future<NotificationAccess> request() async => NotificationAccess.unsupported;

  @override
  bool get pageHidden => false;

  @override
  void show({
    required String title,
    required String body,
    required String tag,
    required VoidCallback onClick,
  }) {}
}
