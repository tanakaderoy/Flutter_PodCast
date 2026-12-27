import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/inbox/data/feed_refresh_controller.dart';
import 'package:pod_cast_app/features/inbox/data/inbox_providers.dart';
import 'package:pod_cast_app/features/inbox/domain/inbox_repository.dart';
import 'package:pod_cast_app/features/inbox/presentation/inbox_episode_row.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_snackbar.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/haptic_controls.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:podcast_core/podcast_core.dart';

/// Episodes of all followed shows, newest first (#9, #66).
class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  Future<void> _pull(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    final summary = await ref.read(feedRefreshProvider.notifier).refresh();
    if (summary.newEpisodes.isEmpty) return;
    showAppSnackBar(
      messenger,
      l10n.inboxNewEpisodesCount(summary.newEpisodes.length),
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return TopLevelScaffold(
      branch: 2,
      title: context.l10n.inboxTitle,
      actions: const [_MarkAllSeenButton()],
      body: (context, controller) => HapticRefreshIndicator(
        onRefresh: () => _pull(context, ref),
        child: _InboxBody(controller: controller),
      ),
    );
  }
}

class _MarkAllSeenButton extends ConsumerWidget {
  const _MarkAllSeenButton();

  static final _log = Logger('InboxScreen');

  Future<void> _markAll(BuildContext context, WidgetRef ref) async {
    final l10n = context.l10n;
    final snack = queueSnackbar(context);
    final inbox = ref.read(inboxRepositoryProvider);
    try {
      final ids = await inbox.markAllSeen();
      snack(l10n.inboxMarkedAllSeen, onUndo: () => inbox.markNew(ids));
    } on Object catch (error, stack) {
      _log.warning('Could not mark all as seen', error, stack);
      snack(l10n.inboxActionFailed);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(newEpisodeCountProvider).value ?? 0;
    return IconButton(
      tooltip: context.l10n.inboxMarkAllSeen,
      icon: const Icon(Icons.done_all_rounded),
      onPressed: count == 0 ? null : () => unawaited(_markAll(context, ref)),
    );
  }
}

class _InboxBody extends ConsumerStatefulWidget {
  const _InboxBody({required this.controller});

  final ScrollController controller;

  @override
  ConsumerState<_InboxBody> createState() => _InboxBodyState();
}

class _InboxBodyState extends ConsumerState<_InboxBody>
    with SingleTickerProviderStateMixin {
  static const _animStorageKey = 'inbox-animated-in';
  static const _entranceDuration = Duration(milliseconds: 580);

  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: _entranceDuration,
  );

  bool _depsInitialized = false;
  bool _sawSkeleton = false;
  bool _hasAnimatedIn = false;
  bool _useEntrance = false;

  /// Whether any list has arrived, so a later load is a change of filter.
  bool _hadData = false;

