import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/podcast/domain/share_text.dart';
import 'package:pod_cast_app/l10n/gen/app_localizations_en.dart';
import 'package:podcast_core/podcast_core.dart';

void main() {
  final l10n = AppLocalizationsEn();
  const feed = 'https://feeds.test/a.xml';
  const podcast = Podcast(feedUrl: feed, title: 'Show', itunesId: 42);
  const noId = Podcast(feedUrl: feed, title: 'Show');
  const episode = Episode(
    id: 'e1',
    feedUrl: feed,
    title: 'Ep',
    audioUrl: 'https://cdn.test/a.mp3',
    link: 'https://show.test/ep',
  );

  test('episode page link, no time', () {
    expect(
      buildShareText(l10n, episode: episode, podcast: podcast),
      'Ep - Show\nhttps://show.test/ep',
    );
  });

  test('at a time adds the timestamp to the text', () {
    expect(
      buildShareText(
        l10n,
        episode: episode,
        podcast: podcast,
        at: const Duration(minutes: 12, seconds: 34),
      ),
      'Ep - Show (at 12:34)\nhttps://show.test/ep',
    );
  });

  test('apple link carries t= seconds', () {
    final e = episode.copyWith(link: '');
    expect(
      shareLink(e, podcast, at: const Duration(hours: 1, seconds: 5)),
      'https://podcasts.apple.com/podcast/id42?t=3605',
    );
    expect(shareLink(e, podcast), 'https://podcasts.apple.com/podcast/id42');
  });

  test('audio fallback uses a media fragment', () {
    final e = episode.copyWith(link: '');
    expect(
      shareLink(e, noId, at: const Duration(seconds: 90)),
      'https://cdn.test/a.mp3#t=90',
    );
  });

  test('missing podcast name and unsafe link', () {
    final e = episode.copyWith(link: 'javascript:alert(1)');
    expect(buildShareText(l10n, episode: e), 'Ep\nhttps://cdn.test/a.mp3');
  });
}
