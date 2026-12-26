import 'package:podcast_core/podcast_core.dart';

/// An episode's chapters, kept on the device once fetched.
abstract interface class ChaptersRepository {
  /// The chapters published at [url] for [episodeId]. A saved copy is used
  /// while it is recent, and whenever the file cannot be fetched again.
  Future<Result<ChapterList>> chapters(String episodeId, String url);
}
