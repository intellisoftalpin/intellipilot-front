import 'dart:async';

import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/core/widgets/members_scope.dart';
import 'package:intellipilot/core/work_items/work_item_filter.dart';
import 'package:intellipilot/features/backlog/data/dtos/backlog_dtos.dart';
import 'package:intellipilot/features/catalog/data/dtos/catalog_dtos.dart';
import 'package:intellipilot/features/catalog/domain/catalog_repository.dart';
import 'package:intellipilot/features/milestones/data/dtos/milestone_dtos.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// Fixed issue categories (mirror `IssueCategory` on the backend).
const List<String> _categories = [
  'customer_request',
  'compliance',
  'security',
  'roadmap',
  'technical_debt',
  'operational',
  'research_discovery',
  'other',
];

/// A single, shared filter bar so the Issues list and the Board expose an
/// identical set of filter controls. The Board passes `showStatus: false`
/// (its columns already represent statuses); everything else is identical.
///
/// The person filter is universal: one "Assignee" dropdown matching the user
/// in any working role (assignee / QA / reviewer — not reporter). Component
/// and its dependent release filter live in the second row: picking a
/// component reveals a release dropdown scoped to that component's releases.
/// The customer filter loads the project's customers itself, so every list
/// that shows this bar gets it without threading another list through.
class WorkItemFilterBar extends StatefulWidget {
  const WorkItemFilterBar({
    required this.projectId,
    required this.filter,
    required this.onChanged,
    required this.statuses,
    required this.types,
    required this.priorities,
    required this.sizes,
    required this.epics,
    required this.milestones,
    required this.labels,
    required this.components,
    this.showStatus = true,
    this.lockedDimensions = const {},
    this.hiddenDimensions = const {},
    super.key,
  });

  final String projectId;
  final WorkItemFilter filter;
  final ValueChanged<WorkItemFilter> onChanged;
  final List<TaxonomyItem> statuses;
  final List<TaxonomyItem> types;
  final List<TaxonomyItem> priorities;
  final List<TaxonomyItem> sizes;
  final List<Epic> epics;
  final List<Milestone> milestones;
  final List<Label> labels;
  final List<Component> components;
  final bool showStatus;

  /// Dimension keys rendered as disabled chips showing their current value
  /// (the board's locked filters). Keys: 'status','type','priority','size',
  /// 'assignee','epic','milestone','label','component','category','customer',
  /// 'overdue'.
  final Set<String> lockedDimensions;

  /// Dimension keys not rendered at all (e.g. the active swimlane dimension).
  final Set<String> hiddenDimensions;

  @override
  State<WorkItemFilterBar> createState() => _WorkItemFilterBarState();
}

class _WorkItemFilterBarState extends State<WorkItemFilterBar> {
  /// Releases linked to the currently selected component (dependent filter).
  List<ComponentReleaseLink> _componentReleases = const [];
  String? _releasesForComponent;

  /// The project's customers, for the customer filter. Empty until loaded (and
  /// for a project without customers, which then shows no customer filter).
  List<Customer> _customers = const [];

  WorkItemFilter get filter => widget.filter;
  ValueChanged<WorkItemFilter> get onChanged => widget.onChanged;

  bool _hidden(String dim) => widget.hiddenDimensions.contains(dim);
  bool _locked(String dim) => widget.lockedDimensions.contains(dim);

  @override
  void initState() {
    super.initState();
    _syncReleases();
    _loadCustomers();
  }

  @override
  void didUpdateWidget(WorkItemFilterBar old) {
    super.didUpdateWidget(old);
    _syncReleases();
    if (old.projectId != widget.projectId) _loadCustomers();
  }

