import 'package:podcast_core/podcast_core.dart';

/// Platform file-picker and share-sheet boundary for OPML import and export.
abstract interface class OpmlFileGateway {
  /// Opens a file picker and returns the decoded file text, or `null` when
  /// the user cancels.
  ///
  /// Returns [ResponseTooLargeFailure] if the selected file exceeds the size
  /// limit.
  Future<Result<String>?> pickOpmlContent();

  /// Shares [xml] as a file named [fileName] with [subject].
  Future<Result<void>> shareOpmlFile(
    String xml, {
    required String fileName,
    required String subject,
  });
}
