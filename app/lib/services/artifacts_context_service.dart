import 'dart:convert';
import 'dart:io';

import '../domain/artifact_models.dart';

class ArtifactsContextService {
  const ArtifactsContextService(this._repo);

  final ArtifactsRepository _repo;

  static const Set<String> _textExtensions = {
    '.txt',
    '.md',
    '.markdown',
    '.rtf',
    '.json',
    '.yaml',
    '.yml',
    '.xml',
    '.csv',
    '.html',
    '.css',
    '.sql',
    '.dart',
    '.rs',
    '.py',
    '.js',
    '.ts',
    '.jsx',
    '.tsx',
    '.java',
    '.kt',
    '.cs',
    '.c',
    '.cpp',
    '.h',
    '.hpp',
    '.go',
    '.php',
    '.rb',
    '.sh',
    '.bash',
    '.toml',
    '.ini',
    '.env',
    '.ps1',
    '.log',
  };

  Future<ArtifactRecord> ingestFile({
    required String sessionId,
    required File file,
  }) async {
    final exists = await file.exists();
    final name = file.uri.pathSegments.isNotEmpty
        ? file.uri.pathSegments.last
        : file.path.split(RegExp(r'[/\\]')).last;
    final dotIdx = name.lastIndexOf('.');
    final ext = dotIdx >= 0 ? name.substring(dotIdx).toLowerCase() : '';
    final fileType = ArtifactFileType.fromExtension(ext);
    final id = 'art-${DateTime.now().microsecondsSinceEpoch}';

    if (!exists) {
      final failed = ArtifactRecord(
        id: id,
        sessionId: sessionId,
        fileName: name,
        filePath: file.path,
        fileExtension: ext,
        fileType: fileType,
        fileHash: '',
        fileSizeBytes: 0,
        status: ArtifactStatus.failed,
        createdAt: DateTime.now(),
        enabledForLlm: false,
        needsReview: true,
        errorMessage: 'Файл не найден',
      );
      await _repo.upsert(failed);
      return failed;
    }

    final bytes = await file.readAsBytes();
    final hash = _fnv1a64Hex(bytes);

    final existing = await _repo.findByHash(sessionId, hash);
    if (existing != null) return existing;

    if (!_textExtensions.contains(ext)) {
      final pending = ArtifactRecord(
        id: id,
        sessionId: sessionId,
        fileName: name,
        filePath: file.path,
        fileExtension: ext,
        fileType: fileType,
        fileHash: hash,
        fileSizeBytes: bytes.length,
        status: ArtifactStatus.pending,
        createdAt: DateTime.now(),
        enabledForLlm: false,
        needsReview: true,
        errorMessage: 'Нужен экстрактор/OCR для $ext',
      );
      await _repo.upsert(pending);
      return pending;
    }

    try {
      final content = utf8.decode(bytes, allowMalformed: true);
      final record = ArtifactRecord(
        id: id,
        sessionId: sessionId,
        fileName: name,
        filePath: file.path,
        fileExtension: ext,
        fileType: fileType,
        fileHash: hash,
        fileSizeBytes: bytes.length,
        status: ArtifactStatus.indexed,
        createdAt: DateTime.now(),
        extractedText: content,
        enabledForLlm: true,
        verifiedByUser: false,
        needsReview: true,
      );
      await _repo.upsert(record);
      return record;
    } catch (e) {
      final failed = ArtifactRecord(
        id: id,
        sessionId: sessionId,
        fileName: name,
        filePath: file.path,
        fileExtension: ext,
        fileType: fileType,
        fileHash: hash,
        fileSizeBytes: bytes.length,
        status: ArtifactStatus.failed,
        createdAt: DateTime.now(),
        enabledForLlm: false,
        needsReview: true,
        errorMessage: 'Ошибка чтения: $e',
      );
      await _repo.upsert(failed);
      return failed;
    }
  }

  Future<ArtifactRecord> ingestPastedText({
    required String sessionId,
    required String title,
    required String text,
  }) async {
    final cleanTitle = title.trim().isEmpty ? 'snippet.md' : title.trim();
    final bytes = utf8.encode(text);
    final hash = _fnv1a64Hex(bytes);
    final record = ArtifactRecord(
      id: 'art-${DateTime.now().microsecondsSinceEpoch}',
      sessionId: sessionId,
      fileName: cleanTitle,
      filePath: 'memory://$cleanTitle',
      fileExtension: '.md',
      fileType: ArtifactFileType.specification,
      fileHash: hash,
      fileSizeBytes: bytes.length,
      status: ArtifactStatus.indexed,
      createdAt: DateTime.now(),
      extractedText: text,
      enabledForLlm: true,
      verifiedByUser: true,
      needsReview: false,
    );
    await _repo.upsert(record);
    return record;
  }

  Future<String> buildContextBlock({
    required String sessionId,
    required String userPrompt,
    int maxChars = 10000,
  }) async {
    final snippets = await _repo.searchChunks(sessionId, userPrompt, limit: 6);
    if (snippets.isEmpty) return '';

    final buf = StringBuffer()
      ..writeln(
        'КОНТЕКСТ ИЗ АРТЕФАКТОВ (используй только подтверждённые факты):',
      );
    for (final s in snippets) {
      if (buf.length + s.length + 2 > maxChars) break;
      buf.writeln(s);
      buf.writeln('---');
    }
    return buf.toString();
  }

  static String _fnv1a64Hex(List<int> bytes) {
    var hash = BigInt.parse('cbf29ce484222325', radix: 16);
    final prime = BigInt.parse('100000001b3', radix: 16);
    final mask = BigInt.parse('ffffffffffffffff', radix: 16);
    for (final b in bytes) {
      hash ^= BigInt.from(b);
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }
}
