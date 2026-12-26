import 'package:podcast_core/podcast_core.dart';

/// An episode's chapters, kept on the device once fetched.
abstract interface class ChaptersRepository {
  /// The chapters published at [url] for [episodeId]. A saved copy comes at
  /// once; an old one is then fetched again, and replaced if that succeeds.
  Stream<Result<ChapterList>> chapters(String episodeId, String url);
}
