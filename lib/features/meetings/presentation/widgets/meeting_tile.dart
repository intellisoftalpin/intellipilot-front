import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_call_bar.dart';
import 'package:intellipilot/features/meetings/presentation/widgets/meeting_project_chip.dart';
import 'package:intellipilot/features/projects/data/dtos/project_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// One meeting in a list: a colored time column, title, project, location,
/// people and which artefacts it has.
class MeetingTile extends StatelessWidget {
  const MeetingTile({
    required this.meeting,
    required this.onTap,
    this.viewerTimezone,
    this.showDate = false,
    this.showProject = false,
    this.project,
    super.key,
  });

  final MeetingListItem meeting;
  final VoidCallback onTap;
  final String? viewerTimezone;

  /// Prefix the time with the date — for lists spanning many days.
  final bool showDate;

  /// Show the project chip (global calendar).
  final bool showProject;

  /// The meeting's project, when known; colors the tile.
  final Project? project;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final accent = meetingAccent(
      scheme,
      project,
      hasProject: meeting.projectId != null,
    );
    // Shown in the viewer's local time; the meeting's own times and zone
    // follow when it was planned elsewhere.
    final span = meetingLocalSpan(
      startsAt: meeting.startsAt,
      start: meeting.startTime,
      end: meeting.endTime,
    );
    final startLabel = span == null ? meeting.startTime?.wire : hhmm(span.$1);
    final endLabel = span == null
        ? meeting.endTime?.wire
        : span.$2 == null
        ? null
        : hhmm(span.$2!);
    final zoneNote =
        meeting.startTime != null &&
            viewerTimezone != null &&
            meeting.timezone != viewerTimezone
        ? span == null
              ? meeting.timezone
              : '${meetingTimeLabel(t, start: meeting.startTime, end: meeting.endTime)} ${meeting.timezone}'
        : null;

    final badges = <Widget>[
      if (meeting.isLive) const MeetingLiveBadge(compact: true),
      if (meeting.isRecurring)
        _Badge(
          key: Key('meeting-tile-repeat-${meeting.id}'),
          icon: Icons.repeat,
          label: t.recurrenceSeries,
        ),
      if (meeting.participantIds.isNotEmpty)
        _Badge(
          icon: Icons.people_outline,
          label: t.meetingParticipantsCount(meeting.participantIds.length),
        ),
      if (meeting.hasSummary)
        _Badge(icon: Icons.notes_outlined, label: t.meetingTabSummary),
      if (meeting.hasTranscript)
        _Badge(icon: Icons.subject_outlined, label: t.meetingTabTranscript),
      if (meeting.recordingCount > 0)
        _Badge(
          icon: Icons.videocam_outlined,
          label: t.meetingRecordingsCount(meeting.recordingCount),
        ),
      if (meeting.fileCount > 0)
        _Badge(
          icon: Icons.attach_file,
          label: t.meetingFilesCount(meeting.fileCount),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(width: 4, color: accent),
                SizedBox(
                  width: 64,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 10, 4, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showDate)
                          Text(
                            MaterialLocalizations.of(
                              context,
                            ).formatShortMonthDay(meetingLocalDay(meeting)),
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        Text(
                          startLabel ?? t.meetingsAllDay,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (endLabel != null)
                          Text(
                            endLabel,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          meeting.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (showProject) ...[
                          const SizedBox(height: 4),
                          MeetingProjectChip(
                            project: project,
                            hasProject: meeting.projectId != null,
                          ),
                        ],
                        if (meeting.location.isNotEmpty || zoneNote != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              [
                                if (meeting.location.isNotEmpty)
                                  meeting.location,
                                ?zoneNote,
                              ].join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: muted,
                              ),
                            ),
                          ),
                        if (badges.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(spacing: 10, runSpacing: 2, children: badges),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.icon, required this.label, super.key});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: color,
    );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 3),
        Text(label, style: style),
      ],
    );
  }
}
