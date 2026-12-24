import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/presentation/download_button.dart';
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

final _log = Logger('PodcastScreen');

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
  String get _feedUrl => SafeUrl.canonicalFeedUrl(widget.feedUrl);

  @override
  void initState() {
    super.initState();
    final hint = widget.hint;
    if (hint != null && _feedUrl.isNotEmpty) {
      unawaited(
        ref
            .read(podcastRepositoryProvider)
            .ensurePodcast(
              Podcast(
                feedUrl: _feedUrl,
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
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    unawaited(AppHaptics.lightImpact());
    final result = await ref.read(podcastRepositoryProvider).refresh(_feedUrl);
    if (!mounted) return;
    if (result case Err(:final failure)) {
      showAppSnackBar(
        messenger,
        failureMessage(l10n, failure),
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final feedUrl = _feedUrl;
    if (feedUrl.isEmpty) {
      return Scaffold(
        appBar: AppBar(),
        body: EmptyState(
          icon: Icons.podcasts_rounded,
          title: context.l10n.podcastInvalidUrlTitle,
          message: context.l10n.podcastInvalidUrlMessage,
        ),
      );
    }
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

class _Header extends ConsumerStatefulWidget {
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

  @override
  ConsumerState<_Header> createState() => _HeaderState();
}

class _HeaderState extends ConsumerState<_Header> {
  bool _busy = false;

  /// Offers to delete the show's downloads; `false` when there are none or
  /// the user keeps them, `null` when the unfollow is cancelled.
  Future<bool?> _askDeleteDownloads() async {
    final count = await ref
        .read(downloadRepositoryProvider)
        .downloadCountForFeed(widget.feedUrl);
    if (count == 0) return false;
    if (!mounted) return null;
    final l10n = context.l10n;
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(l10n.unfollowDownloadsTitle),
        content: Text(l10n.unfollowDownloadsMessage(count)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(l10n.settingsCancelAction),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.unfollowDownloadsKeep),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.unfollowDownloadsDelete),
          ),
        ],
      ),
    );
  }

  Future<void> _toggle(bool subscribed) async {
    if (_busy) return;
    setState(() => _busy = true);
    final library = ref.read(libraryControllerProvider);
    final messenger = ScaffoldMessenger.of(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    final bottomOffset = AppSnackBarScope.readBottomOffset(context);
    final l10n = context.l10n;
    try {
      if (subscribed) {
        unawaited(AppHaptics.lightImpact());
        final deleteDownloads = await _askDeleteDownloads();
        if (deleteDownloads == null) return;
        await library.unsubscribe(widget.feedUrl);
        if (deleteDownloads) {
          await ref
              .read(downloadManagerProvider)
              .removeForPodcast(widget.feedUrl);
        }
      } else {
        unawaited(AppHaptics.mediumImpact());
        await library.subscribe(widget.podcast);
        showAppSnackBar(
          messenger,
          l10n.podcastFollowingSnack(widget.podcast.title),
          accessible: accessible,
          bottomOffset: bottomOffset,
        );
      }
    } on Object catch (e) {
      _log.warning('Could not update subscription for ${widget.feedUrl}', e);
      showAppSnackBar(
        messenger,
        l10n.podcastSubscribeFailed,
        accessible: accessible,
        bottomOffset: bottomOffset,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscribed =
        ref.watch(isSubscribedProvider(widget.feedUrl)).value ?? false;
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(1.0) > 1.3;
    final stackHeader = width < 380 || largeText;
    final artworkLabel = widget.title.trim().isEmpty
        ? null
        : context.l10n.artworkSemanticLabel(widget.title);
    final artwork = ArtworkImage(
      url: widget.artworkUrl,
      size: Sizes.artDetail,
      semanticLabel: artworkLabel,
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(
            widget.title,
            style: context.text.headlineSmall,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        const SizedBox(height: Space.xs),
        Text(
          widget.author,
          style: context.text.bodyMedium?.copyWith(
            color: context.colors.onSurfaceVariant,
          ),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (stackHeader) ...[
            artwork,
            const SizedBox(height: Space.md),
            info,
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                artwork,
                const SizedBox(width: Space.lg),
                Expanded(child: info),
              ],
            ),
          const SizedBox(height: Space.lg),
          SubscribeButton(
            subscribed: subscribed,
            onPressed: widget.title.isEmpty || _busy
                ? null
                : () => _toggle(subscribed),
          ),
          if (widget.description.isNotEmpty) ...[
            const SizedBox(height: Space.lg),
            _ExpandableText(text: widget.description),
          ],
          if (widget.websiteUrl case final url?)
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
    final style = context.text.bodyMedium;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, c) {
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 3,
        )..layout(maxWidth: c.maxWidth);
        final overflows = painter.didExceedMaxLines;
        painter.dispose();

        final textWidget = AnimatedSize(
          duration: context.motion(Durations.medium2),
          curve: Curves.easeInOutCubicEmphasized,
          alignment: Alignment.topCenter,
          child: Text(
            widget.text,
            maxLines: _expanded ? null : 3,
            overflow: _expanded ? TextOverflow.visible : TextOverflow.ellipsis,
            style: style,
          ),
        );

        if (!overflows && !_expanded) return textWidget;
        return Semantics(
          button: true,
          expanded: _expanded,
          child: InkWell(
            borderRadius: BorderRadius.circular(Radii.sm),
            onTap: () => setState(() => _expanded = !_expanded),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.minTouch),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  textWidget,
                  const SizedBox(height: Space.xs),
                  Text(
                    _expanded
                        ? l10n.podcastDescriptionLess
                        : l10n.podcastDescriptionMore,
                    style: context.text.labelLarge?.copyWith(
                      color: context.colors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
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
      trailing: DownloadButton(episode: e),
    );
  }
}
