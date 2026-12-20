import 'dart:convert';
import 'dart:io';

import '../domain/session_models.dart';

class SessionsJsonStore {
  SessionsJsonStore({File? file}) : _file = file ?? _defaultFile();

  final File _file;

  static File _defaultFile() {
    final appData = Platform.environment['APPDATA'] ?? Directory.current.path;
    // ignore: unnecessary_brace_in_string_interps
    return File('${appData}\\KiberReshala\\sessions.json');
  }

  Future<List<ChatSession>> loadSessions() async {
    if (!await _file.exists()) {
      final initial = _defaultSessions();
      await saveSessions(initial);
      return initial;
    }

    final raw = await _file.readAsString(encoding: utf8);
    if (raw.trim().isEmpty) {
      final initial = _defaultSessions();
      await saveSessions(initial);
      return initial;
    }

    try {
<<<<<<< HEAD
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final list = (decoded['sessions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(ChatSession.fromJson)
=======
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        throw const FormatException('Invalid sessions JSON');
      }

      final rawSessions = decoded['sessions'];
      if (rawSessions is! List) {
        throw const FormatException('Invalid sessions list');
      }

      final list = rawSessions
          .whereType<Map>()
          .map((item) => ChatSession.fromJson(Map<String, dynamic>.from(item)))
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
          .toList();

      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return list;
    } catch (_) {
      await _backupCorruptFile();
      final initial = _defaultSessions();
      await saveSessions(initial);
      return initial;
    }
  }

  Future<void> saveSessions(List<ChatSession> sessions) async {
    await _file.parent.create(recursive: true);
    final payload = {
      'version': 1,
      'updated_at': DateTime.now().toIso8601String(),
      'sessions': sessions.map((session) => session.toJson()).toList(),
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
  }

  List<ChatSession> _defaultSessions() => [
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

  Future<void> _backupCorruptFile() async {
    if (!await _file.exists()) return;
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final backup = File('${_file.path}.corrupt.$stamp.bak');
    try {
      await _file.copy(backup.path);
    } catch (_) {}
  }
}
