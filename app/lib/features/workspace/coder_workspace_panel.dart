import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';

import '../../services/execution_log_service.dart';
import '../../services/project_workspace_service.dart';
import '../../domain/message_models.dart';
import 'coder_mode_panel.dart';

const kExplainFilePrompt =
    'Объясни открытый файл, опиши назначение ключевых функций и предложи улучшения.';

String buildCoderFileContext(String relativePath, String content) {
  return 'Путь: $relativePath\n\nТекущий файл:\n$content';
}

class CoderWorkspacePanel extends StatefulWidget {
  const CoderWorkspacePanel({
    super.key,
    required this.logService,
    required this.onSendPrompt,
    required this.caseId,
    required this.sessionId,
    required this.onFileContextChanged,
    this.workspace,
    this.messages = const <ChatMessage>[],
    this.suggestedCode,
    this.suggestedSql,
  });

  final ExecutionLogService logService;
  final Future<void> Function(String prompt, String? fileContext) onSendPrompt;
  final String caseId;
  final String sessionId;
  final void Function(String? fileContext) onFileContextChanged;
  final ProjectWorkspaceService? workspace;
  final List<ChatMessage> messages;
  final String? suggestedCode;
  final String? suggestedSql;

  @override
  State<CoderWorkspacePanel> createState() => _CoderWorkspacePanelState();
}

class _CoderWorkspacePanelState extends State<CoderWorkspacePanel> {
  late final ProjectWorkspaceService _workspace =
      widget.workspace ?? ProjectWorkspaceService();
  final TextEditingController _filterController = TextEditingController();
  final TextEditingController _editorController = TextEditingController();
  final TextEditingController _chatController = TextEditingController();
  final ScrollController _chatScrollController = ScrollController();
  List<String> _files = const <String>[];
  String? _openPath;
  String _savedContent = '';
  String? _warning;
  bool _loading = false;
  bool _showCoderMode = false;

  @override
  void initState() {
    super.initState();
    _refreshTree();
  }

  @override
  void dispose() {
    _filterController.dispose();
    _editorController.dispose();
    _chatController.dispose();
    _chatScrollController.dispose();
    super.dispose();
  }

  bool get _isModified =>
      _openPath != null && _editorController.text != _savedContent;

  Future<void> _refreshTree() async {
    setState(() => _loading = true);
    final files = await _workspace.listFiles(maxFiles: 500);
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
    widget.logService.info(
      ExecutionLogSource.ui,
      'Проводник обновлён: ${_files.length} файлов',
    );
  }

