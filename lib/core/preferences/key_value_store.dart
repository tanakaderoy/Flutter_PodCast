import 'package:shared_preferences/shared_preferences.dart';

/// Minimal synchronous key-value API so preferences can be faked in tests.
abstract interface class KeyValueStore {
  String? getString(String key);
  Future<void> setString(String key, String value);
  int? getInt(String key);
  Future<void> setInt(String key, int value);
  double? getDouble(String key);
  Future<void> setDouble(String key, double value);
  bool? getBool(String key);
  Future<void> setBool(String key, bool value);
  Future<void> remove(String key);

  /// Re-reads values another isolate may have written.
  Future<void> reload();
}

/// [KeyValueStore] backed by `SharedPreferencesWithCache`.
final class SharedPrefsKeyValueStore implements KeyValueStore {
  SharedPrefsKeyValueStore(this._prefs);

  final SharedPreferencesWithCache _prefs;

  @override
  String? getString(String key) => _prefs.getString(key);
  @override
  Future<void> setString(String key, String value) =>
      _prefs.setString(key, value);
  @override
  int? getInt(String key) => _prefs.getInt(key);
  @override
  Future<void> setInt(String key, int value) => _prefs.setInt(key, value);
  @override
  double? getDouble(String key) => _prefs.getDouble(key);
  @override
  Future<void> setDouble(String key, double value) =>
      _prefs.setDouble(key, value);
  @override
  bool? getBool(String key) => _prefs.getBool(key);
  @override
  Future<void> setBool(String key, bool value) => _prefs.setBool(key, value);
  @override
  Future<void> remove(String key) => _prefs.remove(key);
  @override
  Future<void> reload() => _prefs.reloadCache();
}

/// In-memory [KeyValueStore] for tests.
final class InMemoryKeyValueStore implements KeyValueStore {
  InMemoryKeyValueStore({bool? onboardingDone, Map<String, Object>? values})
    : values = {...?values, 'onboarding_done': ?onboardingDone};

  final Map<String, Object> values;

  @override
  String? getString(String key) => values[key] as String?;
  @override
  Future<void> setString(String key, String value) async => values[key] = value;
  @override
  int? getInt(String key) => values[key] as int?;
  @override
  Future<void> setInt(String key, int value) async => values[key] = value;
  @override
  double? getDouble(String key) => values[key] as double?;
  @override
  Future<void> setDouble(String key, double value) async => values[key] = value;
  @override
  bool? getBool(String key) => values[key] as bool?;
  @override
  Future<void> setBool(String key, bool value) async => values[key] = value;
  @override
  Future<void> remove(String key) async => values.remove(key);
  @override
  Future<void> reload() async {}
}
