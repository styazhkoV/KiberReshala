import 'dart:convert';
import 'dart:io';

import '../domain/message_models.dart';

class MessagesJsonStore {
  MessagesJsonStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final appData = Platform.environment['APPDATA'] ?? Directory.current.path;
    return File('$appData\\KiberReshala\\messages.json');
  }

  Future<Map<String, List<ChatMessage>>> loadAllBySession() async {
    if (!await _file.exists()) {
      return <String, List<ChatMessage>>{};
    }

    final raw = await _file.readAsString(encoding: utf8);
    if (raw.trim().isEmpty) {
      return <String, List<ChatMessage>>{};
    }

    try {
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final rawMap = decoded['messages_by_session'] is Map<String, dynamic>
          ? decoded['messages_by_session'] as Map<String, dynamic>
          : const <String, dynamic>{};

      final result = <String, List<ChatMessage>>{};
      for (final entry in rawMap.entries) {
        final rawItems = entry.value is List<dynamic>
            ? entry.value as List<dynamic>
            : const <dynamic>[];
        final items =
            rawItems
                .whereType<Map<String, dynamic>>()
                .map(ChatMessage.fromJson)
                .map(
                  (m) => m.status == MessageStatus.streaming
                      ? m.copyWith(
                          status: MessageStatus.cancelled,
                          errorMessage:
                              m.errorMessage ??
                              'Генерация прервана при перезапуске',
                        )
                      : m,
                )
                .toList()
              ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        result[entry.key] = items;
      }
      return result;
    } catch (_) {
      return <String, List<ChatMessage>>{};
    }
  }

  Future<List<ChatMessage>> loadForSession(String sessionId) async {
    final all = await loadAllBySession();
    return all[sessionId] ?? const <ChatMessage>[];
  }

  Future<void> saveForSession(
    String sessionId,
    List<ChatMessage> messages,
  ) async {
    final all = await loadAllBySession();
    all[sessionId] = List<ChatMessage>.from(messages)
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    await saveAllBySession(all);
  }

  Future<void> deleteSession(String sessionId) async {
    final all = await loadAllBySession();
    if (all.remove(sessionId) != null) {
      await saveAllBySession(all);
    }
  }

  Future<void> saveAllBySession(
    Map<String, List<ChatMessage>> bySession,
  ) async {
    await _file.parent.create(recursive: true);
    final serializedMap = <String, dynamic>{
      for (final entry in bySession.entries)
        entry.key: entry.value.map((m) => m.toJson()).toList(),
    };
    final payload = {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'messages_by_session': serializedMap,
    };

    final tmpFile = File('${_file.path}.tmp');
    await tmpFile.writeAsString(
      const JsonEncoder.withIndent('  ').convert(payload),
      encoding: utf8,
      flush: true,
    );
    try {
      await tmpFile.rename(_file.path);
    } catch (_) {
      if (await _file.exists()) {
        await _file.delete();
      }
      await tmpFile.rename(_file.path);
    }
  }
}
