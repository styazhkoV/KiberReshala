import 'dart:io';

class ProjectWorkspaceSecurityException implements Exception {
  ProjectWorkspaceSecurityException(this.message);
  final String message;

  @override
  String toString() => 'ProjectWorkspaceSecurityException: $message';
}

class ProjectWorkspaceService {
  ProjectWorkspaceService({String? rootPath})
      : _rootDir = Directory(rootPath ?? r'C:\src\projects\KiberReshala');

  final Directory _rootDir;

  static const Set<String> _blockedSegments = {
    '.git',
    '.dart_tool',
    'build',
    '.idea',
    '.vscode',
  };

  Directory _resolveSafe(String relativePath) {
    final normalizedRoot = _rootDir.absolute.path.replaceAll('/', '\\');
    final cleaned = relativePath.replaceAll('/', '\\').trim();
    final target = File('$normalizedRoot\\$cleaned').absolute;
    final targetPath = target.path.replaceAll('/', '\\');

    final rootPrefix =
    normalizedRoot.endsWith('\\') ? normalizedRoot : '$normalizedRoot\\';
    if (!targetPath.toLowerCase().startsWith(rootPrefix.toLowerCase())) {
      throw ProjectWorkspaceSecurityException(
        'Выход за пределы корня проекта запрещён: $relativePath',
      );
    }

    final parts = targetPath
        .substring(rootPrefix.length)
        .split('\\')
        .where((p) => p.isNotEmpty);
    for (final part in parts) {
      if (_blockedSegments.contains(part)) {
        throw ProjectWorkspaceSecurityException(
          'Доступ к служебной директории запрещён: $part',
        );
      }
    }
    return target.parent;
  }

  Future<List<String>> listFiles({
    String subDir = 'app/lib',
    int maxFiles = 120,
  }) async {
    final dir = Directory('${_rootDir.path}\\${subDir.replaceAll('/', '\\')}');
    if (!await dir.exists()) return const [];

    final rootPrefix = '${_rootDir.absolute.path}\\'.toLowerCase();
    final results = <String>[];

    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final abs = entity.absolute.path.replaceAll('/', '\\');
      final lower = abs.toLowerCase();
      if (!lower.startsWith(rootPrefix)) continue;

      final rel = abs.substring(rootPrefix.length);
      if (rel.split('\\').any(_blockedSegments.contains)) continue;
      if (rel.endsWith('.gguf') || rel.endsWith('.exe')) continue;

      results.add(rel.replaceAll('\\', '/'));
      if (results.length >= maxFiles) break;
    }
    return results;
  }

  Future<String> readFile(String relativePath, {int maxChars = 12000}) async {
    final dir = _resolveSafe(relativePath);
    final fileName = relativePath.split(RegExp(r'[/\\]')).last;
    final file = File('${dir.path}\\$fileName');
    if (!await file.exists()) {
      throw FileSystemException('Файл не найден', file.path);
    }
    final text = await file.readAsString();
    if (text.length <= maxChars) return text;
    return '${text.substring(0, maxChars)}\n... [обрезано, всего ${text.length} символов]';
  }

  Future<void> applyFileContent(String relativePath, String content) async {
    final dir = _resolveSafe(relativePath);
    final fileName = relativePath.split(RegExp(r'[/\\]')).last;
    final file = File('${dir.path}\\$fileName');
    await file.parent.create(recursive: true);
    await file.writeAsString(content, flush: true);
  }
}