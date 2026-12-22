import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/features/workspace/coder_workspace_panel.dart';
import 'package:kiber_reshala/services/project_workspace_service.dart';

void main() {
  test('workspace service rejects path traversal', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_workspace',
    );
    final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

    await expectLater(
      service.readFile('../outside.txt'),
      throwsA(isA<ProjectWorkspaceSecurityException>()),
    );

    await tempDirectory.delete(recursive: true);
  });

  test('workspace service reads and saves a file inside root', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_workspace',
    );
    await Directory('${tempDirectory.path}/lib').create(recursive: true);
    final file = File('${tempDirectory.path}/lib/sample.dart');
    await file.writeAsString('before');
    final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

    expect(await service.readFile('lib/sample.dart'), 'before');
    await service.applyFileContent('lib/sample.dart', 'after');
    expect(await file.readAsString(), 'after');

    await tempDirectory.delete(recursive: true);
  });

  test('workspace file tree excludes blocked directories', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_workspace',
    );
    await Directory('${tempDirectory.path}/lib').create(recursive: true);
    await Directory('${tempDirectory.path}/build').create(recursive: true);
    await Directory('${tempDirectory.path}/.git').create(recursive: true);
    await File('${tempDirectory.path}/lib/ok.dart')
        .writeAsString('void main() {}');
    await File('${tempDirectory.path}/build/blocked.dart')
        .writeAsString('blocked');
    await File('${tempDirectory.path}/.git/blocked.dart')
        .writeAsString('blocked');
    final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

    final files = await service.listFiles(subDir: 'lib');

    expect(files, contains('lib/ok.dart'));
    expect(files.any((file) => file.contains('build')), isFalse);
    expect(files.any((file) => file.contains('.git')), isFalse);

    await tempDirectory.delete(recursive: true);
  });

  test('workspace service switches to an existing root', () async {
    final firstDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_root_one',
    );
    final secondDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_root_two',
    );
    final service = ProjectWorkspaceService(rootPath: firstDirectory.path);

    await service.setRootPath(secondDirectory.path);

    expect(
      service.rootPath,
      secondDirectory.absolute.path.replaceAll('/', '\\'),
    );

    await firstDirectory.delete(recursive: true);
    await secondDirectory.delete(recursive: true);
  });

  test('parent folder scan finds dart files under app/lib', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_parent',
    );
    await Directory('${tempDirectory.path}/app/lib').create(recursive: true);
    await Directory('${tempDirectory.path}/app/build').create(recursive: true);
    await File('${tempDirectory.path}/app/lib/main.dart')
        .writeAsString('void main() {}');
    await File('${tempDirectory.path}/app/build/generated.dart')
        .writeAsString('void generated() {}');
    final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

    final files = await service.listFiles(maxFiles: 500);

    expect(files, contains('app/lib/main.dart'));
    expect(files.any((file) => file.contains('build/')), isFalse);

    await tempDirectory.delete(recursive: true);
  });

  test(
    'arbitrary folder scan finds text and code files without lib/test',
    () async {
      final tempDirectory = await Directory.systemTemp.createTemp(
        'kiber_reshala_arbitrary',
      );
      await Directory('${tempDirectory.path}/schema').create(recursive: true);
      await Directory('${tempDirectory.path}/docs').create(recursive: true);
      await File('${tempDirectory.path}/schema/query.sql')
          .writeAsString('SELECT 1;');
      await File('${tempDirectory.path}/docs/readme.md')
          .writeAsString('# Readme');
      await File('${tempDirectory.path}/script.dart')
          .writeAsString('void main() {}');
      await File('${tempDirectory.path}/image.png')
          .writeAsBytes(<int>[0, 1, 2, 3]);
      final service = ProjectWorkspaceService(rootPath: tempDirectory.path);

      final files = await service.listFiles(maxFiles: 500);

      expect(files, contains('schema/query.sql'));
      expect(files, contains('docs/readme.md'));
      expect(files, contains('script.dart'));
      expect(files, isNot(contains('image.png')));
      expect(await service.readFile('schema/query.sql'), 'SELECT 1;');
      expect(await service.readFile('docs/readme.md'), '# Readme');

      await tempDirectory.delete(recursive: true);
    },
  );

  test('CODER explain-file preset builds prompt and file context', () {
    final context = buildCoderFileContext('lib/sample.dart', 'void main() {}');

    expect(kExplainFilePrompt, contains('Объясни открытый файл'));
    expect(context, contains('Путь: lib/sample.dart'));
    expect(context, contains('void main() {}'));
  });
}
