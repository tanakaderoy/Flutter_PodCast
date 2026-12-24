import 'package:podcast_core/podcast_core.dart';
import 'package:test/test.dart';

void main() {
  test('Ok exposes value and maps', () {
    const Result<int> r = Ok(2);
    expect(r.valueOrNull, 2);
    expect(r.failureOrNull, isNull);
    expect(r.map((v) => v * 3), const Ok(6));
    expect(r.getOrThrow(), 2);
  });

  test('Err keeps failure through map', () {
    const Result<int> r = Err(NotFoundFailure());
    expect(r.valueOrNull, isNull);
    expect(r.map((v) => '$v').failureOrNull, isA<NotFoundFailure>());
    expect(r.getOrThrow, throwsA(isA<NotFoundFailure>()));
  });

  test('guardAsync wraps values, failures and errors', () async {
    expect(await guardAsync(() async => 1), const Ok(1));
    final f = await guardAsync<int>(() async => throw const ParseFailure('x'));
    expect(f.failureOrNull, isA<ParseFailure>());
    final e = await guardAsync<int>(() async => throw StateError('boom'));
    expect(e.failureOrNull, isA<UnexpectedFailure>());
  });

  test('failures have messages', () {
    final failures = <Failure>[
      const NetworkFailure('x'),
      HttpStatusFailure(500, Uri.parse('https://a')),
      const ParseFailure('bad'),
      const NotFoundFailure(),
      const CanceledFailure(),
      const UnexpectedFailure('x'),
    ];
    for (final f in failures) {
      expect(f.message, isNotEmpty);
    }
  });
}
