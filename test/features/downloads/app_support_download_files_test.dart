import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pod_cast_app/features/downloads/data/background_download_engine.dart';

void main() {
  late Directory root;
  late AppSupportDownloadFiles files;

  setUp(() {
    root = Directory.systemTemp.createTempSync('download_files');
    files = AppSupportDownloadFiles(root: root);
  });

  tearDown(() => root.deleteSync(recursive: true));

  test('lists only the files directly inside a directory', () async {
    expect(await files.list('episodes'), isEmpty);

    File('${root.path}/episodes/a.mp3').createSync(recursive: true);
    File('${root.path}/episodes/nested/b.mp3').createSync(recursive: true);
    File('${root.path}/outside.mp3').createSync();

    expect(await files.list('episodes'), ['episodes/a.mp3']);
  });
}
