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
import 'package:pod_cast_app/ui/components/skeleton.dart';

/// Episodes of all followed shows, newest first (#9).
class InboxScreen extends ConsumerWidget {
  const InboxScreen({super.key});

  Future<void> _pull(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    unawaited(AppHaptics.lightImpact());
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
      body: (context, controller) => RefreshIndicator(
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

class _InboxBody extends ConsumerWidget {
  const _InboxBody({required this.controller});

  final ScrollController controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final inbox = ref.watch(inboxProvider);
    final subscriptions = ref.watch(subscriptionsProvider);
    final refresh = ref.watch(feedRefreshProvider);
    final limit = ref.watch(inboxLimitProvider);
    final items = inbox.value ?? const <InboxItem>[];

    void retry() => unawaited(ref.read(feedRefreshProvider.notifier).refresh());

    final Widget content;
    var header = false;
    if (items.isNotEmpty) {
      header = true;
      content = SliverList.builder(
        itemCount: items.length,
        // Keeps a row's state when new episodes push it down.
        findChildIndexCallback: (key) {
          final i = items.indexWhere(
            (item) => ValueKey(item.episode.id) == key,
          );
          return i < 0 ? null : i;
        },
        itemBuilder: (context, i) {
          if (i == items.length - 1 && items.length == limit) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (context.mounted && ref.read(inboxLimitProvider) == limit) {
                ref.read(inboxLimitProvider.notifier).more();
              }
            });
          }
          return InboxEpisodeRow(
            key: ValueKey(items[i].episode.id),
            item: items[i],
          );
        },
      );
    } else if (inbox.hasError) {
      content = _fill(
        ErrorState(
          error: inbox.error!,
          onRetry: () => ref.invalidate(inboxProvider),
        ),
      );
    } else if (!inbox.hasValue || !subscriptions.hasValue) {
      content = _skeleton;
    } else if (subscriptions.requireValue.isEmpty) {
      content = _fill(
        EmptyState(
          icon: Icons.inbox_rounded,
          title: l10n.inboxNoShowsTitle,
          message: l10n.inboxEmptyMessage,
          actionLabel: l10n.inboxDiscoverShows,
          onAction: () => context.go(Routes.home),
        ),
      );
    } else if (refresh.running && refresh.lastRefreshed == null) {
      content = _skeleton;
    } else if (refresh.failure != null) {
      content = _fill(ErrorState(error: refresh.failure!, onRetry: retry));
    } else {
      header = true;
      content = _fill(
        EmptyState(
          icon: Icons.inbox_rounded,
          title: l10n.inboxEmptyTitle,
          message: l10n.inboxNoEpisodesMessage,
          celebrate: true,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = math.max(
          0.0,
          (constraints.maxWidth - Sizes.maxContentWidth) / 2,
        );
        return CustomScrollView(
          controller: controller,
          // Pull to refresh works on short and empty lists too.
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (header)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: inset),
                sliver: SliverToBoxAdapter(
                  child: _RefreshHeader(state: refresh, onRetry: retry),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: inset),
              sliver: content,
            ),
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