  /// The rows on screen, kept while a newly picked filter runs its first
  /// query. Never stands in for a result: see `stale` in [build].
  List<InboxItem> _shown = const [];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_depsInitialized) {
      _depsInitialized = true;
      final saved = PageStorage.maybeOf(
        context,
      )?.readState(context, identifier: _animStorageKey) as bool?;
      _hasAnimatedIn = saved ?? false;
      if (_hasAnimatedIn || context.reduceMotion) {
        _entrance.value = 1;
      }
    } else if (context.reduceMotion && _entrance.isAnimating) {
      _entrance.value = 1;
    }
  }

  @override
  void dispose() {
    _entrance.dispose();
    super.dispose();
  }

  void _markAnimatedIn({required bool animate}) {
    if (_hasAnimatedIn) return;
    _hasAnimatedIn = true;
    PageStorage.maybeOf(context)
        ?.writeState(context, true, identifier: _animStorageKey);
    if (animate && !context.reduceMotion) {
      _useEntrance = true;
      unawaited(_entrance.forward());
    } else {
      _entrance.value = 1;
    }
  }

  String _bucketLabel(AppLocalizations l10n, DateBucket bucket) =>
      switch (bucket) {
        DateBucket.today => l10n.inboxDateToday,
        DateBucket.thisWeek => l10n.inboxDateThisWeek,
        DateBucket.earlier => l10n.inboxDateEarlier,
      };

  Widget _emptyForFilter(
    AppLocalizations l10n,
    InboxFilter filter, {
    required VoidCallback showAll,
  }) => switch (filter) {
    InboxFilter.all => EmptyState(
      icon: Icons.inbox_rounded,
      title: l10n.inboxEmptyTitle,
      message: l10n.inboxNoEpisodesMessage,
      celebrate: true,
    ),
    InboxFilter.unplayed => EmptyState(
      icon: Icons.check_circle_outline_rounded,
      title: l10n.inboxUnplayedEmptyTitle,
      message: l10n.inboxUnplayedEmptyMessage,
      actionLabel: l10n.inboxFilterShowAll,
      onAction: showAll,
    ),
    InboxFilter.downloaded => EmptyState(
      icon: Icons.download_for_offline_outlined,
      title: l10n.inboxDownloadedEmptyTitle,
      message: l10n.inboxDownloadedEmptyMessage,
      actionLabel: l10n.inboxFilterShowAll,
      onAction: showAll,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final filter = ref.watch(inboxFilterProvider);
    final inbox = ref.watch(inboxProvider(filter));
    final subscriptions = ref.watch(subscriptionsProvider);
    final refresh = ref.watch(feedRefreshProvider);
    final limit = ref.watch(inboxLimitProvider);
    final now = ref.watch(clockProvider)();
    // The previous filter's rows, until this one answers. An empty result
    // or a failure is its own, and replaces them.
    final stale = !inbox.hasValue && !inbox.hasError && _shown.isNotEmpty;
    final items = inbox.value ?? (stale ? _shown : const <InboxItem>[]);
    _shown = items;
    _hadData = _hadData || inbox.hasValue;

    void retry() => unawaited(ref.read(feedRefreshProvider.notifier).refresh());
    void selectFilter(InboxFilter f) =>
        ref.read(inboxFilterProvider.notifier).select(f);

    var showHeader = false;
    late final List<Widget> Function(double inset) buildBodySlivers;

    if (inbox.hasError && items.isEmpty) {
      // Under a filter the chips stay, to switch back with.
      showHeader = filter != InboxFilter.all;
      buildBodySlivers = (inset) => [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: _fill(
            ErrorState(
              error: inbox.error!,
              onRetry: () => ref.invalidate(inboxProvider(filter)),
            ),
          ),
        ),
      ];
    } else if (!stale &&
        !inbox.hasValue &&
        _hadData &&
        subscriptions.hasValue) {
      // A new filter's first query with no rows to keep: just the chips,
      // with no skeleton flash.
      showHeader = true;
      buildBodySlivers = (inset) => const [];
    } else if ((!inbox.hasValue && !stale) || !subscriptions.hasValue) {
      _sawSkeleton = true;
      buildBodySlivers = (inset) => [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: _skeleton,
        ),
      ];
    } else if (items.isEmpty && subscriptions.requireValue.isEmpty) {
      _markAnimatedIn(animate: false);
      buildBodySlivers = (inset) => [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: _fill(
            EmptyState(
              icon: Icons.inbox_rounded,
              title: l10n.inboxNoShowsTitle,
              message: l10n.inboxEmptyMessage,
              actionLabel: l10n.inboxDiscoverShows,
              onAction: () => context.go(Routes.home),
            ),
          ),
        ),
      ];
    } else if (items.isEmpty &&
        filter == InboxFilter.all &&
        refresh.running &&
        refresh.lastRefreshed == null) {
      _sawSkeleton = true;
      buildBodySlivers = (inset) => [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: _skeleton,
        ),
      ];
    } else if (items.isEmpty &&
        filter == InboxFilter.all &&
        refresh.failure != null) {
      _markAnimatedIn(animate: false);
      buildBodySlivers = (inset) => [
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          sliver: _fill(ErrorState(error: refresh.failure!, onRetry: retry)),
        ),
      ];
    } else {
      showHeader = true;
      if (items.isEmpty) {
        _markAnimatedIn(animate: false);
        buildBodySlivers = (inset) => [
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: inset),
            sliver: _fill(
              _emptyForFilter(
                l10n,
                filter,
                showAll: () => selectFilter(InboxFilter.all),
              ),
            ),
          ),
        ];
      } else {
        _markAnimatedIn(animate: _sawSkeleton);
        final sections = groupByDateBucket(
          items,
          dateOf: (item) => item.episode.publishedAt,
          now: now,
        );
        buildBodySlivers = (inset) {
          final slivers = <Widget>[];
          var startIndex = 0;
          for (final section in sections) {
            final sectionStart = startIndex;
            final sectionItems = section.items;
            slivers.add(
              SliverPadding(
                key: ValueKey(section.bucket),
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    PinnedHeaderSliver(
                      child: _StaggeredEntrance(
                        animation: _entrance,
                        index: sectionStart,
                        enabled: _useEntrance,
                        child: _DateHeader(
                          label: _bucketLabel(l10n, section.bucket),
                        ),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: sectionItems.length,
                      // Keeps a row's state when new episodes push it down.
                      findChildIndexCallback: (key) {
                        final i = sectionItems.indexWhere(
                          (item) => ValueKey(item.episode.id) == key,
                        );
                        return i < 0 ? null : i;
                      },
                      itemBuilder: (context, i) {
                        final item = sectionItems[i];
                        final globalIndex = sectionStart + i;
                        // Kept rows say nothing about where the new
                        // filter's list ends.
                        if (!stale &&
                            globalIndex == items.length - 1 &&
                            items.length == limit) {
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (context.mounted &&
                                ref.read(inboxLimitProvider) == limit) {
                              ref.read(inboxLimitProvider.notifier).more();
                            }
                          });
                        }
                        return _StaggeredEntrance(
                          key: ValueKey(item.episode.id),
                          animation: _entrance,
                          index: globalIndex,
                          enabled: _useEntrance,
                          child: InboxEpisodeRow(item: item),
                        );
                      },
                    ),
                  ],
                ),
              ),
            );
            startIndex += sectionItems.length;
          }
          return slivers;
        };
      }
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = math.max(
          0.0,
          (constraints.maxWidth - Sizes.maxContentWidth) / 2,
        );
        return CustomScrollView(
          controller: widget.controller,
          // Pull to refresh works on short and empty lists too.
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (showHeader) ...[
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverToBoxAdapter(
                  child: _InboxFilterBar(
                    selected: filter,
                    onSelected: selectFilter,
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverToBoxAdapter(
                  child: _RefreshHeader(state: refresh, onRetry: retry),
                ),
              ),
            ],
            ...buildBodySlivers(inset),
            const SliverToBoxAdapter(child: SizedBox(height: Space.xxxl)),
          ],
        );
      },
    );
  }

  static Widget _fill(Widget child) =>
      SliverFillRemaining(hasScrollBody: false, child: child);

  static const Widget _skeleton = SliverToBoxAdapter(
    child: SizedBox(height: 480, child: LoadingSkeleton()),
  );
}

