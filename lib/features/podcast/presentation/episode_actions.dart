import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/core/l10n/l10n.dart';
import 'package:pod_cast_app/core/widgets/app_snackbar.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an untrusted link (from a feed) in the external browser after
/// validating it. Anything but http(s) is refused.
Future<void> openExternalLink(BuildContext context, String raw) async {
  final uri = SafeUrl.parse(raw);
  final messenger = ScaffoldMessenger.of(context);
  final accessible = MediaQuery.accessibleNavigationOf(context);
  final bottomOffset = AppSnackBarScope.readBottomOffset(context);
  final l10n = context.l10n;
  if (uri == null ||
      !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    showAppSnackBar(
      messenger,
      l10n.linkOpenFailed,
      accessible: accessible,
      bottomOffset: bottomOffset,
    );
  }
}
