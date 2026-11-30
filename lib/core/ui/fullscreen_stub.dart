bool fullscreenSupported() => false;

bool fullscreenActive() => false;

Future<void> enterFullscreen() async {}

Future<void> exitFullscreen() async {}

Stream<bool> fullscreenChanges() => const Stream.empty();
