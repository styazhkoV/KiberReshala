import 'dart:convert';
import 'dart:io';

import '../domain/message_models.dart';

class MessagesJsonStore {
  MessagesJsonStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final appData = Platform.environment['APPDATA'] ?? Directory.current.path;
    // ignore: unnecessary_brace_in_string_interps
    return File('${appData}\\KiberReshala\\messages.json');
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
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return <String, List<ChatMessage>>{};
      }

      final rawMessages = decoded['messages_by_session'];
      if (rawMessages is! Map) {
        return <String, List<ChatMessage>>{};
      }

      final result = <String, List<ChatMessage>>{};
<<<<<<< HEAD
      for (final entry in rawMap.entries) {
        final items =
            (entry.value as List<dynamic>? ?? const [])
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
=======
      var changed = false;
      for (final entry in rawMessages.entries) {
        if (entry.key is! String || entry.value is! List) {
          continue;
        }

        final items =
            (entry.value as List)
                .whereType<Map>()
                .map(
                  (item) =>
                      ChatMessage.fromJson(Map<String, dynamic>.from(item)),
                )
                .map((message) {
                  if (message.status == MessageStatus.streaming) {
                    changed = true;
                    return message.copyWith(
                      status: MessageStatus.cancelled,
                      errorMessage:
                          message.errorMessage ??
                          'Генерация прервана при перезапуске',
                    );
                  }
                  return message;
                })
                .toList()
              ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
        result[entry.key as String] = items;
      }
      if (changed) {
        await saveAllBySession(result);
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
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
        entry.key: entry.value.map((message) => message.toJson()).toList(),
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
      await tmpFile.copy(_file.path);
      await tmpFile.delete();
    }
<<<<<<< HEAD
    await tmpFile.rename(_file.path);
=======
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
  }
}