class _InboxFilterBar extends StatelessWidget {
  const _InboxFilterBar({required this.selected, required this.onSelected});

  final InboxFilter selected;
  final ValueChanged<InboxFilter> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    String labelFor(InboxFilter filter) => switch (filter) {
      InboxFilter.all => l10n.inboxFilterAll,
      InboxFilter.unplayed => l10n.inboxFilterUnplayed,
      InboxFilter.downloaded => l10n.inboxFilterDownloaded,
    };
    return SingleChildScrollView(
      key: const PageStorageKey('inbox-filters'),
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(
        Space.lg,
        Space.xs,
        Space.lg,
        Space.sm,
      ),
      child: Row(
        children: [
          for (final filter in InboxFilter.values) ...[
            if (filter != InboxFilter.values.first)
              const SizedBox(width: Space.sm),
            HapticFilterChip(
              label: Text(labelFor(filter)),
              selected: filter == selected,
              onSelected: (_) {
                if (filter == selected) return;
                onSelected(filter);
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _DateHeader extends StatelessWidget {
  const _DateHeader({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      header: true,
      label: label,
      child: Material(
        color: context.colors.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.lg,
            Space.md,
            Space.lg,
            Space.xs,
          ),
          child: SizedBox(
            width: double.infinity,
            child: ExcludeSemantics(
              child: Text(
                label.toUpperCase(),
                style: context.text.labelMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Fades and slides up the first [maxStaggeredItems] items on initial load
/// (DESIGN_SYSTEM 9.5).
class _StaggeredEntrance extends StatefulWidget {
  const _StaggeredEntrance({
    super.key,
    required this.animation,
    required this.index,
    required this.enabled,
    required this.child,
  });

  static const maxStaggeredItems = 8;
  static const _totalMs = 580;
  static const _delayMs = 40;
  static const _itemMs = 300;
  static const _slideOffset = 16.0;

  final Animation<double> animation;
  final int index;
  final bool enabled;
  final Widget child;

  @override
  State<_StaggeredEntrance> createState() => _StaggeredEntranceState();
}

class _StaggeredEntranceState extends State<_StaggeredEntrance> {
  CurvedAnimation? _curved;

  bool get _active =>
      widget.enabled && widget.index < _StaggeredEntrance.maxStaggeredItems;

  void _syncAnimation() {
    _curved?.dispose();
    _curved = null;
    if (!_active) return;
    final start =
        (widget.index * _StaggeredEntrance._delayMs) /
        _StaggeredEntrance._totalMs;
    final end =
        (widget.index * _StaggeredEntrance._delayMs +
            _StaggeredEntrance._itemMs) /
        _StaggeredEntrance._totalMs;
    _curved = CurvedAnimation(
      parent: widget.animation,
      curve: Interval(start, end, curve: Easing.emphasizedDecelerate),
    );
  }

  @override
  void initState() {
    super.initState();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant _StaggeredEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation ||
        oldWidget.index != widget.index ||
        oldWidget.enabled != widget.enabled) {
      _syncAnimation();
    }
  }

  @override
  void dispose() {
    _curved?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Rows that don't animate get the same wrappers: a different tree would
    // drop the row's state when it moves past the first few.
    final curved = _curved ?? kAlwaysCompleteAnimation;
    return FadeTransition(
      opacity: curved,
      child: AnimatedBuilder(
        animation: curved,
        builder: (context, child) => Transform.translate(
          offset: Offset(
            0,
            _StaggeredEntrance._slideOffset * (1 - curved.value),
          ),
          child: child,
        ),
        child: widget.child,
      ),
    );
  }
}

/// When the list was last refreshed, the progress of a running refresh, and
/// a notice when some shows could not be refreshed.
class _RefreshHeader extends StatelessWidget {
  const _RefreshHeader({required this.state, required this.onRetry});

  final FeedRefreshState state;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final muted = context.text.labelMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    final last = state.lastRefreshed?.toLocal();
    final updated = last == null
        ? l10n.inboxNeverRefreshed
        : l10n.inboxLastRefreshed(
            DateFormat.yMMMd(l10n.localeName).add_jm().format(last),
          );
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.lg,
        vertical: Space.sm,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            state.running
                ? l10n.inboxRefreshProgress(state.done, state.total)
                : updated,
            style: muted,
          ),
          if (state.running) ...[
            const SizedBox(height: Space.xs),
            LinearProgressIndicator(
              value: state.total == 0 ? null : state.done / state.total,
              semanticsLabel: l10n.inboxRefreshing,
              semanticsValue: l10n.inboxRefreshProgress(
                state.done,
                state.total,
              ),
            ),
          ] else if (state.failed > 0) ...[
            const SizedBox(height: Space.sm),
            Card(
              margin: EdgeInsets.zero,
              color: context.colors.errorContainer,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.lg,
                  vertical: Space.sm,
                ),
                child: Wrap(
                  spacing: Space.md,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        l10n.inboxRefreshFailed(state.failed),
                        style: context.text.bodyMedium?.copyWith(
                          color: context.colors.onErrorContainer,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        foregroundColor: context.colors.onErrorContainer,
                        minimumSize: const Size(0, Sizes.minTouch),
                      ),
                      child: Text(l10n.commonRetry),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
