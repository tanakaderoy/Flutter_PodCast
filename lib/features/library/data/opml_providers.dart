import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:pod_cast_app/core/utils/clock.dart';
import 'package:pod_cast_app/features/library/data/library_providers.dart';
import 'package:pod_cast_app/features/library/data/platform_opml_file_gateway.dart';
import 'package:pod_cast_app/features/library/domain/opml_gateway.dart';
import 'package:pod_cast_app/features/library/domain/opml_service.dart';
import 'package:pod_cast_app/features/sync/data/sync_providers.dart';

final opmlFileGatewayProvider = Provider<OpmlFileGateway>(
  (ref) => const PlatformOpmlFileGateway(),
);

final opmlServiceProvider = Provider<OpmlService>(
  (ref) => OpmlService(
    ref.watch(libraryRepositoryProvider),
    ref.watch(syncRepositoryProvider),
    clock: ref.watch(clockProvider),
  ),
);
