import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/services/coder_file_llm_service.dart';
import 'package:kiber_reshala/services/llm_client.dart';

void main() {
  test('DartPad uses 7B profile by default', () {
    const profile = DartPadProfile.complexCoder;

    expect(profile.modelName, kComplexCoderModel);
  });

  test('DartPad routes SQL prompts and SQL files to flash-sqlite-4b', () {
    final service = DartPadLlmService(profile: DartPadProfile.complexCoder);

    expect(
      service.routeProfile(prompt: 'Построй запрос', filePath: 'schema.sql'),
      DartPadProfile.sqlite,
    );
    expect(
      service.routeProfile(prompt: 'Create table users', filePath: null),
      DartPadProfile.sqlite,
    );
  });

  test('DartPad routes Dart prompts to the selected coder profile', () {
    final service = DartPadLlmService(profile: DartPadProfile.fastCoder);

    expect(
      service.routeProfile(
        prompt: 'Refactor Widget',
        filePath: 'lib/main.dart',
      ),
      DartPadProfile.fastCoder,
    );
  });

  test('extractLastDartBlock uses the final Dart fence', () {
    const response = '''
Первый вариант:
```dart
void first() {}
```
Итоговый вариант:
```dart
void finalRun() {}
```
''';

    expect(extractLastDartBlock(response), 'void finalRun() {}');
  });

  test('CODER explain route uses the 3B model', () {
    final profile = routeCoderFileProfile(
      action: CoderFileAction.explain,
      filePath: 'lib/main.dart',
      prompt: 'Объясни файл',
    );

    expect(profile, DartPadProfile.fastCoder);
    expect(profile.modelName, kCoderModel);
  });

  test('CODER improve route uses the 7B model', () {
    final profile = routeCoderFileProfile(
      action: CoderFileAction.improve,
      filePath: 'lib/main.dart',
      prompt: 'Улучши файл',
    );

    expect(profile, DartPadProfile.complexCoder);
    expect(profile.modelName, kComplexCoderModel);
  });

  test('SQL improve route uses flash-sqlite-4b', () {
    final profile = routeCoderFileProfile(
      action: CoderFileAction.improve,
      filePath: 'schema/users.sql',
      prompt: 'Построй запрос',
    );

    expect(profile, DartPadProfile.sqlite);
    expect(profile.modelName, kSqlModel);
  });

  test('Dart and SQL extraction use the final valid fenced block', () {
    expect(
      extractLastCodedBlock(
        '```dart\nvoid old() {}\n```\n```dart\nvoid latest() {}\n```',
        'dart',
      ),
      'void latest() {}',
    );
    expect(
      extractLastCodedBlock(
        '```sql\nSELECT 1;\n```\n```sql\nSELECT id FROM users;\n```',
        'sql',
      ),
      'SELECT id FROM users;',
    );
  });

  test('improved code remains a preview until explicit application', () {
    final preview = extractLastCodedBlock(
      'Предложение:\n```dart\nvoid applyMe() {}\n```',
      'dart',
    );

    expect(preview, 'void applyMe() {}');
  });
}
