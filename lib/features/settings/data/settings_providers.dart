import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:pod_cast_app/core/database/database_providers.dart';
import 'package:pod_cast_app/features/settings/data/sqflite_download_storage_repository.dart';
import 'package:pod_cast_app/features/settings/domain/download_storage_repository.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an external [uri], returning `true` when the platform accepted it.
typedef UrlOpener = Future<bool> Function(Uri uri);

final downloadStorageRepositoryProvider = Provider<DownloadStorageRepository>(
  (ref) => SqfliteDownloadStorageRepository(
    ref.watch(databaseProvider),
    ref.watch(tableChangeBusProvider),
  ),
);

final downloadStorageSummaryProvider = StreamProvider<DownloadStorageSummary>(
  (ref) => ref.watch(downloadStorageRepositoryProvider).watchSummary(),
);

/// Whether the platform exposes a dynamic wallpaper color palette.
final wallpaperColorsSupportedProvider = FutureProvider<bool>((ref) async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    return palette != null;
  } on Object {
    return false;
  }
});

/// Installed app version string, falling back to `'2.0.0'` in tests.
final appVersionProvider = FutureProvider<String>((ref) async {
  try {
    final info = await PackageInfo.fromPlatform();
    final version = info.version.trim();
    if (version.isNotEmpty) return version;
  } on Object {
    // Plugin unavailable in headless tests or unsupported platforms.
  }
  return '2.0.0';
});

/// Launcher used by Settings > About external links (overridable in tests).
final openUrlProvider = Provider<UrlOpener>(
  (ref) =>
      (uri) => launchUrl(uri, mode: LaunchMode.externalApplication),
);
