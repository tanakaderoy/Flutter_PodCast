import 'package:path/path.dart' as p;
import 'package:pod_cast_app/core/database/migrations.dart';
import 'package:sqflite/sqflite.dart';

/// Opens the app database and applies migrations.
abstract final class AppDatabase {
  static const fileName = 'podcasts.db';

  /// How long a write waits for another connection (the background refresh)
  /// before failing.
  static const busyTimeout = Duration(seconds: 10);

  /// Opens (creating/upgrading) the database. Tests pass an ffi [factory]
  /// and `inMemoryDatabasePath`. The background task passes
  /// [singleInstance] false to get a connection of its own, which it can
  /// close without closing the app's.
  static Future<Database> open({
    DatabaseFactory? factory,
    String? path,
    int version = kSchemaVersion,
    bool singleInstance = true,
  }) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), fileName);
    return f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        singleInstance: singleInstance,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
          // A query: Android refuses `execute` for pragmas returning a row.
          await db.rawQuery(
            'PRAGMA busy_timeout = ${busyTimeout.inMilliseconds}',
          );
        },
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
