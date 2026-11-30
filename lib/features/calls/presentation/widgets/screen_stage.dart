import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/widgets/call_video_view.dart';
import 'package:intellipilot/features/calls/presentation/widgets/participant_grid.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// A shared screen as the large stage, everyone else as a strip of tiles.
///
/// [maximized] hides the strip (full screen); [onToggleMaximized] is the
/// full-screen button.
class ScreenStage extends StatelessWidget {
  const ScreenStage({
    required this.presenter,
    required this.peers,
    required this.maximized,
    required this.onToggleMaximized,
    super.key,
  });

  final CallPeer presenter;
  final List<CallPeer> peers;
  final bool maximized;
  final VoidCallback onToggleMaximized;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final screen = presenter.screen;
    final stage = ColoredBox(
      key: const Key('call-stage'),
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (screen != null) CallVideoView(screen, cover: false),
          Positioned(
            left: 12,
            top: 12,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                presenter.isLocal
                    ? t.callYouArePresenting
                    : t.callPresenting(presenter.displayName),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: Colors.white,
                ),
              ),
            ),
          ),
          Positioned(
            right: 8,
            top: 8,
            child: IconButton.filledTonal(
              key: const Key('call-stage-fullscreen'),
              icon: Icon(maximized ? Icons.fullscreen_exit : Icons.fullscreen),
              tooltip: maximized ? t.callExitFullScreen : t.callFullScreen,
              onPressed: onToggleMaximized,
            ),
          ),
        ],
      ),
    );
    if (maximized) return stage;
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 900;
        final strip = ListView(
          scrollDirection: wide ? Axis.vertical : Axis.horizontal,
          padding: const EdgeInsets.all(8),
          children: [
            for (final p in peers)
              Padding(
                padding: const EdgeInsets.all(4),
                child: SizedBox(
                  width: wide ? 208 : 160,
                  height: wide ? 117 : 90,
                  child: ParticipantTile(
                    key: ValueKey('call-strip-${p.identity}'),
                    peer: p,
                  ),
                ),
              ),
          ],
        );
        return wide
            ? Row(
                children: [
                  Expanded(child: stage),
                  SizedBox(width: 232, child: strip),
                ],
              )
            : Column(
                children: [
                  Expanded(child: stage),
                  SizedBox(height: 114, child: strip),
                ],
              );
      },
    );
  }
}
