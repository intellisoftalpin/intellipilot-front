import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool fullscreenSupported() => web.document.fullscreenEnabled;

bool fullscreenActive() => web.document.fullscreenElement != null;

Future<void> enterFullscreen() async {
  final root = web.document.documentElement;
  if (root == null || fullscreenActive()) return;
  try {
    await root.requestFullscreen().toDart;
  } on Object {
    // Refused (no user gesture, or not allowed in this frame).
  }
}

Future<void> exitFullscreen() async {
  if (!fullscreenActive()) return;
  try {
    await web.document.exitFullscreen().toDart;
  } on Object {
    // Already left.
  }
}

Stream<bool> fullscreenChanges() => web
    .EventStreamProviders
    .fullscreenChangeEvent
    .forTarget(web.document)
    .map((_) => fullscreenActive());
