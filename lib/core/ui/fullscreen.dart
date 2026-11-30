import 'package:intellipilot/core/ui/fullscreen_stub.dart'
    if (dart.library.js_interop) 'package:intellipilot/core/ui/fullscreen_web.dart'
    as impl;

/// The browser's Fullscreen API: the whole page fills the screen.
///
/// Off the web [isSupported] is false and the calls do nothing — callers
/// keep their own in-app "maximized" layout either way.
abstract final class BrowserFullscreen {
  static bool get isSupported => impl.fullscreenSupported();

  /// Whether the page is in full screen right now.
  static bool get isActive => impl.fullscreenActive();

  static Future<void> enter() => impl.enterFullscreen();

  static Future<void> exit() => impl.exitFullscreen();

  /// Fires with [isActive] whenever the page enters or leaves full screen —
  /// including when the user presses Escape.
  static Stream<bool> get changes => impl.fullscreenChanges();
}
