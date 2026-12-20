import '../domain/artifact_models.dart';

/// Задел под подключение sqlite3 / sqflite_common_ffi к общей БД проекта.
/// При миграции с JSON достаточно реализовать этот класс и переключить DI.
class ArtifactsSqliteRepository implements ArtifactsRepository {
  ArtifactsSqliteRepository({required this.dbPath});

  final String dbPath;

  static const String schemaSql = '''
PRAGMA foreign_keys = ON;
PRAGMA journal_mode = WAL;

CREATE TABLE IF NOT EXISTS artifacts (
  id TEXT PRIMARY KEY,
  session_id TEXT,
  file_name TEXT NOT NULL,
  file_path TEXT NOT NULL,
  file_extension TEXT NOT NULL,
  file_type TEXT NOT NULL CHECK (file_type IN ('CODE', 'OFFICE_DOC', 'EXCEL', 'PDF', 'SPECIFICATION')),
  file_hash TEXT NOT NULL,
  file_size_bytes INTEGER NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('PENDING', 'INDEXED', 'FAILED')) DEFAULT 'PENDING',
  enabled_for_llm INTEGER NOT NULL DEFAULT 1,
  verified_by_user INTEGER NOT NULL DEFAULT 0,
  needs_review INTEGER NOT NULL DEFAULT 1,
  error_message TEXT,
  created_at TEXT NOT NULL DEFAULT (datetime('now'))
);

CREATE TABLE IF NOT EXISTS document_chunks (
  id TEXT PRIMARY KEY,
  artifact_id TEXT NOT NULL,
  chunk_index INTEGER NOT NULL,
  content TEXT NOT NULL,
  metadata_json TEXT,
  embedding BLOB,
  token_count INTEGER NOT NULL DEFAULT 0,
  created_at TEXT NOT NULL DEFAULT (datetime('now')),
  FOREIGN KEY (artifact_id) REFERENCES artifacts(id) ON DELETE CASCADE
);

CREATE VIRTUAL TABLE IF NOT EXISTS document_chunks_fts USING fts5(
  chunk_id UNINDEXED,
  content,
  metadata_json,
  content='document_chunks',
  content_rowid='rowid'
);

CREATE TRIGGER IF NOT EXISTS trg_chunks_ai AFTER INSERT ON document_chunks BEGIN
  INSERT INTO document_chunks_fts(rowid, chunk_id, content, metadata_json)
  VALUES (new.rowid, new.id, new.content, new.metadata_json);
END;

CREATE TRIGGER IF NOT EXISTS trg_chunks_ad AFTER DELETE ON document_chunks BEGIN
  INSERT INTO document_chunks_fts(document_chunks_fts, rowid, chunk_id, content, metadata_json)
  VALUES ('delete', old.rowid, old.id, old.content, old.metadata_json);
END;

CREATE TRIGGER IF NOT EXISTS trg_chunks_au AFTER UPDATE ON document_chunks BEGIN
  INSERT INTO document_chunks_fts(document_chunks_fts, rowid, chunk_id, content, metadata_json)
  VALUES ('delete', old.rowid, old.id, old.content, old.metadata_json);
  INSERT INTO document_chunks_fts(rowid, chunk_id, content, metadata_json)
  VALUES (new.rowid, new.id, new.content, new.metadata_json);
END;
''';

  @override
  Future<List<ArtifactRecord>> listForSession(String sessionId) =>
      throw UnimplementedError('Connect sqlite3/sqflite_common_ffi for $dbPath');

  @override
  Future<ArtifactRecord?> findByHash(String sessionId, String sha256) =>
      throw UnimplementedError('Connect sqlite3/sqflite_common_ffi for $dbPath');

  @override
  Future<void> upsert(ArtifactRecord record) =>
      throw UnimplementedError('Connect sqlite3/sqflite_common_ffi for $dbPath');

  @override
  Future<void> delete(String id) =>
      throw UnimplementedError('Connect sqlite3/sqflite_common_ffi for $dbPath');

  @override
  Future<List<String>> searchChunks(
    String sessionId,
    String query, {
    int limit = 6,
  }) =>
      throw UnimplementedError('Connect sqlite3/sqflite_common_ffi for $dbPath');
}