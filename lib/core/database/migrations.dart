/// Schema migrations. Never edit a shipped migration; append a new one.
library;

import 'package:pod_cast_app/core/database/canonical_feed_url_migration.dart';
import 'package:sqflite/sqflite.dart';

/// One schema step: run when upgrading to [toVersion].
final class Migration {
  const Migration({
    required this.toVersion,
    this.statements = const [],
    this.run,
  });

  final int toVersion;
  final List<String> statements;
  final Future<void> Function(Transaction txn)? run;
}

/// Latest schema version.
const kSchemaVersion = 7;

const migrations = <Migration>[
  Migration(
    toVersion: 1,
    statements: [
      '''
CREATE TABLE podcasts (
  feed_url TEXT PRIMARY KEY,
  itunes_id INTEGER,
  title TEXT NOT NULL,
  author TEXT NOT NULL DEFAULT '',
  description TEXT NOT NULL DEFAULT '',
  artwork_url TEXT,
  website_url TEXT,
  categories TEXT NOT NULL DEFAULT '[]',
  explicit INTEGER NOT NULL DEFAULT 0,
  subscribed INTEGER NOT NULL DEFAULT 0,
  subscribed_at INTEGER,
  subscription_updated_at INTEGER,
  last_refreshed_at INTEGER,
  http_etag TEXT,
  http_last_modified TEXT,
  sort_order INTEGER
)
''',
      '''
CREATE TABLE episodes (
  id TEXT PRIMARY KEY,
  feed_url TEXT NOT NULL REFERENCES podcasts(feed_url) ON DELETE CASCADE,
  guid TEXT,
  title TEXT NOT NULL,
  description TEXT NOT NULL DEFAULT '',
  content_html TEXT,
  audio_url TEXT NOT NULL,
  mime_type TEXT,
  length_bytes INTEGER,
  duration_ms INTEGER,
  published_at INTEGER,
  artwork_url TEXT,
  season INTEGER,
  episode_number INTEGER,
  link TEXT,
  chapters_url TEXT,
  transcripts TEXT NOT NULL DEFAULT '[]',
  first_seen_at INTEGER NOT NULL,
  inbox_state INTEGER NOT NULL DEFAULT 0
)
''',
      '''
CREATE INDEX episodes_feed_pub ON episodes(feed_url, published_at DESC)
''',
      '''
CREATE INDEX episodes_pub ON episodes(published_at DESC)
''',
      '''
CREATE TABLE episode_state (
  episode_id TEXT PRIMARY KEY,
  feed_url TEXT NOT NULL,
  position_ms INTEGER NOT NULL DEFAULT 0,
  duration_ms INTEGER,
  played INTEGER NOT NULL DEFAULT 0,
  last_played_at INTEGER,
  updated_at INTEGER NOT NULL
)
''',
      '''
CREATE TABLE queue_entries (
  episode_id TEXT PRIMARY KEY REFERENCES episodes(id) ON DELETE CASCADE,
  sort_key REAL NOT NULL,
  added_at INTEGER NOT NULL
)
''',
      '''
CREATE TABLE downloads (
  episode_id TEXT PRIMARY KEY REFERENCES episodes(id) ON DELETE CASCADE,
  task_id TEXT,
  status INTEGER NOT NULL,
  file_path TEXT,
  bytes_total INTEGER,
  bytes_done INTEGER NOT NULL DEFAULT 0,
  error TEXT,
  updated_at INTEGER NOT NULL
)
''',
    ],
  ),
  Migration(
    toVersion: 2,
    statements: [
      // Downloads (#8): look up by platform task and filter by state.
      'CREATE INDEX downloads_task ON downloads(task_id)',
      'CREATE INDEX downloads_status ON downloads(status)',
    ],
  ),
  Migration(toVersion: 3, run: canonicalizeFeedUrls),
  Migration(
    toVersion: 4,
    statements: [
      // Chapters (#16): the parsed chapter file, as a JSON list.
      '''
CREATE TABLE IF NOT EXISTS episode_chapters (
  episode_id TEXT PRIMARY KEY REFERENCES episodes(id) ON DELETE CASCADE,
  url TEXT NOT NULL,
  chapters TEXT NOT NULL,
  fetched_at INTEGER NOT NULL
)
''',
    ],
  ),
  Migration(
    toVersion: 5,
    statements: [
      // Cloud sync (#19): per account and kind, the version (`updated_at`) of
      // each record last seen in the cloud, and up to when changes were read
      // (see `PullCursor`). IF NOT EXISTS: a database that went back to a v4
      // build still has these tables when it is upgraded again.
      '''
CREATE TABLE IF NOT EXISTS sync_base (
  uid TEXT NOT NULL,
  kind INTEGER NOT NULL,
  record_id TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (uid, kind, record_id)
) WITHOUT ROWID
''',
      '''
CREATE TABLE IF NOT EXISTS sync_cursors (
  uid TEXT NOT NULL,
  kind INTEGER NOT NULL,
  pulled_at INTEGER NOT NULL,
  reached_at INTEGER NOT NULL,
  verify_from INTEGER,
  PRIMARY KEY (uid, kind)
) WITHOUT ROWID
''',
    ],
  ),
  Migration(
    toVersion: 6,
    // Every statement is safe to run twice: a database that went back to a v5
    // build still has these when it is upgraded again.
    statements: [
      // Per-podcast auto-download and retention settings (#13).
      // auto_download: NULL = global default, 0 = off, 1 = on.
      // keep_latest: NULL = global default, 0 = all, >0 = keep latest N.
      '''
CREATE TABLE IF NOT EXISTS podcast_settings (
  feed_url TEXT PRIMARY KEY REFERENCES podcasts(feed_url) ON DELETE CASCADE,
  auto_download INTEGER,
  keep_latest INTEGER
)
''',
      // When an episode went from not played to played, for auto-delete:
      // played_at is when it was played (the state's `updated_at`), noticed_at
      // is when this device stored it, which is later for a synced play.
      // Later changes of a played state (progress, sync) do not move them.
      '''
CREATE TABLE IF NOT EXISTS played_marks (
  episode_id TEXT PRIMARY KEY,
  played_at INTEGER NOT NULL,
  noticed_at INTEGER NOT NULL
)
''',
      // BEFORE INSERT, so the row that INSERT OR REPLACE is about to replace
      // can still be seen.
      '''
CREATE TRIGGER IF NOT EXISTS episode_state_played_insert
BEFORE INSERT ON episode_state
WHEN NEW.played = 1 AND NOT EXISTS (
  SELECT 1 FROM episode_state
  WHERE episode_id = NEW.episode_id AND played = 1
)
BEGIN
  DELETE FROM played_marks WHERE episode_id = NEW.episode_id;
  INSERT INTO played_marks (episode_id, played_at, noticed_at) VALUES (
    NEW.episode_id,
    NEW.updated_at,
    CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)
  );
END
''',
      '''
CREATE TRIGGER IF NOT EXISTS episode_state_played_update
BEFORE UPDATE OF played ON episode_state
WHEN NEW.played = 1 AND OLD.played != 1
BEGIN
  DELETE FROM played_marks WHERE episode_id = NEW.episode_id;
  INSERT INTO played_marks (episode_id, played_at, noticed_at) VALUES (
    NEW.episode_id,
    NEW.updated_at,
    CAST((julianday('now') - 2440587.5) * 86400000 AS INTEGER)
  );
END
''',
    ],
    run: _addDownloadOrigin,
  ),
  Migration(
    toVersion: 7,
    statements: [
      // Shows with their own playback speed (#10); the others use the default.
      // Not a column of podcast_settings, whose rows are replaced as a whole.
      // IF NOT EXISTS: a database that went back to a v6 build still has it.
      '''
CREATE TABLE IF NOT EXISTS podcast_speeds (
  feed_url TEXT PRIMARY KEY REFERENCES podcasts(feed_url) ON DELETE CASCADE,
  speed REAL NOT NULL
)
''',
    ],
  ),
];

/// Whether a download was started by auto-download (1) or by the user (0, also
/// every download made before version 6). "Keep latest N" only removes the
/// former.
Future<void> _addDownloadOrigin(Transaction txn) async {
  final columns = await txn.rawQuery('PRAGMA table_info(downloads)');
  if (columns.any((c) => c['name'] == 'automatic')) return;
  await txn.execute(
    'ALTER TABLE downloads ADD COLUMN automatic INTEGER NOT NULL DEFAULT 0',
  );
}
