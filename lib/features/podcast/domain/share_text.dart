import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

/// Builds the text handed to the system share sheet.
///
/// The link is the episode page, else the podcast's Apple Podcasts page, else
/// the audio file. With [at], the headline says "(at 12:34)". Plain media
/// files also get the `#t=<seconds>` fragment. Apple Podcasts show pages are
/// left untouched: Apple only honours `t=` on episode URLs (`?i=<trackId>`),
/// which our models do not carry. Episode pages of unknown sites are too.
String buildShareText(
  AppLocalizations l10n, {
  required Episode episode,
  Podcast? podcast,
  Duration? at,
}) {
  final name = podcast?.title ?? '';
  var headline = name.isEmpty
      ? episode.title
      : l10n.shareHeadline(episode.title, name);
  if (at != null) headline = l10n.shareHeadlineAt(headline, formatClock(at));
  final link = shareLink(episode, podcast, at: at);
  return link == null ? headline : '$headline\n$link';
}

/// The URL to share for [episode], see [buildShareText].
String? shareLink(Episode episode, Podcast? podcast, {Duration? at}) {
  final seconds = at?.inSeconds;
  final page = SafeUrl.parse(episode.link ?? '');
  if (page != null) return page.toString();
  final id = podcast?.itunesId;
  if (id != null) {
    return 'https://podcasts.apple.com/podcast/id$id';
  }
  final audio = SafeUrl.parse(episode.audioUrl);
  if (audio == null) return null;
  if (seconds == null || audio.hasFragment) return audio.toString();
  return audio.replace(fragment: 't=$seconds').toString();
}
