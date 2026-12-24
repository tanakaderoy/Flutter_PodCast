import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pod_cast_app/features/library/domain/opml_gateway.dart';
import 'package:podcast_core/podcast_core.dart';
import 'package:share_plus/share_plus.dart';

/// Maximum OPML file size accepted during import (5 MB).
const int kOpmlMaxBytes = 5 * 1024 * 1024;

/// [OpmlFileGateway] backed by `file_picker`, `path_provider`, and `share_plus`.
final class PlatformOpmlFileGateway implements OpmlFileGateway {
  const PlatformOpmlFileGateway({this.maxBytes = kOpmlMaxBytes});

  final int maxBytes;

  @override
  Future<Result<String>?> pickOpmlContent() async {
    try {
      // Android's MimeTypeMap often does not map `.opml`, so filtering with
      // `FileType.custom` can drop `.opml` and leave only XML MIME types in the
      // SAF picker, graying out `.opml` exports. Allow any file on Android and
      // validate the XML content in `OpmlParser`.
      final isAndroid = defaultTargetPlatform == TargetPlatform.android;
      final picked = await FilePicker.pickFile(
        type: isAndroid ? FileType.any : FileType.custom,
        allowedExtensions: isAndroid ? null : const ['opml', 'xml'],
      );
      if (picked == null) return null;

      final knownLength = picked.lengthSync();
      if (knownLength != null && knownLength > maxBytes) {
        return Err(ResponseTooLargeFailure(maxBytes));
      }

      final builder = BytesBuilder(copy: false);
      await for (final chunk in picked.readAsByteStream()) {
        if (builder.length + chunk.length > maxBytes) {
          return Err(ResponseTooLargeFailure(maxBytes));
        }
        builder.add(chunk);
      }

      return Ok(utf8.decode(builder.takeBytes(), allowMalformed: true));
    } catch (e, s) {
      return Err(UnexpectedFailure(e, s));
    }
  }

  @override
  Future<Result<void>> shareOpmlFile(
    String xml, {
    required String fileName,
    required String subject,
  }) => guardAsync(() async {
    final tempDir = await getTemporaryDirectory();
    final safeName = p.basename(fileName);
    final file = File(p.join(tempDir.path, safeName));
    await file.writeAsBytes(utf8.encode(xml), flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'text/x-opml')],
        subject: subject,
      ),
    );
  });
}
