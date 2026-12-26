import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/layout/window_layout.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/core/theme/typography.dart';
import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:pod_cast_app/ui/components/artwork_image.dart';
import 'package:podcast_core/podcast_core.dart';

const _artSize = 40.0;

/// Opens the chapter list of the loaded episode.
void openChapterList(BuildContext context) {
  unawaited(
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchorPoint,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      constraints: const BoxConstraints(maxWidth: 640),
      builder: (context) => const ChapterListSheet(),
    ),
  );
}

/// The listed chapters; the current one is highlighted and a tap seeks.
class ChapterListSheet extends ConsumerWidget {
  const ChapterListSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final chapters =
        ref.watch(nowPlayingChapterListProvider)?.tocChapters ??
        const <Chapter>[];
    final current = ref.watch(currentChapterProvider.select((c) => c?.listed));
    final total = ref.watch(playingDurationProvider);
    final hasArt = chapters.any((c) => c.imageUrl != null);
    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                0,
                Space.lg,
                Space.sm,
              ),
              child: Semantics(
                header: true,
                child: Text(
                  l10n.chaptersTitle,
                  style: context.text.titleMedium,
                ),
              ),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: chapters.length,
                itemBuilder: (context, i) {
                  final chapter = chapters[i];
                  final end =
                      chapter.end ??
                      (i + 1 < chapters.length ? chapters[i + 1].start : total);
                  final length = end == null ? null : end - chapter.start;
                  return _ChapterRow(
                    chapter: chapter,
                    number: i + 1,
                    length: length != null && length > Duration.zero
                        ? length
                        : null,
                    selected: chapter == current,
                    showArt: hasArt,
                    enabled: startsWithin(chapter, total),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChapterRow extends ConsumerWidget {
  const _ChapterRow({
    required this.chapter,
    required this.number,
    required this.length,
    required this.selected,
    required this.showArt,
    required this.enabled,
  });

  final Chapter chapter;
  final int number;
  final Duration? length;
  final bool selected;
  final bool showArt;

  /// Off for a chapter that starts after the audio ends.
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final length = this.length;
    final title = chapter.title.isEmpty
        ? context.l10n.chapterNumbered(number)
        : chapter.title;
    final time = [
      formatClock(chapter.start),
      if (length != null) formatMinutes(context.l10n, length),
    ].join(' · ');
    return AnimatedContainer(
      duration: context.motion(Durations.medium2),
      color: selected
          ? colors.secondaryContainer
          : colors.secondaryContainer.withValues(alpha: 0),
      child: Material(
        type: MaterialType.transparency,
        child: ListTile(
          enabled: enabled,
          selected: selected,
          selectedColor: colors.onSecondaryContainer,
          leading: showArt
              ? ArtworkImage(url: chapter.imageUrl, size: _artSize)
              : null,
          title: Text(title),
          subtitle: Text(time, style: const TextStyle(fontFeatures: tabular)),
          onTap: () {
            unawaited(AppHaptics.selectionClick());
            unawaited(
              ref.read(playerControllerProvider.notifier).seekTo(chapter.start),
            );
          },
        ),
      ),
    );
  }
}
