import 'dart:async';
import 'dart:isolate';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:podcast_core/podcast_core.dart';

/// Builds [EpisodeSearch.textsOf], at once or later.
typedef SearchTextBuilder = FutureOr<List<String>> Function(
  List<Episode> episodes,
);

/// Above this many characters the work is moved off the UI isolate.
const isolateSearchTextLength = 100000;

/// Short shows are prepared at once, with no progress flash; long ones in an
/// isolate so the UI keeps running.
FutureOr<List<String>> buildSearchTexts(List<Episode> episodes) {
  var length = 0;
  for (final e in episodes) {
    length +=
        e.title.length + e.description.length + (e.contentHtml?.length ?? 0);
  }
  if (length < isolateSearchTextLength) return EpisodeSearch.textsOf(episodes);
  return Isolate.run(() => EpisodeSearch.textsOf(episodes));
}

final searchTextBuilderProvider = Provider<SearchTextBuilder>(
  (ref) => buildSearchTexts,
);
