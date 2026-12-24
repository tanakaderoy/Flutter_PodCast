import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show Brightness, Color;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an external [uri], returning `true` when the platform accepted it.
typedef UrlOpener = Future<bool> Function(Uri uri);

/// Primary colors of the Android wallpaper palette (the theme seeds).
typedef WallpaperSeeds = ({Color light, Color dark});

/// The wallpaper palette, or `null` when the platform has none. Only read it
/// once it is needed; the app invalidates it on resume.
final wallpaperSeedsProvider = FutureProvider<WallpaperSeeds?>((ref) async {
  try {
    final palette = await DynamicColorPlugin.getCorePalette();
    if (palette == null) return null;
    return (
      light: palette.toColorScheme().primary,
      dark: palette.toColorScheme(brightness: Brightness.dark).primary,
    );
  } on Object {
    return null;
  }
});

/// Whether the platform exposes a dynamic wallpaper color palette.
final wallpaperColorsSupportedProvider = FutureProvider<bool>(
  (ref) async => await ref.watch(wallpaperSeedsProvider.future) != null,
);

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
