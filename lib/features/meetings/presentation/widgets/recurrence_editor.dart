import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intellipilot/features/meetings/data/dtos/meeting_dtos.dart';
import 'package:intellipilot/features/meetings/presentation/meeting_format.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// The quick choices of the repeat menu.
enum RecurrencePreset { none, daily, weekly, monthly, custom }

/// How a custom rule ends.
enum RecurrenceEnd { never, until, count }

/// Which preset shows [rule] (for a meeting on [start]): the simple ones
/// for "every day / week / month, forever", custom for anything else.
RecurrencePreset presetOf(MeetingRecurrence? rule, DateTime? start) {
  if (rule == null) return RecurrencePreset.none;
  final simple =
      rule.interval == 1 &&
      rule.until == null &&
      rule.count == null &&
      (rule.weekdays.isEmpty ||
          (start != null &&
              rule.weekdays.length == 1 &&
              rule.weekdays.first == start.weekday));
  if (!simple) return RecurrencePreset.custom;
  return switch (rule.freq) {
    RecurrenceFreq.daily => RecurrencePreset.daily,
    RecurrenceFreq.weekly => RecurrencePreset.weekly,
    RecurrenceFreq.monthly => RecurrencePreset.monthly,
  };
}

/// "Does not repeat / Daily / Weekly / Monthly / Custom…" with, for custom,
/// the interval, weekdays (weekly) and how it ends — and a summary of the
/// rule in words.
class RecurrenceEditor extends StatefulWidget {
  const RecurrenceEditor({
    required this.value,
    required this.start,
    required this.onChanged,
    super.key,
  });

  final MeetingRecurrence? value;

  /// The first meeting's date.
  final DateTime? start;
  final ValueChanged<MeetingRecurrence?> onChanged;

  @override
  State<RecurrenceEditor> createState() => _RecurrenceEditorState();
}

class _RecurrenceEditorState extends State<RecurrenceEditor> {
  late RecurrencePreset _preset = presetOf(widget.value, widget.start);
  late RecurrenceFreq _freq = widget.value?.freq ?? RecurrenceFreq.weekly;
  late final _interval = TextEditingController(
    text: '${widget.value?.interval ?? 1}',
  );
  late Set<int> _days = {...?widget.value?.weekdays};
  late RecurrenceEnd _end = widget.value?.until != null
      ? RecurrenceEnd.until
      : widget.value?.count != null
      ? RecurrenceEnd.count
      : RecurrenceEnd.never;
  late DateTime? _until = widget.value?.until;
  late final _count = TextEditingController(
    text: '${widget.value?.count ?? 10}',
  );

  @override
  void dispose() {
    _interval.dispose();
    _count.dispose();
    super.dispose();
  }

  MeetingRecurrence? _build() {
    switch (_preset) {
      case RecurrencePreset.none:
        return null;
      case RecurrencePreset.daily:
        return const MeetingRecurrence(freq: RecurrenceFreq.daily);
      case RecurrencePreset.weekly:
        return const MeetingRecurrence(freq: RecurrenceFreq.weekly);
      case RecurrencePreset.monthly:
        return const MeetingRecurrence(freq: RecurrenceFreq.monthly);
      case RecurrencePreset.custom:
        final interval = (int.tryParse(_interval.text.trim()) ?? 1).clamp(
          1,
          kRecurrenceMaxInterval,
        );
        final count = (int.tryParse(_count.text.trim()) ?? 1).clamp(
          1,
          kRecurrenceMaxCount,
        );
        return MeetingRecurrence(
          freq: _freq,
          interval: interval,
          weekdays: _freq == RecurrenceFreq.weekly
              ? (_days.toList()..sort())
              : const [],
          until: _end == RecurrenceEnd.until ? (_until ?? widget.start) : null,
          count: _end == RecurrenceEnd.count ? count : null,
        );
    }
  }

  void _changed(VoidCallback change) {
    setState(change);
    widget.onChanged(_build());
  }

