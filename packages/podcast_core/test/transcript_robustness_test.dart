import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

const _timing = '00:00.000 --> 00:01.000';

void main() {
  const parser = TranscriptParser();

  group('voice tags', () {
    test('hostile voice tags do not backtrack catastrophically', () {
      final sw = Stopwatch()..start();
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${'.a' * 50000}\n');
      parser.parseVtt('WEBVTT\n\n$_timing\n<v${' ' * 50000}x\n');
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)));
    });

    test('classes and multi-word names still parse', () {
      final cue = parser
          .parseVtt('WEBVTT\n\n$_timing\n<v.loud.first Mary Jane>Hi</v>\n')
          .valueOrNull!
          .cues
          .single;
      expect(cue.speaker, 'Mary Jane');
      expect(cue.text, 'Hi');
    });
  });
}
