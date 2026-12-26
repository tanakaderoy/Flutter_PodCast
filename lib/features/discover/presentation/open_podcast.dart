import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/app/open_detail.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/core/l10n/failure_l10n.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/network/http_providers.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:pod_cast_app/features/discover/presentation/discover_providers.dart';
import 'package:podcast_core/podcast_core.dart';

final _openingChartIdsProvider = Provider<Set<int>>((ref) => <int>{});

/// Opens Podcast detail for a search result (has a feed URL).
void openSearchResult(BuildContext context, PodcastSearchResult r) {
  final raw = r.feedUrl;
  if (raw == null) return;
  final feedUrl = SafeUrl.canonicalFeedUrl(raw);
  openDetail(
    context,
    Routes.podcast(
      feedUrl,
      itunesId: r.itunesId,
      base: Routes.branchOf(context),
    ),
    extra: feedUrl == raw ? r : r.copyWith(feedUrl: feedUrl),
  );
}

/// Chart rows have no feed URL: look it up first, then open the detail.
Future<void> openChartEntry(
  BuildContext context,
  WidgetRef ref,
  ChartEntry entry,
) async {
  final inFlight = ref.read(_openingChartIdsProvider);
  if (!inFlight.add(entry.itunesId)) return;
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  try {
    final result = await resolveItunesId(
      ref.read(itunesApiProvider),
      entry.itunesId,
    );
    if (!context.mounted) return;
    switch (result) {
      case Ok(:final value):
        openSearchResult(context, value);
      case Err(:final failure):
        showAppSnackBar(
          messenger,
          failureMessage(l10n, failure),
          accessible: accessible,
          bottomOffset: bottomOffset,
        );
    }
  } finally {
    inFlight.remove(entry.itunesId);
  }
}
