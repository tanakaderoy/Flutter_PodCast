import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

/// Root logging setup. Release builds log WARNING and above only. Never log
/// tokens, emails, user ids or credentials.
void setUpLogging() {
  Logger.root.level = kReleaseMode ? Level.WARNING : Level.ALL;
  Logger.root.onRecord.listen((r) {
    final error = r.error == null ? '' : ' | ${r.error}';
    debugPrint('${r.level.name} ${r.loggerName}: ${r.message}$error');
    if (r.stackTrace != null && !kReleaseMode) debugPrint('${r.stackTrace}');
  });
}
