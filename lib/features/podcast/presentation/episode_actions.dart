import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an untrusted link (from a feed) in the external browser after
/// validating it. Anything but http(s) is refused.
Future<void> openExternalLink(BuildContext context, String raw) async {
  final uri = SafeUrl.parse(raw);
  await _launchOrWarn(context, uri, [
    LaunchMode.externalApplication,
  ], launchUrl);
}

/// Opens a link from show notes in an in-app browser (Custom Tabs, Safari
/// view controller) so playback and the current screen stay put, falling back
/// to the external browser. Anything but http(s) is refused.
///
/// [launch] defaults to url_launcher; tests pass a fake.
Future<void> openInAppLink(
  BuildContext context,
  Uri uri, {
  UrlLaunch launch = launchUrl,
}) => _launchOrWarn(context, SafeUrl.parse(uri.toString()), [
  LaunchMode.inAppBrowserView,
  LaunchMode.externalApplication,
], launch);

/// The shape of url_launcher's `launchUrl`.
typedef UrlLaunch = Future<bool> Function(Uri url, {LaunchMode mode});

/// Opens a show-notes link. Overridable so tests don't hit url_launcher.
typedef LinkOpener = Future<void> Function(BuildContext context, Uri uri);

final linkOpenerProvider = Provider<LinkOpener>((ref) => openInAppLink);

Future<void> _launchOrWarn(
  BuildContext context,
  Uri? uri,
  List<LaunchMode> modes,
  UrlLaunch launch,
) async {
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  var opened = false;
  if (uri != null) {
    for (final mode in modes) {
      try {
        opened = await launch(uri, mode: mode);
      } on Object {
        opened = false;
      }
      if (opened) break;
    }
  }
  if (!opened) {
    showAppSnackBar(
      messenger,
      l10n.linkOpenFailed,
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }
}
