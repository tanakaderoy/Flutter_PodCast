import 'dart:isolate';

import 'package:flutter/foundation.dart' show immutable;
import 'package:pod_cast_app/features/library/domain/library_repository.dart';
import 'package:pod_cast_app/features/sync/domain/sync_repository.dart';
import 'package:podcast_core/podcast_core.dart';

/// Parses raw OPML XML into an [OpmlDocument].
typedef OpmlParse = Future<Result<OpmlDocument>> Function(String xml);

/// Progress snapshot reported during [OpmlService.importOpml].
@immutable
final class OpmlImportProgress {
  const OpmlImportProgress({required this.processed, required this.total});

  final int processed;
  final int total;

  @override
  bool operator ==(Object other) =>
      other is OpmlImportProgress &&
      other.processed == processed &&
      other.total == total;

  @override
  int get hashCode => Object.hash(processed, total);

  @override
  String toString() => 'OpmlImportProgress($processed/$total)';
}

/// Entry that failed to import (invalid URL or storage error).
@immutable
final class OpmlImportFailure {
  const OpmlImportFailure({required this.label, required this.url});

  final String label;
  final String url;

  @override
  bool operator ==(Object other) =>
      other is OpmlImportFailure && other.label == label && other.url == url;

  @override
  int get hashCode => Object.hash(label, url);

  @override
  String toString() => 'OpmlImportFailure($label, $url)';
}

/// Summary of an OPML import run.
@immutable
final class OpmlImportSummary {
  const OpmlImportSummary({
    required this.added,
    required this.alreadySubscribed,
    required this.failed,
  });

  final int added;
  final int alreadySubscribed;
  final List<OpmlImportFailure> failed;

  @override
  bool operator ==(Object other) =>
      other is OpmlImportSummary &&
      other.added == added &&
      other.alreadySubscribed == alreadySubscribed &&
      _listEquals(other.failed, failed);

  @override
  int get hashCode =>
      Object.hash(added, alreadySubscribed, Object.hashAll(failed));

  @override
  String toString() =>
      'OpmlImportSummary(added: $added, alreadySubscribed: $alreadySubscribed, '
      'failed: ${failed.length})';
}

/// Coordinates OPML parsing, subscription import, sync scheduling, and export.
final class OpmlService {
  OpmlService(
    this._library,
    this._sync, {
    DateTime Function()? clock,
    OpmlParse? parse,
    this.yieldEvery = 10,
  }) : _clock = clock ?? DateTime.now,
       _parse = parse ?? _parseInIsolate;

  final LibraryRepository _library;
  final SyncRepository _sync;
  final DateTime Function() _clock;
  final OpmlParse _parse;

  /// Number of feed iterations processed before yielding to the event loop.
  final int yieldEvery;

  static Future<Result<OpmlDocument>> _parseInIsolate(String xml) =>
      Isolate.run(() => const OpmlParser().parse(xml));

  /// Imports subscriptions from [xml], skipping feeds already followed.
  ///
  /// Schedules a single sync at the end when at least one new show is added.
  Future<Result<OpmlImportSummary>> importOpml(
    String xml, {
    void Function(OpmlImportProgress progress)? onProgress,
  }) async {
    final parsed = await _parse(xml);
    final OpmlDocument doc;
    switch (parsed) {
      case Err(:final failure):
        return Err(failure);
      case Ok(:final value):
        doc = value;
    }

    final Set<String> existing;
    try {
      final current = await _library.watchSubscriptions().first;
      existing = {for (final podcast in current) podcast.feedUrl};
    } catch (e, s) {
      return Err(UnexpectedFailure(e, s));
    }

    var added = 0;
    var alreadySubscribed = 0;
    final failed = <OpmlImportFailure>[
      for (final invalid in doc.invalidEntries)
        OpmlImportFailure(
          label: invalid.title ?? invalid.rawUrl,
          url: invalid.rawUrl,
        ),
    ];

    final total = doc.feeds.length;
    onProgress?.call(OpmlImportProgress(processed: 0, total: total));

    for (var i = 0; i < total; i++) {
      final feed = doc.feeds[i];
      if (existing.contains(feed.feedUrl)) {
        alreadySubscribed++;
      } else {
        try {
          await _library.subscribe(
            Podcast(
              feedUrl: feed.feedUrl,
              title: feed.title,
              websiteUrl: feed.websiteUrl,
            ),
          );
          existing.add(feed.feedUrl);
          added++;
        } catch (_) {
          failed.add(OpmlImportFailure(label: feed.title, url: feed.feedUrl));
        }
      }

      final processed = i + 1;
      onProgress?.call(OpmlImportProgress(processed: processed, total: total));
      if (yieldEvery > 0 && processed % yieldEvery == 0) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    if (added > 0) {
      _sync.scheduleSync();
    }

    return Ok(
      OpmlImportSummary(
        added: added,
        alreadySubscribed: alreadySubscribed,
        failed: List.unmodifiable(failed),
      ),
    );
  }

  /// Exports current subscriptions as an OPML 2.0 XML document.
  Future<Result<String>> exportOpml() => guardAsync(() async {
    final subs = await _library.watchSubscriptions().first;
    return const OpmlWriter().write(subs, createdAt: _clock());
  });
}

bool _listEquals<T>(List<T> a, List<T> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
