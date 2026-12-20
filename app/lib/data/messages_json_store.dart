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
    if (!await _file.exists()) return {};
    final raw = await _file.readAsString(encoding: utf8);
    if (raw.trim().isEmpty) return {};

    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    final bySession =
        decoded['messages_by_session'] as Map<String, dynamic>? ?? const {};

    final result = <String, List<ChatMessage>>{};
    for (final entry in bySession.entries) {
      final list =
          (entry.value as List<dynamic>? ?? const [])
              .whereType<Map>()
              .map((e) => ChatMessage.fromJson(Map<String, dynamic>.from(e)))
              .toList()
            ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      result[entry.key] = list;
    }
    return result;
  }

  Future<List<ChatMessage>> loadForSession(String sessionId) async {
    final all = await loadAllBySession();
    return all[sessionId] ?? [];
  }

  Future<void> saveForSession(
    String sessionId,
    List<ChatMessage> messages,
  ) async {
    final all = await loadAllBySession();
    all[sessionId] = messages;
    await _writeAll(all);
  }

  Future<void> deleteSession(String sessionId) async {
    final all = await loadAllBySession();
    if (all.remove(sessionId) != null) {
      await _writeAll(all);
    }
  }

  Future<void> _writeAll(Map<String, List<ChatMessage>> all) async {
    await _file.parent.create(recursive: true);
    final payload = {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'messages_by_session': {
        for (final entry in all.entries)
          entry.key: entry.value.map((m) => m.toJson()).toList(),
      },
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
}