  Future<void> _openFile(String relativePath) async {
    setState(() {
      _warning = null;
      _loading = true;
    });
    try {
      final content = await _workspace.readFile(relativePath);
      if (!mounted) return;
      setState(() {
        _openPath = relativePath;
        _savedContent = content;
        _editorController.text = content;
        _editorController.selection = TextSelection.collapsed(
          offset: content.length,
        );
        _loading = false;
      });
      widget.onFileContextChanged(
        'Путь: $relativePath\n\nТекущий файл:\n$content',
      );
      widget.logService.info(
        ExecutionLogSource.ui,
        'Открыт файл: $relativePath',
      );
    } on ProjectWorkspaceSecurityException catch (error) {
      if (!mounted) return;
      setState(() {
        _warning = error.message;
        _loading = false;
      });
      widget.logService.warn(
        ExecutionLogSource.ui,
        'Файл не открыт: $relativePath. ${error.message}',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _warning = 'Не удалось открыть файл: $error';
        _loading = false;
      });
      widget.logService.error(
        ExecutionLogSource.ui,
        'Ошибка открытия $relativePath: $error',
      );
    }
  }

  Future<void> _saveFile() async {
    final openPath = _openPath;
    if (openPath == null) return;
    try {
      await _workspace.applyFileContent(openPath, _editorController.text);
      if (!mounted) return;
      setState(() => _savedContent = _editorController.text);
      widget.logService.info(ExecutionLogSource.ui, 'Файл сохранён: $openPath');
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось сохранить файл: $error');
      widget.logService.error(
        ExecutionLogSource.ui,
        'Ошибка сохранения $openPath: $error',
      );
    }
  }

  void _resetFile() {
    final openPath = _openPath;
    if (openPath == null) return;
    _editorController.text = _savedContent;
    _editorController.selection = TextSelection.collapsed(
      offset: _savedContent.length,
    );
    setState(() => _warning = null);
    widget.logService.warn(
      ExecutionLogSource.ui,
      'Изменения сброшены к диску: $openPath',
    );
  }

  Future<void> _chooseProjectRoot() async {
    if (_isModified) {
      final confirm = await showDialog<bool>(
        context: context,
        barrierColor: const Color(0xE6050806),
        builder: (dialogContext) => AlertDialog(
          backgroundColor: const Color(0xFF101713),
          title: const Text('Сменить папку проекта'),
          content: const Text(
            'Есть несохранённые изменения. Сбросить буфер и открыть другую папку?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Сбросить и сменить'),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    final selected = await FilePicker.platform.getDirectoryPath(
      dialogTitle: 'Выберите папку проекта',
    );
    if (selected == null || selected.trim().isEmpty) {
      widget.logService.info(
        ExecutionLogSource.ui,
        'Смена рабочей папки отменена',
      );
      return;
    }

    try {
      await _workspace.setRootPath(selected);
      if (!mounted) return;
      setState(() {
        _openPath = null;
        _savedContent = '';
        _editorController.clear();
        _warning = null;
        _files = const <String>[];
      });
      widget.onFileContextChanged(null);
      await _refreshTree();
      widget.logService.info(
        ExecutionLogSource.ui,
        'Смена рабочей папки: ${_workspace.rootPath}',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось сменить папку: $error');
      widget.logService.error(
        ExecutionLogSource.ui,
        'Ошибка смены рабочей папки: $error',
      );
    }
  }

  Future<void> _sendPrompt([String? preset]) async {
    final prompt = preset ?? _chatController.text.trim();
    if (prompt.isEmpty) return;
    final openPath = _openPath;
    if (openPath == null) {
      setState(() => _warning = 'Сначала откройте файл');
      widget.logService.warn(
        ExecutionLogSource.llm,
        'Запрос не отправлен: файл не открыт',
      );
      return;
    }
    final content = _editorController.text;
    if (content.trim().isEmpty) {
      setState(() => _warning = 'Открытый файл пуст');
      widget.logService.warn(
        ExecutionLogSource.llm,
        'Запрос не отправлен: открытый файл пуст',
      );
      return;
    }
    if (content.length > 200 * 1024) {
      setState(() => _warning = 'Файл больше 200 КБ');
      widget.logService.warn(
        ExecutionLogSource.llm,
        'Запрос не отправлен: файл больше 200 КБ',
      );
      return;
    }
    final fileContext = buildCoderFileContext(openPath, content);
    widget.logService.info(
      ExecutionLogSource.llm,
      'Запуск запроса для файла: $openPath',
    );
    try {
      await widget.onSendPrompt(prompt, fileContext);
      widget.logService.info(
        ExecutionLogSource.llm,
        'Запрос для файла завершён: $openPath',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось выполнить запрос: $error');
      widget.logService.error(
        ExecutionLogSource.llm,
        'Ошибка запроса для файла $openPath: $error',
      );
    }
    _chatController.clear();
  }

  Future<void> _applySuggestedCode() async {
    final openPath = _openPath;
    final suggestedCode = widget.suggestedCode;
    if (openPath == null || suggestedCode == null || suggestedCode.isEmpty) {
      return;
    }

    try {
      await _workspace.applyFileContent(openPath, suggestedCode);
      if (!mounted) return;
      setState(() {
        _editorController.text = suggestedCode;
        _savedContent = suggestedCode;
        _warning = null;
      });
      widget.logService.info(
        ExecutionLogSource.ui,
        'Предложенный код применён к файлу: $openPath',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось применить код: $error');
      widget.logService.error(
        ExecutionLogSource.ui,
        'Ошибка применения кода $openPath: $error',
      );
    }
  }

  Future<void> _saveSqlAsMarkdown() async {
    final sql = widget.suggestedSql;
    if (sql == null || sql.trim().isEmpty) return;
    final timestamp = DateTime.now();
    final stamp =
        '${timestamp.year}${timestamp.month.toString().padLeft(2, '0')}'
        '${timestamp.day.toString().padLeft(2, '0')}_'
        '${timestamp.hour.toString().padLeft(2, '0')}'
        '${timestamp.minute.toString().padLeft(2, '0')}'
        '${timestamp.second.toString().padLeft(2, '0')}';
    final target = 'docs/specs/sql_$stamp.md';
    final source = _openPath ?? 'не указан';
    final content =
        '# SQL-запрос\n\n'
        '- case_id: ${widget.caseId}\n'
        '- session_id: ${widget.sessionId}\n'
        '- дата: ${timestamp.toIso8601String()}\n'
        '- модель: flash-sqlite-4b\n'
        '- файл/схема: $source\n'
        '- needs_review: true\n\n'
        '```sql\n$sql\n```\n';
    try {
      await _workspace.saveTextAtomically(target, content);
      widget.logService.info(
        ExecutionLogSource.rag,
        'SQL сохранён для проверки: $target',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось сохранить SQL: $error');
      widget.logService.error(
        ExecutionLogSource.rag,
        'Ошибка сохранения SQL в markdown: $error',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _filterController.text.trim().toLowerCase();
    final visibleFiles = query.isEmpty
        ? _files
        : _files.where((file) => file.toLowerCase().contains(query)).toList();

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF101713),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF28382F)),
      ),
      child: Column(
        children: [
          Expanded(
            flex: 3,
            child: Row(
              children: [
                SizedBox(width: 220, child: _buildExplorer(visibleFiles)),
                const VerticalDivider(width: 1),
                Expanded(
                  child: _showCoderMode
                      ? CoderModePanel(
                          workspace: _workspace,
                          logService: widget.logService,
                          initialPath: _openPath,
                          initialContent: _editorController.text,
                          onClose: () => setState(() => _showCoderMode = false),
                        )
                      : _buildEditor(),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(flex: 2, child: _buildChat()),
        ],
      ),
    );
  }

  Widget _buildExplorer(List<String> files) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 4, 6),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Проводник',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: 'Обновить дерево',
                onPressed: _loading ? null : _refreshTree,
                icon: const Icon(Icons.refresh, size: 16),
              ),
              IconButton(
                tooltip: 'Сменить папку проекта',
                onPressed: _loading ? null : _chooseProjectRoot,
                icon: const Icon(Icons.folder_open, size: 16),
              ),
            ],
          ),
        ),
        Tooltip(
          message: _workspace.rootPath,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 4),
            child: Text(
              _workspace.rootPath,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF9FB0A5), fontSize: 10),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: TextField(
            controller: _filterController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search, size: 16),
              hintText: 'Фильтр файла',
            ),
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: files.isEmpty
              ? const Center(
                  child: Text(
                    'Файлы не найдены',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              : ListView.builder(
                  itemCount: files.length,
                  itemBuilder: (context, index) {
                    final file = files[index];
                    final selected = file == _openPath;
                    return ListTile(
                      dense: true,
                      selected: selected,
                      title: Text(
                        file,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                      onTap: () => _openFile(file),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEditor() {
    final openPath = _openPath;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  openPath ?? 'Файл не открыт',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed: () => setState(() => _showCoderMode = true),
                icon: const Icon(Icons.integration_instructions, size: 16),
                label: const Text('Режим кодер'),
              ),
              Text(
                openPath == null ? '' : (_isModified ? 'изменён' : 'сохранён'),
                style: TextStyle(
                  color: _isModified
                      ? const Color(0xFFF0A36B)
                      : const Color(0xFF9FB0A5),
                  fontSize: 11,
                ),
              ),
              IconButton(
                tooltip: 'Сбросить к диску',
                onPressed: openPath == null ? null : _resetFile,
                icon: const Icon(Icons.undo, size: 16),
              ),
              FilledButton.icon(
                onPressed: openPath == null || !_isModified ? null : _saveFile,
                icon: const Icon(Icons.save, size: 16),
                label: const Text('Сохранить'),
              ),
            ],
          ),
        ),
        if (_warning != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Text(
              _warning!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFFF0A36B), fontSize: 12),
            ),
          ),
        Expanded(
          child: openPath == null
              ? const Center(
                  child: Text(
                    'Выберите файл в проводнике',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                )
              : TextField(
                  controller: _editorController,
                  onChanged: (_) => setState(() {}),
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  keyboardType: TextInputType.multiline,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12,
                    height: 1.35,
                  ),
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    contentPadding: EdgeInsets.all(10),
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildChat() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 6, 10, 4),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _openPath == null ? 'Чат CODER' : 'Чат · ${_openPath!}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              TextButton.icon(
                onPressed: _openPath == null
                    ? null
                    : () => _sendPrompt(kExplainFilePrompt),
                icon: const Icon(Icons.psychology_alt, size: 16),
                label: const Text('Объяснить файл'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            controller: _chatScrollController,
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            children: [
              const Text(
                'Промпт для агента: анализ и правки будут привязаны к открытому файлу.',
                style: TextStyle(fontSize: 12, color: Color(0xFF9FB0A5)),
              ),
              if (widget.suggestedCode != null &&
                  widget.suggestedCode!.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _applySuggestedCode,
                        icon: const Icon(Icons.auto_fix_high, size: 16),
                        label: const Text('Применить к открытому файлу'),
                      ),
                      if (widget.suggestedSql != null &&
                          widget.suggestedSql!.isNotEmpty)
                        OutlinedButton.icon(
                          onPressed: _saveSqlAsMarkdown,
                          icon: const Icon(Icons.save_alt, size: 16),
                          label: const Text('Сохранить SQL в .md'),
                        ),
                    ],
                  ),
                ),
              for (final message
                  in widget.messages.reversed.take(8).toList().reversed)
                Container(
                  margin: const EdgeInsets.only(top: 6),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFF16211B),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF28382F)),
                  ),
                  child: SelectableText(
                    '${message.sender == 'user' ? 'Пользователь' : message.agentRole}: ${message.content}',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _chatController,
                  onSubmitted: (_) => _sendPrompt(),
                  decoration: const InputDecoration(
                    isDense: true,
                    hintText: 'Задайте задачу CODER...',
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Отправить',
                onPressed: () => _sendPrompt(),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
