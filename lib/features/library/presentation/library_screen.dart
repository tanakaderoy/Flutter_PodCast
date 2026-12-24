import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/async_value_view.dart';
import 'package:pod_cast_app/core/widgets/top_level_scaffold.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/podcast_card.dart';

/// Followed shows (#4 adds sorting, downloads and history tabs).
class LibraryScreen extends ConsumerWidget {
  const LibraryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subs = ref.watch(subscriptionsProvider);
    return TopLevelScaffold(
      branch: 3,
      title: 'Library',
      body: (context, controller) => AsyncValueView(
        value: subs,
        onRetry: () => ref.invalidate(subscriptionsProvider),
        data: (podcasts) => podcasts.isEmpty
            ? EmptyState(
                icon: Icons.library_music_rounded,
                title: 'No shows yet',
                message: 'Follow a podcast and it will show up here.',
                actionLabel: 'Discover podcasts',
                onAction: () => context.go(Routes.home),
              )
            : GridView.builder(
                controller: controller,
                padding: const EdgeInsets.all(Space.lg),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: Sizes.artCardMedium + Space.lg,
                  mainAxisSpacing: Space.lg,
                  crossAxisSpacing: Space.lg,
                  childAspectRatio: 0.66,
                ),
                itemCount: podcasts.length,
                itemBuilder: (context, i) {
                  final p = podcasts[i];
                  return LayoutBuilder(
                    builder: (context, c) => PodcastCard(
                      width: c.maxWidth,
                      title: p.title,
                      author: p.author,
                      artworkUrl: p.artworkUrl,
                      subscribed: true,
                      onTap: () => context.push(
                        Routes.podcast(p.feedUrl, itunesId: p.itunesId),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}
