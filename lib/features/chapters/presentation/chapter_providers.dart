import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/features/chapters/data/chapters_providers.dart';
import 'package:pod_cast_app/features/player/presentation/player_providers.dart';
import 'package:podcast_core/podcast_core.dart';

/// The chapter file of the loaded episode, or `null` if it has none.
final nowPlayingChapterSourceProvider = Provider.autoDispose<ChapterSource?>((
  ref,
) {
  final (id, url) = ref.watch(
    nowPlayingProvider.select(
      (n) => (n.value?.episode.id, n.value?.episode.chaptersUrl),
    ),
  );
  return id == null || url == null || url.isEmpty
      ? null
      : (episodeId: id, url: url);
});

/// The loaded episode's chapters once they are here.
final nowPlayingChapterListProvider = Provider.autoDispose<ChapterList?>((ref) {
  final source = ref.watch(nowPlayingChapterSourceProvider);
  if (source == null) return null;
  return switch (ref.watch(chaptersProvider(source)).value) {
    Ok(:final value) => value,
    _ => null,
  };
});

/// What the player shows for the current position.
typedef CurrentChapter = ({
  /// Title of the active chapter, silent (`toc: false`) ones included.
  String? title,
  String? imageUrl,

  /// The listed chapter to highlight.
  Chapter? listed,
  bool hasPrevious,
  bool hasNext,
});

CurrentChapter chapterStateAt(ChapterList list, Duration position) {
  final active = list.chapterAt(position);
  final listed = list.chapterAt(position, tocOnly: true);
  final title = active?.title ?? '';
  final listedTitle = listed?.title ?? '';
  return (
    title: title.isNotEmpty
        ? title
        : listedTitle.isNotEmpty
        ? listedTitle
        : null,
    imageUrl: active?.imageUrl ?? listed?.imageUrl,
    listed: listed,
    hasPrevious: list.previousChapter(position) != null,
    hasNext: list.nextChapter(position) != null,
  );
}

/// Rebuilds its listeners when the chapter changes, not on every tick.
final currentChapterProvider = Provider.autoDispose<CurrentChapter?>((ref) {
  final list = ref.watch(nowPlayingChapterListProvider);
  if (list == null) return null;
  final position =
      ref.watch(positionProvider).value ??
      ref.watch(playerSnapshotProvider.select((s) => s.value?.position)) ??
      Duration.zero;
  return chapterStateAt(list, position);
});
