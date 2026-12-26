import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/theme/pod_colors.dart';
import 'package:pod_cast_app/core/theme/tokens.dart';
import 'package:pod_cast_app/features/chapters/data/chapters_providers.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_list_sheet.dart';
import 'package:pod_cast_app/features/chapters/presentation/chapter_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// The current chapter between previous and next, on Now Playing. Tapping the
/// title lists the chapters. Takes no space for an episode without chapters.
class ChapterBar extends ConsumerWidget {
  const ChapterBar({super.key, this.padding = EdgeInsets.zero});

  /// Space around the bar, applied only when it shows.
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(nowPlayingChapterSourceProvider);
    if (source == null) return const SizedBox.shrink();
    final chapters = ref.watch(chaptersProvider(source));
    final result = chapters.value;
    final Widget child;
    if (result == null || (chapters.isLoading && result is Err)) {
      child = chapters.hasError && !chapters.isLoading
          ? _Failed(source: source)
          : _Message(context.l10n.chaptersLoading);
    } else {
      switch (result) {
        case Err():
          child = _Failed(source: source);
        case Ok(:final value):
          if (value.tocChapters.isEmpty &&
              !value.chapters.any((c) => c.title.isNotEmpty)) {
            return const SizedBox.shrink();
          }
          child = _Controls(list: value);
      }
    }
    return Padding(
      padding: padding,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Sizes.minTouch),
        child: child,
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: context.text.labelLarge?.copyWith(
        color: context.colors.onSurfaceVariant,
      ),
    ),
  );
}

class _Failed extends ConsumerWidget {
  const _Failed({required this.source});

  final ChapterSource source;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: Space.sm,
    children: [
      Text(
        context.l10n.chaptersLoadFailed,
        style: context.text.labelLarge?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      TextButton(
        onPressed: () => ref.invalidate(chaptersProvider(source)),
        child: Text(context.l10n.commonRetry),
      ),
    ],
  );
}

class _Controls extends ConsumerWidget {
  const _Controls({required this.list});

  final ChapterList list;

  /// Read at the press, so it is where playback is now.
  Duration _position(WidgetRef ref) =>
      ref.read(positionProvider).value ??
      ref.read(playerSnapshotProvider).value?.position ??
      Duration.zero;

  void _seek(WidgetRef ref, Chapter? chapter) {
    if (chapter == null) return;
    unawaited(AppHaptics.selectionClick());
    unawaited(
      ref.read(playerControllerProvider.notifier).seekTo(chapter.start),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final current = ref.watch(currentChapterProvider);
    final listed = list.tocChapters.isNotEmpty;
    final title = current?.title ?? (listed ? l10n.chaptersTitle : '');
    final label = AnimatedSwitcher(
      duration: context.motion(Durations.short4),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: context.reduceMotion
            ? child
            : SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.3),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
      ),
      child: Text(
        title,
        key: ValueKey(title),
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: context.text.labelLarge?.copyWith(color: context.colors.primary),
      ),
    );
    return Row(
      children: [
        if (listed)
          IconButton(
            tooltip: l10n.chaptersPrevious,
            icon: const Icon(Icons.skip_previous_rounded),
            onPressed: current?.hasPrevious ?? false
                ? () => _seek(ref, list.previousChapter(_position(ref)))
                : null,
          ),
        Expanded(
          child: listed
              ? Tooltip(
                  message: l10n.chaptersShowList,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(Radii.md),
                    onTap: () => openChapterList(context),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: Sizes.minTouch,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.format_list_bulleted_rounded),
                          const SizedBox(width: Space.sm),
                          Flexible(child: label),
                        ],
                      ),
                    ),
                  ),
                )
              : label,
        ),
        if (listed)
          IconButton(
            tooltip: l10n.chaptersNext,
            icon: const Icon(Icons.skip_next_rounded),
            onPressed: current?.hasNext ?? false
                ? () => _seek(ref, list.nextChapter(_position(ref)))
                : null,
          ),
      ],
    );
  }
}
