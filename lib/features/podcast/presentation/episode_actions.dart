import 'package:material_ui/material_ui.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens an untrusted link (from a feed) in the external browser after
/// validating it. Anything but http(s) is refused.
Future<void> openExternalLink(BuildContext context, String raw) async {
  final uri = SafeUrl.parse(raw);
  final messenger = ScaffoldMessenger.of(context);
  if (uri == null ||
      !await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    messenger.showSnackBar(
      const SnackBar(content: Text("Couldn't open that link.")),
    );
  }
}
