import 'dart:convert';
import 'dart:io';

import '../domain/session_models.dart';

class SessionsJsonStore {
  SessionsJsonStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final appData = Platform.environment['APPDATA'] ?? Directory.current.path;
    return File('$appData\\KiberReshala\\sessions.json');
  }

  Future<List<ChatSession>> loadSessions() async {
    if (!await _file.exists()) {
      final initial = [
        ChatSession(
          id: 'sess-initial',
          title: 'Текущий проект',
          caseId: 'CASE-001',
          stage: 'BUSINESS_REQUIREMENTS',
          activeRoleCode: 'BA',
          shareMemory: true,
          updatedAt: DateTime.now(),
        ),
      ];
      await saveSessions(initial);
      return initial;
    }

    final raw = await _file.readAsString(encoding: utf8);
    if (raw.trim().isEmpty) return [];

    final decoded = jsonDecode(raw);
    if (decoded is! Map) return [];
    final list = (decoded['sessions'] as List<dynamic>? ?? const [])
        .whereType<Map>()
        .map((e) => ChatSession.fromJson(Map<String, dynamic>.from(e)))
        .toList();

    list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return list;
  }

  Future<void> saveSessions(List<ChatSession> sessions) async {
    await _file.parent.create(recursive: true);
    final payload = {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'sessions': sessions.map((s) => s.toJson()).toList(),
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
