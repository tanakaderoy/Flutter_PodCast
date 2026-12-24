import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/data/platform_opml_file_gateway.dart';
import 'package:pod_cast_app/features/library/domain/imported_feed_refresher.dart';
import 'package:pod_cast_app/features/library/domain/opml_gateway.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:pod_cast_app/features/podcast/data/podcast_providers.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';

final opmlFileGatewayProvider = Provider<OpmlFileGateway>(
  (ref) => const PlatformOpmlFileGateway(),
);

/// App-lifetime, so fetching imported feeds outlives the screen that started it.
final importedFeedRefresherProvider = Provider<ImportedFeedRefresher>(
  (ref) => ImportedFeedRefresher(ref.watch(podcastRepositoryProvider)),
);

final opmlServiceProvider = Provider<OpmlService>(
  (ref) => OpmlService(
    ref.watch(libraryRepositoryProvider),
    ref.watch(syncRepositoryProvider),
    clock: ref.watch(clockProvider),
  ),
);
