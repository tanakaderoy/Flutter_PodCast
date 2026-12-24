import 'dart:async';

import 'package:google_fonts/google_fonts.dart';
import 'package:pod_cast_app/core/theme/typography.dart';

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  GoogleFonts.config.allowRuntimeFetching = false;
  useBundledFigtree = false;
  await testMain();
}
