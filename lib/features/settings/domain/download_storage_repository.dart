/// Summary of completed offline downloads stored on this device.
final class DownloadStorageSummary {
  const DownloadStorageSummary({
    required this.totalBytes,
    required this.downloadedCount,
    required this.playedDownloadedCount,
  });

  static const empty = DownloadStorageSummary(
    totalBytes: 0,
    downloadedCount: 0,
    playedDownloadedCount: 0,
  );

  final int totalBytes;
  final int downloadedCount;
  final int playedDownloadedCount;
}

/// Reads and clears downloaded episode files and records.
abstract interface class DownloadStorageRepository {
  Stream<DownloadStorageSummary> watchSummary();
  Future<int> deletePlayedDownloads();
  Future<int> deleteAllDownloads();
}
