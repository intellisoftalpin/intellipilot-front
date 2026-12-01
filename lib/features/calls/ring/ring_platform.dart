import 'package:flutter/foundation.dart';
import 'package:intellipilot/features/calls/ring/ring_platform_stub.dart'
    if (dart.library.js_interop) 'package:intellipilot/features/calls/ring/ring_platform_web.dart'
    as platform;

/// The ring sound: a short two-tone loop (`assets/sounds/ring.wav`).
abstract interface class RingSound {
  /// Starts looping. A browser that blocks autoplay just stays silent.
  Future<void> play();
  void stop();
}

/// Whether the browser may show call notifications.
enum NotificationAccess {
  /// Not a browser, or one without notifications.
  unsupported,

  /// The user was not asked yet (asking needs a click).
  notAsked,
  granted,
  denied,
}

/// System notifications for a ring while the tab is in the background.
abstract interface class CallNotifications {
  NotificationAccess get access;

  /// Asks the user — call it from a click.
  Future<NotificationAccess> request();

  /// The page is not visible (another tab, minimized window).
  bool get pageHidden;

  /// Shows a notification; clicking it focuses the window and runs
  /// [onClick]. [tag] replaces an earlier one with the same tag.
  void show({
    required String title,
    required String body,
    required String tag,
    required VoidCallback onClick,
  });
}

/// The platform's sound (web: an HTML audio element; elsewhere silent).
RingSound platformRingSound() => platform.platformRingSound();

/// The platform's notifications (web only; elsewhere unsupported).
CallNotifications platformCallNotifications() =>
    platform.platformCallNotifications();
