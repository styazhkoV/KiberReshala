import 'dart:convert';
import 'dart:io';

import '../domain/artifact_models.dart';

class ArtifactsJsonStore implements ArtifactsRepository {
  ArtifactsJsonStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final appData = Platform.environment['APPDATA'] ?? Directory.current.path;
    return File('$appData\\KiberReshala\\artifacts.json');
  }

  Future<List<ArtifactRecord>> _loadAll() async {
    if (!await _file.exists()) return <ArtifactRecord>[];

    final raw = await _file.readAsString(encoding: utf8);
    if (raw.trim().isEmpty) return <ArtifactRecord>[];

    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['artifacts'] as List<dynamic>? ?? const <dynamic>[])
          .whereType<Map<String, dynamic>>()
          .map(ArtifactRecord.fromJson)
          .toList();
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (_) {
      await _backupCorruptFile();
      return <ArtifactRecord>[];
    }
  }

  Future<void> _backupCorruptFile() async {
    if (!await _file.exists()) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final backup = File('${_file.path}.corrupt.$stamp.bak');
    try {
      await _file.copy(backup.path);
    } catch (_) {}
  }

  Future<void> _saveAll(List<ArtifactRecord> items) async {
    await _file.parent.create(recursive: true);
    final payload = {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'artifacts': items.map((e) => e.toJson()).toList(),
    };

    final tmpFile = File('${_file.path}.tmp');
    await tmpFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      encoding: utf8,
      flush: true,
    );
    if (await _file.exists()) {
      await _file.delete();
    }
    await tmpFile.rename(_file.path);
  }

  @override
  Future<List<ArtifactRecord>> listForSession(String sessionId) async {
    final all = await _loadAll();
    return all.where((e) => e.sessionId == sessionId).toList();
  }

  @override
  Future<ArtifactRecord?> findByHash(String sessionId, String sha256) async {
    final list = await listForSession(sessionId);
    for (final item in list) {
      if (item.fileHash == sha256) return item;
    }
    return null;
  }

  @override
  Future<void> upsert(ArtifactRecord record) async {
    final all = List<ArtifactRecord>.from(await _loadAll());
    final idx = all.indexWhere((e) => e.id == record.id);
    if (idx >= 0) {
      all[idx] = record;
    } else {
      all.add(record);
    }
    await _saveAll(all);
  }

  @override
  Future<void> delete(String id) async {
    final all = List<ArtifactRecord>.from(await _loadAll());
    all.removeWhere((e) => e.id == id);
    await _saveAll(all);
  }

  @override
  Future<List<String>> searchChunks(
    String sessionId,
    String query, {
    int limit = 6,
  }) async {
    final terms = query
        .toLowerCase()
        .split(RegExp(r'[^a-zа-яё0-9_]+'))
        .where((t) => t.length >= 3)
        .toSet();
    final items = (await listForSession(sessionId))
        .where((e) => e.enabledForLlm && e.status == ArtifactStatus.indexed)
        .toList();

    final scored = <({int score, String snippet})>[];
    for (final item in items) {
      final text = item.extractedText.trim();
      if (text.isEmpty) continue;
      final lower = text.toLowerCase();
      var score = 0;
      for (final term in terms) {
        if (lower.contains(term)) score++;
      }
      final tag = item.verifiedByUser ? 'verified' : 'needs_review';
      final clipped = text.length > 1800 ? '${text.substring(0, 1800)}…' : text;
      scored.add((
        score: score,
        snippet: '[${item.fileName} | $tag]\n$clipped',
      ));
    }

    scored.sort((a, b) => b.score.compareTo(a.score));
    return scored.take(limit).map((e) => e.snippet).toList();
  }
}
