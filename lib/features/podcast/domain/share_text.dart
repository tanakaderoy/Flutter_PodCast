import 'package:pod_cast_app/core/utils/format_duration.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations.dart';
import 'package:podcast_core/podcast_core.dart';

/// Builds the text handed to the system share sheet.
///
/// The link is the episode page, else the podcast's Apple Podcasts page, else
/// the audio file. With [at], the headline says "(at 12:34)" and the link gets
/// a `t=` hint where its target understands one: Apple Podcasts pages take
/// `?t=<seconds>` and plain media files take the `#t=<seconds>` fragment.
/// Episode pages of unknown sites are left untouched.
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
    final base = 'https://podcasts.apple.com/podcast/id$id';
    return seconds == null ? base : '$base?t=$seconds';
  }
  final audio = SafeUrl.parse(episode.audioUrl);
  if (audio == null) return null;
  if (seconds == null || audio.hasFragment) return audio.toString();
  return audio.replace(fragment: 't=$seconds').toString();
}
