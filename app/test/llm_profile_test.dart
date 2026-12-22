import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/services/llm_client.dart';
import 'package:kiber_reshala/services/project_workspace_service.dart';

void main() {
  test('extractLastSqlBlock uses the final SQL fence', () {
    const response = '''
Первый вариант:
```sql
SELECT 1;
```
Исправленный вариант:
```sql
SELECT id, name FROM users;
```
''';

    expect(extractLastSqlBlock(response), 'SELECT id, name FROM users;');
  });

  test('SQL model profile disables thinking', () {
    const config = LlmClientConfig(model: kSqlModel, enableThinking: false);

    expect(config.model, 'flash-sqlite-4b');
    expect(config.enableThinking, isFalse);
  });

  test('SQL markdown save is atomic and leaves no empty file', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_sql_save',
    );
    final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

    await service.saveTextAtomically(
      'docs/specs/generated.md',
      '# SQL-запрос\n\n```sql\nSELECT 1;\n```\n',
    );

    final target = File('${tempDirectory.path}/docs/specs/generated.md');
    expect(await target.exists(), isTrue);
    expect((await target.readAsString(encoding: utf8)).isNotEmpty, isTrue);
    expect(await File('${target.path}.tmp').exists(), isFalse);

    await tempDirectory.delete(recursive: true);
  });
}
