import 'package:pod_cast_app/core/database/app_database.dart';
import 'package:pod_cast_app/core/database/migrations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fresh in-memory database with the current schema.
Future<Database> openTestDatabase() {
  sqfliteFfiInit();
  return AppDatabase.open(
    factory: databaseFactoryFfiNoIsolate,
    path: inMemoryDatabasePath,
  );
}

/// Like [openTestDatabase], but not shared with other open databases, for
/// tests with several devices.
Future<Database> openSeparateTestDatabase() {
  sqfliteFfiInit();
  return databaseFactoryFfiNoIsolate.openDatabase(
    inMemoryDatabasePath,
    options: OpenDatabaseOptions(
      version: kSchemaVersion,
      singleInstance: false,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, v) => AppDatabase.migrate(db, 0, v),
    ),
  );
}
