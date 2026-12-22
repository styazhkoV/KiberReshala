import 'dart:convert';
import 'dart:io';

class ProjectWorkspaceSecurityException implements Exception {
  ProjectWorkspaceSecurityException(this.message);
  final String message;

  @override
  String toString() => 'ProjectWorkspaceSecurityException: $message';
}

class ProjectWorkspaceService {
  ProjectWorkspaceService({String? rootPath})
    : _rootDir = Directory(rootPath ?? r'D:\projects\KiberReshala\app');

  Directory _rootDir;

  String get rootPath => _rootDir.absolute.path;

  Future<void> setRootPath(String rootPath) async {
    final normalized = rootPath.trim().replaceAll('/', '\\');
    if (normalized.isEmpty ||
        normalized.startsWith(r'\\') ||
        RegExp(r'^[A-Za-z]:\\').hasMatch(normalized) == false) {
      throw ProjectWorkspaceSecurityException(
        'Рабочая папка должна быть абсолютным локальным каталогом',
      );
    }
    final directory = Directory(normalized);
    if (!await directory.exists()) {
      throw ProjectWorkspaceSecurityException('Рабочая папка не существует');
    }
    _rootDir = directory.absolute;
  }

  static const Set<String> _blockedSegments = {
    '.git',
    '.dart_tool',
    'build',
    '.idea',
    '.vscode',
    '.widget_preview',
    'node_modules',
    'ephemeral',
  };

  static const Set<String> _allowedExtensions = {
    '.dart',
    '.sql',
    '.md',
    '.txt',
    '.json',
    '.yaml',
    '.yml',
    '.ps1',
    '.bat',
    '.py',
    '.js',
    '.ts',
  };

  static const Set<String> _blockedExtensions = {
    '.db',
    '.sqlite',
    '.sqlite3',
    '.gguf',
    '.exe',
    '.dll',
    '.png',
    '.jpg',
    '.jpeg',
    '.gif',
    '.bmp',
    '.zip',
    '.rar',
    '.7z',
  };

  Directory _resolveSafe(String relativePath) {
    final normalizedRoot = _rootDir.absolute.path.replaceAll('/', '\\');
    final cleaned = relativePath.replaceAll('/', '\\').trim();
    if (cleaned.isEmpty ||
        cleaned.startsWith(r'\\') ||
        RegExp(r'^[A-Za-z]:\\').hasMatch(cleaned) ||
        cleaned.split('\\').contains('..')) {
      throw ProjectWorkspaceSecurityException(
        'Выход за пределы корня проекта запрещён: $relativePath',
      );
    }
    final target = File('$normalizedRoot\\$cleaned').absolute;
    final targetPath = target.path.replaceAll('/', '\\');

    final rootPrefix = normalizedRoot.endsWith('\\')
        ? normalizedRoot
        : '$normalizedRoot\\';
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
    String subDir = '',
    int maxFiles = 500,
  }) async {
    final normalizedSubDir = subDir.trim();
    final dir = normalizedSubDir.isEmpty
        ? _rootDir
        : Directory(
            '${_rootDir.path}\\${normalizedSubDir.replaceAll('/', '\\')}',
          );
    if (!await dir.exists()) return <String>[];

    final normalizedRoot = _rootDir.absolute.path.replaceAll('/', '\\');
    final normalizedRootPrefix = normalizedRoot.endsWith('\\')
        ? normalizedRoot
        : '$normalizedRoot\\';
    final results = <String>[];

    await for (final entity in dir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final abs = entity.absolute.path.replaceAll('/', '\\');
      if (!abs.toLowerCase().startsWith(normalizedRootPrefix.toLowerCase())) {
        continue;
      }
      final rel = abs
          .substring(normalizedRootPrefix.length)
          .replaceAll('\\', '/');
      if (rel.split('\\').any(_blockedSegments.contains)) continue;
      if (rel.split('/').any(_blockedSegments.contains)) continue;
      final lowerName = rel.toLowerCase();
      final dotIndex = lowerName.lastIndexOf('.');
      if (dotIndex < 0) continue;
      final extension = lowerName.substring(dotIndex);
      if (_blockedExtensions.contains(extension) ||
          !_allowedExtensions.contains(extension)) {
        continue;
      }
      try {
        final size = await entity.length();
        if (size > 200 * 1024) continue;
      } catch (_) {
        continue;
      }
      results.add(rel);
      if (results.length >= maxFiles) break;
    }

    results.sort((left, right) {
      final leftLower = left.toLowerCase();
      final rightLower = right.toLowerCase();
      final leftPriority = _workspaceSortPriority(leftLower);
      final rightPriority = _workspaceSortPriority(rightLower);
      if (leftPriority != rightPriority) {
        return leftPriority.compareTo(rightPriority);
      }
      return leftLower.compareTo(rightLower);
    });
    return results;
  }

  int _workspaceSortPriority(String relativePath) {
    if (relativePath.startsWith('lib/') ||
        relativePath.startsWith('app/lib/')) {
      return 0;
    }
    if (relativePath.startsWith('test/') ||
        relativePath.startsWith('app/test/')) {
      return 1;
    }
    return 2;
  }

  Future<String> readFile(String relativePath, {int maxChars = 12000}) async {
    final dir = _resolveSafe(relativePath);
    final fileName = relativePath.split(RegExp(r'[/\\]')).last;
    final file = File('${dir.path}\\$fileName');
    if (!await file.exists()) {
      throw FileSystemException('Файл не найден', file.path);
    }
    final size = await file.length();
    if (size > 200 * 1024) {
      throw ProjectWorkspaceSecurityException(
        'Файл больше 200 КБ и не открыт в редакторе',
      );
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

  Future<void> saveTextAtomically(String relativePath, String content) async {
    final dir = _resolveSafe(relativePath);
    final fileName = relativePath.split(RegExp(r'[/\\]')).last;
    final file = File('${dir.path}\\$fileName');
    final tempFile = File('${file.path}.tmp');
    await file.parent.create(recursive: true);
    await tempFile.writeAsString(content, encoding: utf8, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await tempFile.rename(file.path);
  }
}
