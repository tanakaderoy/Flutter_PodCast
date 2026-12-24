import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/app/router.dart';
import 'package:pod_cast_app/features/player/domain/now_playing.dart';
import 'package:pod_cast_app/ui/components/episode_row.dart';
import 'package:podcast_core/podcast_core.dart';

import '../../helpers/fakes.dart';
import '../../helpers/pump_app.dart';

const _feed = 'https://feeds.test/a.xml';

void main() {
  final episode = testEpisode(_feed, 1);
  late FakePlaybackEngine engine;
  late FakePodcastRepository podcasts;

  setUp(() {
    engine = FakePlaybackEngine();
    podcasts = FakePodcastRepository()
      ..put(const Podcast(feedUrl: _feed, title: 'Show'), [episode]);
  });

  testWidgets('a loading episode says so, then says Playing', (tester) async {
    await pumpApp(
      tester,
      engine: engine,
      podcasts: podcasts,
      initialLocation: Routes.podcast(_feed),
    );
    await settle(tester);
    await engine.playEpisode(episode);
    engine.emit(
      engine.currentSnapshot.copyWith(processing: PlayerProcessing.loading),
    );
    await settle(tester);
    final row = find.byType(EpisodeRow);
    Finder inRow(Finder f) => find.descendant(of: row, matching: f);
    expect(inRow(find.text('Loading')), findsOneWidget);
    expect(inRow(find.byType(EpisodeLoadingIcon)), findsOneWidget);
    expect(inRow(find.text('Playing')), findsNothing);

    engine.emit(
      engine.currentSnapshot.copyWith(processing: PlayerProcessing.ready),
    );
    await settle(tester);
    expect(inRow(find.text('Playing')), findsOneWidget);
    expect(inRow(find.byType(EpisodeLoadingIcon)), findsNothing);
  });
}
