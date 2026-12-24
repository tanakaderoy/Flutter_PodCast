import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/player/presentation/play_actions.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/podcast/domain/podcast_repository.dart';
import 'package:pod_cast_app/features/podcast/presentation/episode_actions.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:pod_cast_app/ui/components/empty_state.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:pod_cast_app/ui/components/error_state.dart';
import 'package:pod_cast_app/ui/components/skeleton.dart';
import 'package:pod_cast_app/ui/components/subscribe_button.dart';
import 'package:podcast_core/podcast_core.dart';

/// Podcast detail (#3): header, description and episode list.
class PodcastScreen extends ConsumerStatefulWidget {
  const PodcastScreen({super.key, required this.feedUrl, this.hint});

  final String feedUrl;

  /// Search/chart row used to render the header before the feed loads.
  final PodcastSearchResult? hint;

  @override
  ConsumerState<PodcastScreen> createState() => _PodcastScreenState();
}

class _PodcastScreenState extends ConsumerState<PodcastScreen> {
  @override
  void initState() {
    super.initState();
    final hint = widget.hint;
    if (hint != null) {
      unawaited(
        ref
            .read(podcastRepositoryProvider)
            .ensurePodcast(
              Podcast(
                feedUrl: widget.feedUrl,
                itunesId: hint.itunesId,
                title: hint.title,
                author: hint.author,
                artworkUrl: hint.artworkUrl,
              ),
            ),
      );
    }
  }

  Future<void> _pullToRefresh() async {
    unawaited(AppHaptics.lightImpact());
    final result = await ref
        .read(podcastRepositoryProvider)
        .refresh(widget.feedUrl);
    if (!mounted) return;
    if (result case Err(:final failure)) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(failureMessage(context.l10n, failure))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedUrl = widget.feedUrl;
    final podcast = ref.watch(podcastProvider(feedUrl)).value;
    final episodes = ref.watch(episodesProvider(feedUrl));
    final refresh = ref.watch(refreshOnOpenProvider(feedUrl));
    final hint = widget.hint;
    final title = podcast?.title ?? hint?.title ?? '';
    final author = podcast?.author ?? hint?.author ?? '';
    final artwork = podcast?.artworkUrl ?? hint?.artworkUrl;
    final list = episodes.value ?? const <EpisodeWithState>[];

    final Widget body;
    if (list.isNotEmpty) {
      body = SliverList.builder(
        itemCount: list.length,
        itemBuilder: (context, i) => EpisodeListItem(item: list[i]),
      );
    } else if (refresh.hasError) {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: ErrorState(
          error: refresh.error!,
          onRetry: () => ref.invalidate(refreshOnOpenProvider(feedUrl)),
        ),
      );
    } else if (refresh.isLoading || episodes.isLoading) {
      body = const SliverToBoxAdapter(
        child: SizedBox(height: 480, child: LoadingSkeleton()),
      );
    } else {
      body = SliverFillRemaining(
        hasScrollBody: false,
        child: EmptyState(
          icon: Icons.podcasts_rounded,
          title: context.l10n.podcastNoEpisodesTitle,
          message: context.l10n.podcastNoEpisodesMessage,
        ),
      );
    }

    return Scaffold(
      body: RefreshIndicator(
        onRefresh: _pullToRefresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverAppBar(
              pinned: true,
              title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            SliverToBoxAdapter(
              child: _Header(
                feedUrl: feedUrl,
                podcast:
                    podcast ??
                    Podcast(
                      feedUrl: feedUrl,
                      title: title,
                      author: author,
                      artworkUrl: artwork,
                      itunesId: hint?.itunesId,
                    ),
                title: title,
                author: author,
                artworkUrl: artwork,
                description: podcast?.description ?? '',
                websiteUrl: podcast?.websiteUrl,
              ),
            ),
            body,
            const SliverToBoxAdapter(child: SizedBox(height: Space.xxxl)),
          ],
        ),
      ),
    );
  }
}

class _Header extends ConsumerWidget {
  const _Header({
    required this.feedUrl,
    required this.podcast,
    required this.title,
    required this.author,
    required this.artworkUrl,
    required this.description,
    required this.websiteUrl,
  });

  final String feedUrl;
  final Podcast podcast;
  final String title;
  final String author;
  final String? artworkUrl;
  final String description;
  final String? websiteUrl;

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    bool subscribed,
  ) async {
    final library = ref.read(libraryControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    if (subscribed) {
      unawaited(AppHaptics.lightImpact());
      await library.unsubscribe(feedUrl);
    } else {
      unawaited(AppHaptics.mediumImpact());
      await library.subscribe(podcast);
      messenger.showSnackBar(
        SnackBar(content: Text(l10n.podcastFollowingSnack(podcast.title))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subscribed = ref.watch(isSubscribedProvider(feedUrl)).value ?? false;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              ArtworkImage(
                url: artworkUrl,
                size: Sizes.artDetail,
                semanticLabel: context.l10n.artworkSemanticLabel(title),
              ),
              const SizedBox(width: Space.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.text.headlineSmall,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: Space.xs),
                    Text(
                      author,
                      style: context.text.bodyMedium?.copyWith(
                        color: context.colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.lg),
          SubscribeButton(
            subscribed: subscribed,
            onPressed: title.isEmpty
                ? null
                : () => _toggle(context, ref, subscribed),
          ),
          if (description.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            _ExpandableText(text: description),
          ],
          if (websiteUrl case final url?)
            TextButton.icon(
              onPressed: () => openExternalLink(context, url),
              icon: const Icon(Icons.open_in_new_rounded),
              label: Text(context.l10n.podcastWebsite),
            ),
        ],
      ),
    );
  }
}

class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text});

  final String text;

  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => setState(() => _expanded = !_expanded),
      child: AnimatedSize(
        duration: context.motion(Durations.medium2),
        curve: Curves.easeInOutCubicEmphasized,
        alignment: Alignment.topCenter,
        child: Text(
          widget.text,
          maxLines: _expanded ? null : 3,
          overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
          style: context.text.bodyMedium,
        ),
      ),
    );
  }
}

/// Row wired to navigation; playback is wired by the player feature.
class EpisodeListItem extends ConsumerWidget {
  const EpisodeListItem({super.key, required this.item, this.showArtwork});

  final EpisodeWithState item;
  final String? showArtwork;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = item.episode;
    final s = item.state;
    final status = ref.watch(episodePlayStatusProvider(e.id));
    return EpisodeRow(
      title: e.title,
      description: e.description,
      publishedAt: e.publishedAt,
      duration: e.duration ?? s?.duration,
      position: s?.position,
      status: s?.played == true && status == EpisodePlayStatus.idle
          ? EpisodePlayStatus.played
          : status,
      artworkUrl: showArtwork,
      onTap: () =>
          context.push(Routes.episode(e.id, base: Routes.branchOf(context))),
      onPlay: () => togglePlayback(context, ref, e.id),
    );
  }
}