  void _loadCustomers() {
    final pid = widget.projectId;
    unawaited(
      getIt<CatalogRepository>().listCustomers(pid).then((res) {
        if (!mounted || widget.projectId != pid) return;
        final list = [
          ...?res.valueOrNull,
        ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        setState(() => _customers = list);
      }),
    );
  }

  void _syncReleases() {
    final cid = filter.componentId;
    if (cid == null || cid == _releasesForComponent) return;
    _releasesForComponent = cid;
    unawaited(
      getIt<CatalogRepository>()
          .listComponentReleases(widget.projectId, cid)
          .then((res) {
            if (!mounted || _releasesForComponent != cid) return;
            setState(() => _componentReleases = res.valueOrNull ?? const []);
          }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    final members = MembersScope.of(context);
    final sortedMembers = members.entries.toList()
      ..sort(
        (a, b) => a.value.displayName.toLowerCase().compareTo(
          b.value.displayName.toLowerCase(),
        ),
      );
    final memberOptions = <_Opt>[
      _Opt('none', t.dashKpiUnassigned),
      for (final e in sortedMembers) _Opt(e.key, e.value.displayName),
    ];

    // Row 1: the high-frequency filters. The universal assignee leads
    // (matches assignee OR QA OR reviewer), then status (board hides it),
    // type, priority, size, label, the overdue toggle and the clear button.
    final row1 = <Widget>[
      if (!_hidden('assignee'))
        _Dropdown(
          hint: t.issueFieldAssignee,
          value: filter.involvedId,
          options: memberOptions,
          enabled: !_locked('assignee'),
          onChanged: (v) => onChanged(filter.copyWith(involvedId: v)),
        ),
      if (widget.showStatus && !_hidden('status'))
        _Dropdown(
          hint: t.issueFieldStatus,
          value: filter.statusId,
          options: _tax(types: widget.statuses),
          enabled: !_locked('status'),
          onChanged: (v) => onChanged(filter.copyWith(statusId: v)),
        ),
      if (!_hidden('type'))
        _Dropdown(
          hint: t.issueFieldType,
          value: filter.typeId,
          options: _tax(types: widget.types),
          enabled: !_locked('type'),
          onChanged: (v) => onChanged(filter.copyWith(typeId: v)),
        ),
      if (!_hidden('priority'))
        _Dropdown(
          hint: t.issueFieldPriority,
          value: filter.priorityId,
          options: _tax(types: widget.priorities),
          enabled: !_locked('priority'),
          onChanged: (v) => onChanged(filter.copyWith(priorityId: v)),
        ),
      if (!_hidden('size'))
        _Dropdown(
          hint: t.detailFieldPoints,
          value: filter.sizeId,
          options: _tax(types: widget.sizes),
          enabled: !_locked('size'),
          onChanged: (v) => onChanged(filter.copyWith(sizeId: v)),
        ),
      if (!_hidden('label'))
        _Dropdown(
          hint: t.issueFieldLabels,
          value: filter.labelId,
          options: [for (final l in widget.labels) _Opt(l.id, l.name)],
          enabled: !_locked('label'),
          onChanged: (v) => onChanged(filter.copyWith(labelId: v)),
        ),
      if (!_hidden('overdue'))
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: FilterChip(
            avatar: const Icon(Icons.error_outline, size: 16),
            label: Text(t.dashKpiOverdue),
            selected: filter.overdueOnly,
            onSelected: _locked('overdue')
                ? null
                : (v) => onChanged(filter.copyWith(overdueOnly: v)),
          ),
        ),
      if (filter.isActive)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: TextButton.icon(
            icon: const Icon(Icons.clear_all, size: 18),
            label: Text(t.actionClearFilters),
            onPressed: () => onChanged(const WorkItemFilter()),
          ),
        ),
    ];

    // Row 2: the longer-tail planning dimensions — component with its
    // dependent release filter, then epic, milestone, category, customer.
    final row2 = <Widget>[
      if (!_hidden('component')) ...[
        _Dropdown(
          hint: t.issueFieldComponents,
          value: filter.componentId,
          options: [for (final c in widget.components) _Opt(c.id, c.name)],
          enabled: !_locked('component'),
          // Changing the component invalidates the dependent release pick.
          onChanged: (v) => onChanged(
            filter.copyWith(componentId: v, releaseId: null),
          ),
        ),
        if (filter.componentId != null)
          _Dropdown(
            hint: t.issueFieldRelease,
            value: filter.releaseId,
            options: [
              _Opt('none', t.issueFieldReleaseNone),
              for (final r in _componentReleases)
                _Opt(r.releaseId, r.releaseName),
            ],
            enabled: !_locked('component'),
            onChanged: (v) => onChanged(filter.copyWith(releaseId: v)),
          ),
      ],
      if (!_hidden('epic'))
        _Dropdown(
          hint: t.detailFieldEpic,
          value: filter.epicId,
          options: [
            _Opt('none', t.backlogNoEpic),
            for (final e in widget.epics)
              _Opt(e.id, 'EPIC-${e.reference} ${e.subject}'),
          ],
          enabled: !_locked('epic'),
          onChanged: (v) => onChanged(filter.copyWith(epicId: v)),
        ),
      if (!_hidden('milestone'))
        _Dropdown(
          hint: t.detailFieldMilestone,
          value: filter.milestoneId,
          options: [
            _Opt('none', t.backlogNoMilestone),
            for (final m in widget.milestones) _Opt(m.id, m.name),
          ],
          enabled: !_locked('milestone'),
          onChanged: (v) => onChanged(filter.copyWith(milestoneId: v)),
        ),
      if (!_hidden('category'))
        _Dropdown(
          hint: t.issueFieldCategory,
          value: filter.category,
          options: [for (final c in _categories) _Opt(c, _humanize(c))],
          enabled: !_locked('category'),
          onChanged: (v) => onChanged(filter.copyWith(category: v)),
        ),
      // A project without customers gets no customer filter: an empty list
      // hides the dropdown (see [_Dropdown]), so no stray "none" option.
      if (!_hidden('customer') && _customers.isNotEmpty)
        _Dropdown(
          hint: t.issueFieldCustomers,
          value: filter.customerId,
          options: [
            _Opt('none', t.filterNoCustomer),
            for (final c in _customers) _Opt(c.id, c.name),
          ],
          enabled: !_locked('customer'),
          onChanged: (v) => onChanged(filter.copyWith(customerId: v)),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: row1,
          ),
          if (row2.isNotEmpty)
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              children: row2,
            ),
        ],
      ),
    );
  }

  List<_Opt> _tax({required List<TaxonomyItem> types}) => [
    for (final item in types)
      _Opt(
        item.id,
        item.emoji.isEmpty ? item.name : '${item.emoji} ${item.name}',
      ),
  ];
}

