import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Which occurrences an edit of a series occurrence may touch, given what
/// changed: a new rule only spreads forward, a new date only fits this one.
/// Empty when the two clash (the date and the rule changed together).
List<MeetingApply> seriesEditChoices({
  required bool ruleChanged,
  required bool dateChanged,
}) => [
  if (!ruleChanged) MeetingApply.thisMeeting,
  if (!dateChanged) MeetingApply.following,
];

/// Asks whether an edit ([deleting] false) or deletion of a series
/// occurrence applies to this meeting only or to it and the following
/// ones, offering only [choices]. Null when cancelled.
Future<MeetingApply?> showSeriesScopeDialog(
  BuildContext context, {
  required bool deleting,
  List<MeetingApply> choices = MeetingApply.values,
}) => showDialog<MeetingApply>(
  context: context,
  builder: (ctx) => _SeriesScopeDialog(deleting: deleting, choices: choices),
);

class _SeriesScopeDialog extends StatefulWidget {
  const _SeriesScopeDialog({required this.deleting, required this.choices});

  final bool deleting;
  final List<MeetingApply> choices;

  @override
  State<_SeriesScopeDialog> createState() => _SeriesScopeDialogState();
}

class _SeriesScopeDialogState extends State<_SeriesScopeDialog> {
  late MeetingApply _choice = widget.choices.first;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return AlertDialog(
      key: const Key('series-scope-dialog'),
      title: Text(
        widget.deleting ? t.seriesDeleteTitle : t.seriesEditTitle,
      ),
      content: RadioGroup<MeetingApply>(
        groupValue: _choice,
        onChanged: (v) {
          if (v != null) setState(() => _choice = v);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final c in widget.choices)
              RadioListTile<MeetingApply>(
                key: Key('series-scope-${c.wire}'),
                contentPadding: EdgeInsets.zero,
                value: c,
                title: Text(
                  c == MeetingApply.thisMeeting
                      ? t.seriesThisMeeting
                      : t.seriesThisAndFollowing,
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(t.actionCancel),
        ),
        FilledButton(
          key: const Key('series-scope-ok'),
          onPressed: () => Navigator.of(context).pop(_choice),
          child: Text(widget.deleting ? t.actionDelete : t.actionSave),
        ),
      ],
    );
  }
}
