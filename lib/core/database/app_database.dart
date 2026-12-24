import 'package:path/path.dart' as p;
import 'package:pod_cast_app/core/database/migrations.dart';
import 'package:sqflite/sqflite.dart';

/// Opens the app database and applies migrations.
abstract final class AppDatabase {
  static const fileName = 'podcasts.db';

  /// Opens (creating/upgrading) the database. Tests pass an ffi [factory]
  /// and `inMemoryDatabasePath`.
  static Future<Database> open({
    DatabaseFactory? factory,
    String? path,
    int version = kSchemaVersion,
  }) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), fileName);
    return f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, v) => migrate(db, 0, v),
        onUpgrade: migrate,
      ),
    );
  }

  /// Runs every migration with `oldVersion < toVersion <= newVersion`.
  static Future<void> migrate(Database db, int oldVersion, int newVersion) {
    return db.transaction((txn) async {
      for (final m in migrations) {
        if (m.toVersion > oldVersion && m.toVersion <= newVersion) {
          for (final sql in m.statements) {
            await txn.execute(sql);
          }
          await m.run?.call(txn);
        }
      }
    });
  }
}
