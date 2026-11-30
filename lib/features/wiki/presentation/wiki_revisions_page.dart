import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intellipilot/app/di/injection.dart';
import 'package:intellipilot/app/router/app_router.dart';
import 'package:intellipilot/core/ui/breadcrumb_bar.dart';
import 'package:intellipilot/core/ui/timestamps.dart';
import 'package:intellipilot/features/wiki/data/dtos/wiki_dtos.dart';
import 'package:intellipilot/features/wiki/domain/wiki_repository.dart';
import 'package:intellipilot/features/wiki/presentation/cubits/wiki_page_cubit.dart';
import 'package:intellipilot/features/wiki/presentation/cubits/wiki_revisions_cubit.dart';
import 'package:intellipilot/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class WikiRevisionsPage extends StatelessWidget {
  const WikiRevisionsPage({
    required this.projectId,
    required this.pageId,
    super.key,
  });
  final String projectId;
  final String pageId;

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider<WikiPageCubit>(
          create: (_) {
            final c = WikiPageCubit(
              repo: getIt<WikiRepository>(),
              projectId: projectId,
              pageId: pageId,
            );
            unawaited(c.load());
            return c;
          },
        ),
        BlocProvider<WikiRevisionsCubit>(
          create: (_) {
            final c = WikiRevisionsCubit(
              repo: getIt<WikiRepository>(),
              projectId: projectId,
              pageId: pageId,
            );
            unawaited(c.load());
            return c;
          },
        ),
      ],
      child: _View(projectId: projectId),
    );
  }
}

class _View extends StatelessWidget {
  const _View({required this.projectId});
  final String projectId;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: BlocBuilder<WikiPageCubit, WikiPageState>(
          builder: (_, s) {
            final pageTitle = s is WikiPageLoaded ? s.page.title : '…';
            return ProjectSectionBreadcrumb(
              projectId: projectId,
              currentLabel: t.railWiki,
              sectionRoute: Routes.projectWikiFor(projectId),
              extraCrumbs: [
                Crumb(label: pageTitle),
                Crumb(label: t.wikiRevisionsTitle),
              ],
            );
          },
        ),
      ),
      body: BlocBuilder<WikiRevisionsCubit, WikiRevisionsState>(
        builder: (context, state) {
          if (state is WikiRevisionsLoading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (state is WikiRevisionsFailed) {
            return Center(child: Text(t.wikiRevisionsLoadFailed));
          }
          if (state is! WikiRevisionsLoaded) return const SizedBox.shrink();
          return Row(
            children: [
              SizedBox(
                width: 260,
                child: ListView.builder(
                  itemCount: state.revisions.length,
                  itemBuilder: (context, i) {
                    final rev = state.revisions[i];
                    final selected = state.selectedRev == rev.rev;
                    return ListTile(
                      selected: selected,
                      dense: true,
                      title: Text('r${rev.rev} · ${rev.title}'),
                      subtitle: Text(formatTimestamp(context, rev.createdAt)),
                      onTap: () =>
                          context.read<WikiRevisionsCubit>().select(rev.rev),
                    );
                  },
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: _Detail(state: state)),
            ],
          );
        },
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.state});
  final WikiRevisionsLoaded state;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    if (state.busy) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.selectedRev == null) {
      return Center(child: Text(t.wikiRevisionsPickHint));
    }
    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TabBar(
                  tabs: [
                    Tab(text: t.wikiRevisionTabSnapshot),
                    Tab(text: t.wikiRevisionTabDiff),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.restore),
                onPressed: () => _restore(context),
                label: Text(t.wikiRevisionRestore),
              ),
              const SizedBox(width: 16),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: SelectableText(
                    state.selectedBody ?? '',
                    style: const TextStyle(fontFamily: 'monospace'),
                  ),
                ),
                _DiffView(diff: state.diff),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _restore(BuildContext context) async {
    final t = AppLocalizations.of(context);
    final pageCubit = context.read<WikiPageCubit>();
    final rev = state.selectedRev;
    if (rev == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t.wikiRestoreTitle),
        content: Text(t.wikiRestoreConfirm(rev)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(t.actionCancel),
          ),
          FilledButton.tonal(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(t.wikiRevisionRestore),
          ),
        ],
      ),
    );
    if (!(ok ?? false)) return;
    await pageCubit.restoreRevision(rev);
  }
}

class _DiffView extends StatelessWidget {
  const _DiffView({this.diff});
  final WikiDiff? diff;

  @override
  Widget build(BuildContext context) {
    final t = AppLocalizations.of(context);
    if (diff == null) {
      return Center(child: Text(t.wikiDiffEmpty));
    }
    final lines = diff!.diff.split('\n');
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: lines.length,
      itemBuilder: (context, i) {
        final line = lines[i];
        Color? bg;
        if (line.startsWith('+') && !line.startsWith('+++')) {
          bg = Colors.green.withValues(alpha: 0.15);
        } else if (line.startsWith('-') && !line.startsWith('---')) {
          bg = Colors.red.withValues(alpha: 0.15);
        } else if (line.startsWith('@@')) {
          bg = Theme.of(context).colorScheme.surfaceContainerHighest;
        }
        return Container(
          color: bg,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SelectableText(
            line,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        );
      },
    );
  }
}
