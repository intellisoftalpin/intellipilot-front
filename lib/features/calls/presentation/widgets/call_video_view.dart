import 'package:intellipilot/features/calls/data/livekit_call_media.dart';
import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:material_ui/material_ui.dart';

/// Draws a [CallVideoHandle]; draws nothing for a handle it doesn't know
/// (as in tests, where the media layer is faked).
class CallVideoView extends StatelessWidget {
  const CallVideoView(this.handle, {this.cover = true, super.key});

  final CallVideoHandle handle;

  /// Fill the box (cropping) rather than fit inside it.
  final bool cover;

  @override
  Widget build(BuildContext context) {
    final h = handle;
    if (h is! LiveKitVideoHandle) return const SizedBox.expand();
    return lk.VideoTrackRenderer(
      h.track,
      fit: cover ? lk.VideoViewFit.cover : lk.VideoViewFit.contain,
      mirrorMode: h.mirror
          ? lk.VideoViewMirrorMode.mirror
          : lk.VideoViewMirrorMode.off,
    );
  }
}
