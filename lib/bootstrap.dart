import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pod_cast_app/app/app.dart';
import 'package:pod_cast_app/core/logging/log.dart';
import 'package:pod_cast_app/core/preferences/app_preferences.dart';
import 'package:pod_cast_app/core/preferences/key_value_store.dart';

/// Initializes services, then runs the app.
Future<void> bootstrap() async {
  WidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;
  setUpLogging();
  final prefs = await SharedPreferencesWithCache.create(
    cacheOptions: const SharedPreferencesWithCacheOptions(),
  );
  runApp(
    ProviderScope(
      retry: (_, _) => null,
      overrides: [
        appPreferencesProvider.overrideWithValue(
          AppPreferences(SharedPrefsKeyValueStore(prefs)),
        ),
      ],
      child: const PodcastApp(),
    ),
  );
}
