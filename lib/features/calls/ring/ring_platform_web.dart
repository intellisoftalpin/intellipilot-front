import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:intellipilot/features/calls/ring/ring_platform.dart';
import 'package:web/web.dart' as web;

RingSound platformRingSound() => _WebRing();

CallNotifications platformCallNotifications() => _WebNotifications();

class _WebRing implements RingSound {
  web.HTMLAudioElement? _audio;

  @override
  Future<void> play() async {
    final audio = _audio ??= web.HTMLAudioElement()
      ..src = ui_web.assetManager.getAssetUrl('assets/sounds/ring.wav')
      ..loop = true;
    audio.currentTime = 0;
    try {
      await audio.play().toDart;
    } on Object {
      // Autoplay blocked until the user interacts: ring silently.
    }
  }

  @override
  void stop() {
    final audio = _audio;
    if (audio == null) return;
    audio
      ..pause()
      ..currentTime = 0;
  }
}

class _WebNotifications implements CallNotifications {
  bool get _supported => globalContext.has('Notification');

  @override
  NotificationAccess get access {
    if (!_supported) return NotificationAccess.unsupported;
    return switch (web.Notification.permission) {
      'granted' => NotificationAccess.granted,
      'denied' => NotificationAccess.denied,
      _ => NotificationAccess.notAsked,
    };
  }

  @override
  Future<NotificationAccess> request() async {
    if (!_supported) return NotificationAccess.unsupported;
    try {
      await web.Notification.requestPermission().toDart;
    } on Object {
      // Treated as not granted below.
    }
    return access;
  }

  @override
  bool get pageHidden => web.document.hidden;

  @override
  void show({
    required String title,
    required String body,
    required String tag,
    required VoidCallback onClick,
  }) {
    if (access != NotificationAccess.granted) return;
    final n = web.Notification(
      title,
      web.NotificationOptions(body: body, tag: tag),
    );
    n.onclick = ((web.Event _) {
      web.window.focus();
      n.close();
      onClick();
    }).toJS;
  }
}