class _Opt {
  const _Opt(this.id, this.label);
  final String id;
  final String label;
}

class _Dropdown extends StatelessWidget {
  const _Dropdown({
    required this.hint,
    required this.value,
    required this.options,
    required this.onChanged,
    this.enabled = true,
  });

  final String hint;
  final String? value;
  final List<_Opt> options;
  final ValueChanged<String?> onChanged;
  final bool enabled;

  /// Sentinel value for the "clear this filter" menu item. A `PopupMenuButton`
  /// reports a `null` selection as a *dismissal* (it calls `onCanceled`, not
  /// `onSelected`), so the clear item must carry a non-null value; we map it
  /// back to `null` in [_handle].
  static const _clearValue = ' clear';

  void _handle(String? v) => onChanged(v == _clearValue ? null : v);

  @override
  Widget build(BuildContext context) {
    if (options.isEmpty) return const SizedBox.shrink();
    final selectedLabel = value == null
        ? null
        : (options.where((o) => o.id == value).firstOrNull?.label ?? value);
    final active = selectedLabel != null;
    final theme = Theme.of(context);

    // Locked dimension: a disabled chip that only displays its value. We keep
    // it visible even when it has no value so the user sees the constraint.
    if (!enabled) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Chip(
          avatar: const Icon(Icons.lock_outline, size: 14),
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          label: Text(active ? '$hint: $selectedLabel' : hint),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: PopupMenuButton<String?>(
        onSelected: _handle,
        itemBuilder: (_) => [
          // Non-null value so the selection actually fires (see [_clearValue]).
          PopupMenuItem<String?>(value: _clearValue, child: Text('— $hint')),
          for (final o in options)
            PopupMenuItem<String?>(value: o.id, child: Text(o.label)),
        ],
        child: Chip(
          backgroundColor: active ? theme.colorScheme.secondaryContainer : null,
          label: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(active ? '$hint: $selectedLabel' : hint),
              const Icon(Icons.arrow_drop_down, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

String _humanize(String raw) {
  if (raw.isEmpty) return raw;
  final spaced = raw.replaceAll('_', ' ');
  return spaced[0].toUpperCase() + spaced.substring(1);
}
