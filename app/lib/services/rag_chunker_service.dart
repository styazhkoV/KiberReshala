import '../domain/artifact_models.dart';
import '../domain/message_models.dart';

class RagChunk {
  const RagChunk({
    required this.id,
    required this.artifactId,
    required this.chunkIndex,
    required this.content,
    required this.tokenCountEstimate,
  });

  final String id;
  final String artifactId;
  final int chunkIndex;
  final String content;
  final int tokenCountEstimate;

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'artifact_id': artifactId,
        'chunk_index': chunkIndex,
        'content': content,
        'token_count': tokenCountEstimate,
      };
}

class RagChunkerService {
  const RagChunkerService({
    this.chunkSize = 900,
    this.overlap = 140,
  });

  final int chunkSize;
  final int overlap;

  List<RagChunk> chunkArtifact(ArtifactRecord artifact) {
    final source = artifact.extractedText.trim();
    if (source.isEmpty) return const <RagChunk>[];

    final normalized = source.replaceAll(RegExp(r'\r\n?'), '\n');
    final chunks = <RagChunk>[];
    var start = 0;
    var index = 0;

    while (start < normalized.length) {
      final end = (start + chunkSize < normalized.length)
          ? start + chunkSize
          : normalized.length;
      final slice = normalized.substring(start, end).trim();
      if (slice.isNotEmpty) {
        chunks.add(
          RagChunk(
            id: '${artifact.id}-c$index',
            artifactId: artifact.id,
            chunkIndex: index,
            content: slice,
            tokenCountEstimate: (slice.length / 4).ceil(),
          ),
        );
        index++;
      }
      if (end >= normalized.length) break;
      start = (end - overlap).clamp(start + 1, normalized.length);
    }

    return chunks;
  }

  /// Задел под запись диалога по длинному делу в SQLite (case_turns / messages).
  Map<String, dynamic> buildCaseTurnRecord({
    required String caseId,
    required String sessionId,
    required ChatMessage message,
  }) {
    return {
      'id': message.id,
      'case_id': caseId,
      'session_id': sessionId,
      'sender': message.sender,
      'agent_role': message.agentRole,
      'status': message.status.name,
      'content': message.content,
      'created_at': message.createdAt.toIso8601String(),
    };
  }
}