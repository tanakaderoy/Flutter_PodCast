import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/downloads/data/download_providers.dart';
import 'package:pod_cast_app/features/downloads/domain/download_models.dart';
import 'package:pod_cast_app/features/transcripts/data/file_transcript_repository.dart';
import 'package:pod_cast_app/features/transcripts/data/network_status.dart';
import 'package:pod_cast_app/features/transcripts/domain/transcript_repository.dart';
import 'package:podcast_core/podcast_core.dart';

final transcriptApiProvider = Provider<TranscriptApi>(
  (ref) => TranscriptClient(ref.watch(httpClientProvider)),
);

final transcriptRepositoryProvider = Provider<TranscriptRepository>(
  (ref) => FileTranscriptRepository(
    ref.watch(transcriptApiProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// The device language, to pick among translated transcripts.
String transcriptLanguage() =>
    WidgetsBinding.instance.platformDispatcher.locale.toLanguageTag();

/// A failure is a value here, so it is not retried behind the user's back;
/// invalidate to try again.
final transcriptProvider = StreamProvider.autoDispose
    .family<Result<Transcript>, TranscriptSource>(
      (ref, source) =>
          ref.watch(transcriptRepositoryProvider).transcript(source),
    );

/// Saves the transcript of each downloaded episode for offline reading: when
/// its download completes, or at the next launch. One try per run of the app.
/// With "Download on Wi-Fi only" on, it waits for Wi-Fi like the download.
final transcriptPrefetchProvider = Provider<void>((ref) {
  final log = Logger('TranscriptPrefetch');
  final tried = <String>{};
  var queue = Future<void>.value();
  StreamSubscription<void>? network;
  ref.onDispose(() => unawaited(network?.cancel()));

  late final void Function() run;

  Future<void> save(TranscriptSource source) async {
    if (!ref.mounted) return;
    try {
      if (ref.read(downloadWifiOnlyProvider) &&
          !await ref.read(networkStatusProvider).isUnmetered()) {
        // Not tried yet: come back when the connection changes.
        tried.remove(source.episodeId);
        if (!ref.mounted) return;
        network ??= ref
            .read(networkStatusProvider)
            .changes
            .listen((_) => run());
        return;
      }
      if (!ref.mounted) return;
      await ref.read(transcriptRepositoryProvider).saveForOffline(source);
    } on Object catch (e) {
      log.warning('Saving a transcript failed: ${e.runtimeType}');
    }
  }

  run = () {
    final entries =
        ref.read(downloadEntriesProvider).value ?? const <DownloadEntry>[];
    for (final entry in entries) {
      if (!entry.info.isComplete || entry.episode.transcripts.isEmpty) continue;
      final source = TranscriptSource.of(
        entry.episode,
        language: transcriptLanguage(),
      );
      if (source == null || !tried.add(source.episodeId)) continue;
      // One at a time: a backlog must not flood the network.
      queue = queue.then((_) => save(source));
    }
  };

  ref.listen(downloadEntriesProvider, (_, _) => run(), fireImmediately: true);
  ref.listen(downloadWifiOnlyProvider, (_, _) => run());
});
