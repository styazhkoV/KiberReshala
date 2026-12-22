import 'llm_client.dart';

enum DartPadProfile {
  complexCoder,
  fastCoder,
  sqlite;

  String get modelName => switch (this) {
    DartPadProfile.complexCoder => kComplexCoderModel,
    DartPadProfile.fastCoder => kCoderModel,
    DartPadProfile.sqlite => kSqlModel,
  };
}

typedef CoderFileProfile = DartPadProfile;
typedef CoderFileLlmService = DartPadLlmService;

enum CoderFileAction {
  explain,
  improve;

  String get modelProfileLabel => switch (this) {
    CoderFileAction.explain => kCoderModel,
    CoderFileAction.improve => kComplexCoderModel,
  };
}

DartPadProfile routeCoderFileProfile({
  required CoderFileAction action,
  required String filePath,
  required String prompt,
}) {
  final lowerPath = filePath.toLowerCase();
  final lowerPrompt = prompt.toLowerCase();
  final isSql =
      lowerPath.endsWith('.sql') ||
      lowerPath.endsWith('.db') ||
      lowerPath.endsWith('.sqlite') ||
      lowerPath.endsWith('.sqlite3') ||
      lowerPrompt.contains('sqlite') ||
      lowerPrompt.contains('ddl') ||
      lowerPrompt.contains('create table');
  if (isSql) return DartPadProfile.sqlite;
  return action == CoderFileAction.explain
      ? DartPadProfile.fastCoder
      : DartPadProfile.complexCoder;
}

String? extractLastCodedBlock(String response, String language) {
  final matches = RegExp(
    '```$language\\s*\\n([\\s\\S]*?)\\n```',
    caseSensitive: false,
  ).allMatches(response);
  if (matches.isEmpty) return null;
  final code = matches.last.group(1)?.trim();
  return code == null || code.isEmpty ? null : code;
}

String? extractLastDartBlock(String response) {
  final matches = RegExp(
    r'```dart\s*\n([\s\S]*?)\n```',
    caseSensitive: false,
  ).allMatches(response);
  if (matches.isEmpty) return null;
  final code = matches.last.group(1)?.trim();
  return code == null || code.isEmpty ? null : code;
}

class DartPadLlmService {
  DartPadLlmService({
    LlmClient? client,
    this.profile = DartPadProfile.complexCoder,
  }) : _client =
           client ??
           LlmClient(
             config: const LlmClientConfig(
               model: kComplexCoderModel,
               baseUrl: 'http://127.0.0.1:11434',
               mode: LlmBackendMode.ollama,
             ),
           );

  final LlmClient _client;
  final DartPadProfile profile;

  DartPadProfile routeProfile({required String prompt, String? filePath}) {
    final lowerPrompt = prompt.toLowerCase();
    final lowerPath = filePath?.toLowerCase() ?? '';
    final looksLikeSql =
        lowerPath.endsWith('.sql') ||
        lowerPrompt.contains('sqlite') ||
        lowerPrompt.contains('ddl') ||
        lowerPrompt.contains('create table') ||
        lowerPrompt.contains('select ');
    if (looksLikeSql) return DartPadProfile.sqlite;
    return profile;
  }

  Stream<String> streamPrompt({
    required String prompt,
    required String fileContext,
    DartPadProfile? profileOverride,
    String? filePath,
  }) {
    final selectedProfile =
        profileOverride ?? routeProfile(prompt: prompt, filePath: filePath);
    final selectedClient = LlmClient(
      config: _client.config.copyWith(
        model: selectedProfile.modelName,
        enableThinking: selectedProfile == DartPadProfile.sqlite ? false : null,
      ),
    );
    final systemMessage = selectedProfile == DartPadProfile.sqlite
        ? 'SQLite Text-to-SQL: только чтение, только таблицы и колонки из схемы и активных INDEXED-артефактов. Запрещены DML/DDL. Итоговый запрос помести в последний блок ```sql ... ```.'
        : 'Ты CODER-агент для Dart/Flutter. Предлагай точные изменения, не применяй их молча и помести итоговый Dart-код в последний блок ```dart ... ```.';
    return selectedClient.streamChat(
      messages: <LlmMessage>[
        LlmMessage(role: 'system', content: systemMessage),
        LlmMessage(role: 'system', content: fileContext),
        LlmMessage(role: 'user', content: prompt),
      ],
      modelOverride: selectedProfile.modelName,
    );
  }

  Stream<String> streamExplain({
    required String prompt,
    required String fileContext,
    required String filePath,
  }) {
    return streamPrompt(
      prompt: 'Объясни назначение и работу файла кратко и точно. Опиши контракты, побочные эффекты и риски. Не изменяй код.',
      fileContext: fileContext,
      profileOverride: routeCoderFileProfile(
        action: CoderFileAction.explain,
        filePath: filePath,
        prompt: prompt,
      ),
      filePath: filePath,
    );
  }

  Stream<String> streamImprove({
    required String prompt,
    required String fileContext,
    required String filePath,
  }) {
    return streamPrompt(
      prompt:
          '$prompt Предложи улучшение или рефакторинг. Не применяй изменения. Помести итоговый вариант в последний блок ```dart или ```sql для соответствующего типа файла.',
      fileContext: fileContext,
      profileOverride: routeCoderFileProfile(
        action: CoderFileAction.improve,
        filePath: filePath,
        prompt: prompt,
      ),
      filePath: filePath,
    );
  }
}
