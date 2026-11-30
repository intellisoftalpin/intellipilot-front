import 'dart:math' as math;

import 'package:intellipilot/features/calls/domain/call_media.dart';
import 'package:intellipilot/features/calls/presentation/call_support.dart';
import 'package:intellipilot/features/calls/presentation/widgets/call_video_view.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// How many tiles fit on one page of a grid of [size]: 16 on a large
/// screen, 9 on a medium one, 4 on a phone.
int tilesPerPageFor(Size size) {
  if (size.width >= 1100 && size.height >= 640) return 16;
  if (size.width >= 640 && size.height >= 420) return 9;
  return 4;
}

/// Columns × rows for [count] tiles in a box of [aspect] (width / height).
///
/// Tiles keep a 16:9 shape, so the best arrangement is the one with the
/// largest tiles. Within 8 % of that, more columns win: people side by side
/// read better on a wide screen than stacked strips.
(int cols, int rows) gridShape(int count, {double aspect = 16 / 9}) {
  if (count <= 1) return (1, 1);
  double tileArea(int cols, int rows) {
    // In a box of height 1: each cell is (aspect / cols) × (1 / rows).
    final cellW = aspect / cols;
    final cellH = 1 / rows;
    final w = math.min(cellW, cellH * 16 / 9);
    return w * w * 9 / 16;
  }

  var best = (1, count);
  var bestArea = tileArea(1, count);
  for (var cols = 2; cols <= count; cols++) {
    final rows = (count / cols).ceil();
    final area = tileArea(cols, rows);
    if (area >= bestArea * 0.92) {
      if (area > bestArea || cols > best.$1) {
        best = (cols, rows);
        bestArea = math.max(area, bestArea);
      }
    }
  }
  return best;
}

/// The largest 16:9 tile that fits a [cellW] × [cellH] cell.
Size tileSizeFor(double cellW, double cellH) {
  final w = math.min(cellW, cellH * 16 / 9);
  return Size(w.floorToDouble(), (w * 9 / 16).floorToDouble());
}

/// Everyone's camera tile, in pages when there are more people than fit.
class ParticipantGrid extends StatefulWidget {
  const ParticipantGrid({required this.peers, super.key});

  final List<CallPeer> peers;

  @override
  State<ParticipantGrid> createState() => _ParticipantGridState();
}

class _ParticipantGridState extends State<ParticipantGrid> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final perPage = tilesPerPageFor(size);
        final peers = widget.peers;
        final pages = math.max(1, (peers.length / perPage).ceil());
        final page = _page.clamp(0, pages - 1);
        final shown = peers.skip(page * perPage).take(perPage).toList();
        const pagerHeight = 40.0;
        final gridHeight = pages > 1 ? size.height - pagerHeight : size.height;
        final (cols, rows) = gridShape(
          shown.length,
          aspect: size.width / math.max(1, gridHeight),
        );
        const gap = 8.0;
        // Floored so rounding never pushes the last tile onto a new row.
        final tile = tileSizeFor(
          ((size.width - gap * (cols + 1)) / cols).floorToDouble(),
          ((gridHeight - gap * (rows + 1)) / rows).floorToDouble(),
        );
        final tileW = tile.width;
        final tileH = tile.height;
        return Column(
          children: [
            SizedBox(
              height: gridHeight,
              child: Padding(
                padding: const EdgeInsets.all(gap / 2),
                child: Wrap(
                  alignment: WrapAlignment.center,
                  runAlignment: WrapAlignment.center,
                  children: [
                    for (final p in shown)
                      Padding(
                        padding: const EdgeInsets.all(gap / 2),
                        child: SizedBox(
                          width: math.max(0, tileW),
                          height: math.max(0, tileH),
                          child: ParticipantTile(
                            key: ValueKey('call-tile-${p.identity}'),
                            peer: p,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (pages > 1)
              SizedBox(
                height: pagerHeight,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    IconButton(
                      key: const Key('call-grid-prev'),
                      icon: const Icon(Icons.chevron_left),
                      tooltip: t.callPagePrevious,
                      onPressed: page == 0
                          ? null
                          : () => setState(() => _page = page - 1),
                    ),
                    Text(t.callPageOf(page + 1, pages)),
                    IconButton(
                      key: const Key('call-grid-next'),
                      icon: const Icon(Icons.chevron_right),
                      tooltip: t.callPageNext,
                      onPressed: page >= pages - 1
                          ? null
                          : () => setState(() => _page = page + 1),
                    ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One person: their camera (or initials), name, muted mic and raised hand;
/// outlined while they speak.
class ParticipantTile extends StatelessWidget {
  const ParticipantTile({required this.peer, super.key});

  final CallPeer peer;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final camera = peer.camera;
    final name = peer.isLocal
        ? t.callYouSuffix(peer.displayName)
        : peer.displayName;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: peer.speaking ? scheme.primary : Colors.transparent,
          width: 3,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (peer.cameraOn && camera != null)
            CallVideoView(camera)
          else
            Center(
              child: LayoutBuilder(
                builder: (context, box) {
                  final d = math
                      .min(
                        96,
                        math.min(box.maxWidth, box.maxHeight) * 0.45,
                      )
                      .toDouble();
                  return CircleAvatar(
                    radius: d / 2,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      callInitials(peer.displayName),
                      style: TextStyle(
                        fontSize: d * 0.36,
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  );
                },
              ),
            ),
          if (peer.handRaised)
            Positioned(
              top: 8,
              right: 8,
              child: _Pill(
                key: Key('call-tile-hand-${peer.identity}'),
                color: scheme.tertiaryContainer,
                child: Icon(
                  Icons.back_hand,
                  size: 18,
                  color: scheme.onTertiaryContainer,
                  semanticLabel: t.callHandRaised,
                ),
              ),
            ),
          Positioned(
            left: 8,
            bottom: 8,
            right: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: _Pill(
                color: Colors.black.withValues(alpha: 0.55),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (!peer.micOn) ...[
                      Icon(
                        Icons.mic_off,
                        key: Key('call-tile-muted-${peer.identity}'),
                        size: 16,
                        color: Colors.white,
                        semanticLabel: t.callMicOff,
                      ),
                      const SizedBox(width: 4),
                    ],
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.color, required this.child, super.key});
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(999),
    ),
    child: child,
  );
}
