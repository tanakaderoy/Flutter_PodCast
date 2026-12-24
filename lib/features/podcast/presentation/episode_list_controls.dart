import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:podcast_core/podcast_core.dart';

/// Episode count, search button and sort toggle above a show's episodes, with
/// the search field while it is open (DESIGN_SYSTEM 11.4).
class EpisodeListToolbar extends StatelessWidget {
  const EpisodeListToolbar({
    super.key,
    required this.total,
    required this.matches,
    required this.oldestFirst,
    required this.searchOpen,
    required this.controller,
    required this.onToggleSearch,
    required this.onQueryChanged,
    required this.onToggleSort,
  });

  final int total;

  /// How many of [total] match the query; `null` while there is no query.
  final int? matches;
  final bool oldestFirst;
  final bool searchOpen;
  final TextEditingController controller;
  final VoidCallback onToggleSearch;
  final ValueChanged<String> onQueryChanged;
  final VoidCallback onToggleSort;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.lg, Space.sm, Space.sm, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (searchOpen)
            Padding(
              padding: const EdgeInsets.only(right: Space.sm),
              child: SearchBar(
                controller: controller,
                autoFocus: true,
                hintText: l10n.podcastSearchEpisodes,
                constraints: const BoxConstraints(minHeight: Sizes.minTouch),
                leading: const Icon(Icons.search_rounded),
                textInputAction: TextInputAction.search,
                onChanged: onQueryChanged,
                trailing: [
                  ValueListenableBuilder(
                    valueListenable: controller,
                    builder: (context, value, _) => value.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: l10n.commonClear,
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              controller.clear();
                              onQueryChanged('');
                            },
                          ),
                  ),
                ],
              ),
            ),
          // Wraps under the count at large text sizes.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Semantics(
                  liveRegion: matches != null,
                  child: Text(
                    matches == null
                        ? l10n.podcastEpisodeCount(total)
                        : l10n.podcastEpisodeMatchCount(matches!, total),
                    style: context.text.labelLarge?.copyWith(
                      color: context.colors.onSurfaceVariant,
                    ),
                  ),
                ),
                // Also wraps: both do not fit one line at the largest text.
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    IconButton(
                      tooltip: searchOpen
                          ? l10n.podcastSearchClose
                          : l10n.podcastSearchEpisodes,
                      isSelected: searchOpen,
                      icon: const Icon(Icons.search_rounded),
                      selectedIcon: const Icon(Icons.search_off_rounded),
                      onPressed: onToggleSearch,
                    ),
                    Tooltip(
                      message: l10n.podcastSortTooltip,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(
                            Sizes.minTouch,
                            Sizes.minTouch,
                          ),
                        ),
                        onPressed: onToggleSort,
                        icon: const Icon(Icons.swap_vert_rounded),
                        label: Text(
                          oldestFirst
                              ? l10n.podcastSortOldest
                              : l10n.podcastSortNewest,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Inline, non-blocking notice that the episodes shown are the saved ones
/// because refreshing the feed failed (DESIGN_SYSTEM 8.12).
class RefreshFailedCard extends StatelessWidget {
  const RefreshFailedCard({
    super.key,
    required this.error,
    required this.onRetry,
  });

  final Object error;

  /// `null` while a retry is running.
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.colors;
    final reason = switch (error) {
      final Failure f => failureMessage(l10n, f),
      _ => l10n.errorGenericMessage,
    };
    return Card(
      color: colors.errorContainer,
      margin: const EdgeInsets.symmetric(horizontal: Space.lg),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          Space.lg,
          Space.md,
          Space.sm,
          Space.xs,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // One labelled node: a live region without a label (the card
            // makes its own node) is not announced.
            Semantics(
              container: true,
              liveRegion: true,
              label: [l10n.podcastRefreshFailed, reason].join('\n'),
              child: ExcludeSemantics(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final line in [l10n.podcastRefreshFailed, reason])
                      Text(
                        line,
                        style: context.text.bodyMedium?.copyWith(
                          color: colors.onErrorContainer,
                        ),
                      ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: colors.onErrorContainer,
                  minimumSize: const Size(Sizes.minTouch, Sizes.minTouch),
                ),
                onPressed: onRetry,
                child: Text(l10n.commonRetry),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Shown for a query typed before a long show's text is ready.
class SearchPreparing extends StatelessWidget {
  const SearchPreparing({super.key});

  @override
  Widget build(BuildContext context) {
    final label = context.l10n.podcastSearchPreparing;
    return Semantics(
      container: true,
      liveRegion: true,
      label: label,
      child: ExcludeSemantics(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Column(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: Space.md),
              Text(label, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}
