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
const kSchemaVersion = 5;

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
];
