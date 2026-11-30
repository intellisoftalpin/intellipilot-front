import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

Color? _parseHex(String hex) {
  var t = hex.trim();
  if (t.isEmpty) return null;
  if (t.startsWith('#')) t = t.substring(1);
  if (t.length == 6) t = 'ff$t';
  if (t.length != 8) return null;
  final v = int.tryParse(t, radix: 16);
  return v == null ? null : Color(v);
}

/// The accent a meeting is drawn in: its project's card color, the theme's
/// primary for a project without one, and a neutral tone without a project.
Color meetingAccent(ColorScheme scheme, Project? project, {bool? hasProject}) {
  if (project == null) {
    return (hasProject ?? false) ? scheme.primary : scheme.outline;
  }
  return _parseHex(project.color) ?? scheme.primary;
}

/// A small pill naming a meeting's project — or "No project".
class MeetingProjectChip extends StatelessWidget {
  const MeetingProjectChip({
    required this.project,
    this.hasProject = false,
    super.key,
  });

  /// The meeting's project, when known.
  final Project? project;

  /// The meeting has a project even if [project] couldn't be resolved (e.g.
  /// the viewer isn't a member). Shown as a neutral "…" chip then.
  final bool hasProject;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final accent = meetingAccent(scheme, project, hasProject: hasProject);
    final label = project?.name ?? (hasProject ? '…' : t.meetingNoProject);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            project == null && !hasProject
                ? Icons.public_off_outlined
                : Icons.folder_outlined,
            size: 12,
            color: accent,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