  Future<void> _pickUntil() async {
    final start = widget.start ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _until ?? DateTime(start.year, start.month + 3, start.day),
      firstDate: start,
      lastDate: DateTime(start.year + 10),
    );
    if (picked != null) _changed(() => _until = picked);
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final rule = _build();
    final names = isoWeekdayNames(locale);
    final ml = MaterialLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.repeat, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButton<RecurrencePreset>(
                key: const Key('meeting-recurrence'),
                isExpanded: true,
                value: _preset,
                onChanged: (p) {
                  if (p == null) return;
                  _changed(() {
                    _preset = p;
                    if (p == RecurrencePreset.custom && widget.value == null) {
                      _freq = RecurrenceFreq.weekly;
                    }
                  });
                },
                items: [
                  for (final p in RecurrencePreset.values)
                    DropdownMenuItem(
                      value: p,
                      child: Text(switch (p) {
                        RecurrencePreset.none => t.recurrenceNone,
                        RecurrencePreset.daily => t.recurrenceDaily,
                        RecurrencePreset.weekly => t.recurrenceWeekly,
                        RecurrencePreset.monthly => t.recurrenceMonthly,
                        RecurrencePreset.custom => t.recurrenceCustom,
                      }),
                    ),
                ],
              ),
            ),
          ],
        ),
        if (_preset == RecurrencePreset.custom) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Text(t.recurrenceEvery),
              const SizedBox(width: 8),
              SizedBox(
                width: 64,
                child: TextField(
                  key: const Key('recurrence-interval'),
                  controller: _interval,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(isDense: true),
                  onChanged: (_) => _changed(() {}),
                ),
              ),
              const SizedBox(width: 8),
              DropdownButton<RecurrenceFreq>(
                key: const Key('recurrence-freq'),
                value: _freq,
                onChanged: (f) {
                  if (f != null) _changed(() => _freq = f);
                },
                items: [
                  DropdownMenuItem(
                    value: RecurrenceFreq.daily,
                    child: Text(t.recurrenceUnitDays),
                  ),
                  DropdownMenuItem(
                    value: RecurrenceFreq.weekly,
                    child: Text(t.recurrenceUnitWeeks),
                  ),
                  DropdownMenuItem(
                    value: RecurrenceFreq.monthly,
                    child: Text(t.recurrenceUnitMonths),
                  ),
                ],
              ),
            ],
          ),
          if (_freq == RecurrenceFreq.weekly) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var d = 1; d <= 7; d++)
                  FilterChip(
                    key: Key('recurrence-day-$d'),
                    label: Text(names[d - 1]),
                    showCheckmark: false,
                    visualDensity: VisualDensity.compact,
                    selected: _days.contains(d),
                    onSelected: (v) => _changed(
                      () => _days = v ? {..._days, d} : ({..._days}..remove(d)),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Text(t.recurrenceEnds, style: theme.textTheme.labelLarge),
          RadioGroup<RecurrenceEnd>(
            groupValue: _end,
            onChanged: (e) {
              if (e != null) _changed(() => _end = e);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                RadioListTile<RecurrenceEnd>(
                  key: const Key('recurrence-end-never'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: RecurrenceEnd.never,
                  title: Text(t.recurrenceEndNever),
                ),
                RadioListTile<RecurrenceEnd>(
                  key: const Key('recurrence-end-until'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: RecurrenceEnd.until,
                  title: Row(
                    children: [
                      Text(t.recurrenceEndOn),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        key: const Key('recurrence-until'),
                        onPressed: _end == RecurrenceEnd.until
                            ? () => unawaited(_pickUntil())
                            : null,
                        child: Text(
                          ml.formatMediumDate(
                            _until ?? widget.start ?? DateTime.now(),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                RadioListTile<RecurrenceEnd>(
                  key: const Key('recurrence-end-count'),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  value: RecurrenceEnd.count,
                  title: Row(
                    children: [
                      Text(t.recurrenceEndAfter),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 64,
                        child: TextField(
                          key: const Key('recurrence-count'),
                          controller: _count,
                          enabled: _end == RecurrenceEnd.count,
                          keyboardType: TextInputType.number,
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: const InputDecoration(isDense: true),
                          onChanged: (_) => _changed(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(t.recurrenceOccurrences),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        if (rule != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 32),
            child: Text(
              recurrenceSummary(t, rule, locale: locale, start: widget.start),
              key: const Key('recurrence-summary'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
