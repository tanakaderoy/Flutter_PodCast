import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:url_launcher/url_launcher.dart';

/// What the episode list can ask the player to do. The player feature
/// overrides [episodeActionsProvider]; the default does nothing.
abstract interface class EpisodeActions {
  Future<void> togglePlay(String episodeId);
}

final class NoopEpisodeActions implements EpisodeActions {
  const NoopEpisodeActions();

  @override
  Future<void> togglePlay(String episodeId) async {}
}

final episodeActionsProvider = Provider<EpisodeActions>(
  (ref) => const NoopEpisodeActions(),
);

/// Play status of an episode as shown by rows; overridden by the player.
final episodePlayStatusProvider = Provider.family<EpisodePlayStatus, String>(
  (ref, episodeId) => EpisodePlayStatus.idle,
);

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
