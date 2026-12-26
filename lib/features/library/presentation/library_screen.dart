import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/presentation/opml_actions.dart';
import 'package:pod_cast_app/features/queue/presentation/queue_screen.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';

/// Followed shows (#4 adds sorting, downloads and history tabs).
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subs = ref.watch(subscriptionsProvider);
    final unplayed = ref.watch(unplayedCountsProvider).value ?? const {};
    return TopLevelScaffold(
      branch: 3,
      title: context.l10n.libraryTitle,
      actions: [
        IconButton(
          tooltip: context.l10n.queueTitle,
          icon: const Icon(Icons.queue_music_rounded),
          constraints: const BoxConstraints(
            minWidth: Sizes.minTouch,
            minHeight: Sizes.minTouch,
          ),
          onPressed: () => openQueue(context),
        ),
        IconButton(
          tooltip: context.l10n.downloadsTitle,
          icon: const Icon(Icons.download_for_offline_outlined),
          constraints: const BoxConstraints(
            minWidth: Sizes.minTouch,
            minHeight: Sizes.minTouch,
          ),
          onPressed: () => context.push(Routes.downloads),
        ),
      ],
      body: (context, controller) => AsyncValueView(
        value: subs,
        onRetry: () => ref.invalidate(subscriptionsProvider),
        data: (podcasts) => podcasts.isEmpty
            ? EmptyState(
                icon: Icons.library_music_rounded,
                title: context.l10n.libraryEmptyTitle,
                message: context.l10n.libraryEmptyMessage,
                actionLabel: context.l10n.libraryEmptyAction,
                onAction: () => context.go(Routes.home),
                secondaryActionLabel: context.l10n.libraryImportOpml,
                onSecondaryAction: () =>
                    unawaited(importOpmlWithUi(context, ref)),
              )
            : LayoutBuilder(
                builder: (context, c) => GridView.builder(
                  controller: controller,
                  padding: const EdgeInsets.all(Space.lg),
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                    mainAxisSpacing: Space.lg,
                    crossAxisSpacing: Space.lg,
                    mainAxisExtent: PodcastCard.gridMainAxisExtent(
                      context: context,
                      maxWidth: c.maxWidth,
                      horizontalPadding: Space.lg,
                      crossAxisSpacing: Space.lg,
                      maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                    ),
                  ),
                  itemCount: podcasts.length,
                  itemBuilder: (context, i) {
                    final p = podcasts[i];
                    return LayoutBuilder(
                      builder: (context, tileConstraints) => PodcastCard(
                        width: tileConstraints.maxWidth,
                        title: p.title,
                        author: p.author,
                        artworkUrl: p.artworkUrl,
                        subscribed: true,
                        unplayedCount: unplayed[p.feedUrl] ?? 0,
                        onTap: () => openDetail(
                          context,
                          Routes.podcast(
                            p.feedUrl,
                            itunesId: p.itunesId,
                            base: Routes.branchOf(context),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
    );
  }
}
