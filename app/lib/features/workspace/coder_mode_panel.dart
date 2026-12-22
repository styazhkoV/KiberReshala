import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../services/coder_file_llm_service.dart';
import '../../services/execution_log_service.dart';
import '../../services/project_workspace_service.dart';

class CoderModePanel extends StatefulWidget {
  const CoderModePanel({
    super.key,
    required this.workspace,
    required this.logService,
    this.initialPath,
    this.initialContent,
    this.dartPadUrl,
    this.onClose,
  });

  final ProjectWorkspaceService workspace;
  final ExecutionLogService logService;
  final String? initialPath;
  final String? initialContent;
  final String? dartPadUrl;
  final VoidCallback? onClose;

  @override
  State<CoderModePanel> createState() => _CoderModePanelState();
}

class _CoderModePanelState extends State<CoderModePanel> {
  static const background = Color(0xFF0B100D);
  static const panel = Color(0xFF111813);
  static const border = Color(0xFF28382F);
  static const sage = Color(0xFF8FB38A);
  static const success = Color(0xFF4ADE80);
  static const warning = Color(0xFFF0A36B);

  late final TextEditingController _editorController;
  final TextEditingController _promptController = TextEditingController();
  final TextEditingController _filterController = TextEditingController();
  final ScrollController _consoleScrollController = ScrollController();
  final List<String> _consoleLines = <String>[];
  final DartPadLlmService _llmService = DartPadLlmService();
  List<String> _files = const <String>[];
  String? _openPath;
  String _savedContent = '';
  String? _warning;
  DartPadProfile _profile = DartPadProfile.complexCoder;
  String? _improvedPreview;
  bool _loading = false;
  bool _running = false;
  int _selectedBottomTab = 0;
  Process? _runningProcess;

  bool get _isModified =>
      _openPath != null && _editorController.text != _savedContent;

  @override
  void initState() {
    super.initState();
    _editorController = _DartSyntaxEditingController(
      text: widget.initialContent ?? '',
    );
    _openPath = widget.initialPath;
    _savedContent = widget.initialContent ?? '';
    _refreshFiles();
  }

  @override
  void dispose() {
    _runningProcess?.kill();
    _promptController.dispose();
    _filterController.dispose();
    _consoleScrollController.dispose();
    _editorController.dispose();
    super.dispose();
  }

  Future<void> _refreshFiles() async {
    setState(() => _loading = true);
    final files = await widget.workspace.listFiles(maxFiles: 500);
    if (!mounted) return;
    setState(() {
      _files = files;
      _loading = false;
    });
  }

  Future<void> _openFile(String path) async {
    setState(() {
      _loading = true;
      _warning = null;
    });
    try {
      final content = await widget.workspace.readFile(path);
      if (!mounted) return;
      setState(() {
        _openPath = path;
        _savedContent = content;
        _editorController.text = content;
        _loading = false;
      });
      widget.logService.info(
        ExecutionLogSource.ui,
        'Режим кодер: открыт файл: $path',
      );
    } on ProjectWorkspaceSecurityException catch (error) {
      if (!mounted) return;
      setState(() {
        _warning = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _warning = 'Не удалось открыть файл: $error';
        _loading = false;
      });
    }
  }

  Future<void> _saveFile() async {
    final openPath = _openPath;
    if (openPath == null) return;
    try {
      await widget.workspace.applyFileContent(openPath, _editorController.text);
      if (!mounted) return;
      setState(() => _savedContent = _editorController.text);
      widget.logService.info(
        ExecutionLogSource.ui,
        'Режим кодер: сохранён файл: $openPath',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _warning = 'Не удалось сохранить файл: $error');
      widget.logService.error(
        ExecutionLogSource.ui,
        'Режим кодер: ошибка сохранения: $error',
      );
    }
  }

  void _resetFile() {
    final openPath = _openPath;
    if (openPath == null) return;
    _editorController.text = _savedContent;
    setState(() => _warning = null);
    widget.logService.warn(
      ExecutionLogSource.ui,
      'Режим кодер: сброс изменений: $openPath',
    );
  }

  Future<void> _run() async {
    final openPath = _openPath;
    if (openPath == null || !openPath.toLowerCase().endsWith('.dart')) {
      _appendConsole('Run', 'Откройте Dart-файл перед запуском', warning: true);
      return;
    }
    await _stop();
    setState(() => _running = true);
    _appendConsole('Run', 'Запуск dart run $openPath');
    try {
      final process = await Process.start(
        'dart',
        <String>['run', openPath],
        workingDirectory: widget.workspace.rootPath,
        runInShell: true,
      );
      _runningProcess = process;
      process.stdout
          .transform(const SystemEncoding().decoder)
          .listen((line) => _appendConsole('stdout', line.trimRight()));
      process.stderr
          .transform(const SystemEncoding().decoder)
          .listen((line) => _appendConsole('stderr', line.trimRight()));
      final exitCode = await process.exitCode;
      if (!mounted) return;
      setState(() => _running = false);
      _runningProcess = null;
      _appendConsole(
        'Run',
        'Процесс завершён с кодом $exitCode',
        warning: exitCode != 0,
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _running = false);
      _appendConsole('Run', 'Ошибка запуска: $error', warning: true);
    }
  }

  Future<void> _stop() async {
    final process = _runningProcess;
    if (process == null) return;
    widget.logService.warn(
      ExecutionLogSource.ui,
      'Режим кодер: процесс остановлен пользователем',
    );
    process.kill();
    _runningProcess = null;
    if (mounted) setState(() => _running = false);
  }

  void _applyImprovedPreview() {
    final preview = _improvedPreview;
    final openPath = _openPath;
    if (preview == null || openPath == null) return;
    _editorController.text = preview;
    setState(() => _improvedPreview = null);
    widget.logService.info(
      ExecutionLogSource.ui,
      'Ручное применение предложения CODER к файлу: $openPath',
    );
  }

  Future<void> _restart() async {
    await _stop();
    await _run();
  }

  void _appendConsole(String source, String message, {bool warning = false}) {
    final timestamp = DateTime.now();
    final time =
        '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}';
    if (!mounted) {
      _consoleLines.add('$time $source $message');
      return;
    }
    setState(() => _consoleLines.add('$time $source $message'));
    widget.logService.add(
      level: warning ? ExecutionLogLevel.warn : ExecutionLogLevel.info,
      source: ExecutionLogSource.ui,
      message: 'Режим кодер $source: $message',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_consoleScrollController.hasClients) return;
      _consoleScrollController.jumpTo(
        _consoleScrollController.position.maxScrollExtent,
      );
    });
  }

  Future<void> _sendImprovePrompt() async {
    await _sendCoderPrompt(CoderFileAction.improve);
  }

  Future<void> _sendExplainPrompt() async {
    await _sendCoderPrompt(CoderFileAction.explain);
  }

  Future<void> _sendCoderPrompt(CoderFileAction action) async {
    final prompt = _promptController.text.trim();
    final effectivePrompt = prompt.isEmpty
        ? 'Объясни назначение и работу открытого файла'
        : prompt;
    if (_openPath == null) {
      _appendConsole('LLM', 'Файл не открыт', warning: true);
      return;
    }
    final content = _editorController.text.trim();
    if (content.isEmpty) {
      _appendConsole('LLM', 'Открытый файл пуст', warning: true);
      return;
    }
    if (content.length > 200 * 1024) {
      _appendConsole('LLM', 'Файл больше 200 КБ', warning: true);
      return;
    }
    final profile = routeCoderFileProfile(
      action: action,
      prompt: effectivePrompt,
      filePath: _openPath!,
    );
    setState(() => _profile = profile);
    final sourceText = _editorController.text;
    final contextText = sourceText.length > 60000
        ? '${sourceText.substring(0, 60000)}\n... [контекст обрезан до 60000 символов]'
        : sourceText;
    if (sourceText.length > 60000) {
      _appendConsole(
        'LLM',
        'Контекст обрезан до 60000 символов',
        warning: true,
      );
    }
    final fileContext =
        'Путь: $_openPath\n\nТекущий файл:\n$contextText';
    _appendConsole('LLM', 'Запрос: ${profile.modelName}');
    final buffer = StringBuffer();
    try {
      await for (final chunk in (action == CoderFileAction.explain
          ? _llmService.streamExplain(
              prompt: effectivePrompt,
              fileContext: fileContext,
              filePath: _openPath!,
            )
          : _llmService.streamImprove(
              prompt: effectivePrompt,
              fileContext: fileContext,
              filePath: _openPath!,
            ))) {
        buffer.write(chunk);
      }
      final language = _openPath!.toLowerCase().endsWith('.sql')
          ? 'sql'
          : 'dart';
      final suggestedCode = extractLastCodedBlock(
        buffer.toString(),
        language,
      );
      _appendConsole(
        'LLM',
        action == CoderFileAction.explain
            ? 'Explain завершён: ${profile.modelName}'
            : suggestedCode == null
            ? 'Improve завершён, валидный блок $language не найден'
            : 'Improve предложил блок $language, применение требует подтверждения',
      );
      setState(() {
        _improvedPreview =
            action == CoderFileAction.improve ? suggestedCode : null;
      });
    } catch (error) {
      _appendConsole(
        'LLM',
        'Ошибка $action: $error',
        warning: true,
      );
    }
  }
  }

  @override
  Widget build(BuildContext context) {
    final query = _filterController.text.trim().toLowerCase();
    final visibleFiles = query.isEmpty
        ? _files
        : _files.where((file) => file.toLowerCase().contains(query)).toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final showRight = constraints.maxWidth >= 900;
        return Container(
          color: background,
          child: Row(
            children: [
              SizedBox(
                width: constraints.maxWidth < 700 ? 150 : 190,
                child: _buildExplorer(visibleFiles),
              ),
              const VerticalDivider(width: 1, color: border),
              Expanded(
                child: Column(
                  children: [
                    Expanded(flex: 3, child: _buildEditor()),
                    const Divider(height: 1, color: border),
                    Expanded(flex: 2, child: _buildBottomTabs()),
                  ],
                ),
              ),
              if (showRight) ...[
                const VerticalDivider(width: 1, color: border),
                SizedBox(width: 220, child: _buildActionPanel()),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildExplorer(List<String> files) {
    return Container(
      color: panel,
      child: Column(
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
                  tooltip: 'Обновить',
                  onPressed: _loading ? null : _refreshFiles,
                  icon: const Icon(Icons.refresh, size: 16),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: TextField(
              controller: _filterController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                isDense: true,
                hintText: 'Фильтр',
                prefixIcon: Icon(Icons.search, size: 16),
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
                      return ListTile(
                        dense: true,
                        selected: file == _openPath,
                        tileColor: Colors.transparent,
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
      ),
    );
  }

  Widget _buildEditor() {
    final lineCount = _editorController.text.isEmpty
        ? 1
        : _editorController.text.split('\n').length;
    return Container(
      color: background,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: 42,
            color: panel,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _openPath ?? 'dartpad.dart',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (widget.onClose != null)
                  IconButton(
                    tooltip: 'Закрыть режим кодер',
                    onPressed: widget.onClose,
                    icon: const Icon(Icons.close, size: 16),
                  ),
                Text(
                  _openPath == null
                      ? ''
                      : (_isModified ? 'изменён' : 'сохранён'),
                  style: TextStyle(
                    color: _isModified ? warning : success,
                    fontSize: 11,
                  ),
                ),
                IconButton(
                  tooltip: 'Сбросить',
                  onPressed: _openPath == null ? null : _resetFile,
                  icon: const Icon(Icons.undo, size: 16),
                ),
                FilledButton.icon(
                  onPressed: _openPath == null || !_isModified
                      ? null
                      : _saveFile,
                  icon: const Icon(Icons.save, size: 16),
                  label: const Text('Сохранить'),
                ),
              ],
            ),
          ),
          if (_warning != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              color: const Color(0x33F0A36B),
              child: Text(
                _warning!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: warning, fontSize: 11),
              ),
            ),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 44,
                  color: panel,
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    List.generate(
                      lineCount,
                      (index) => '${index + 1}',
                    ).join('\n'),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Color(0xFF6F8175),
                      fontFamily: 'monospace',
                      fontSize: 12,
                      height: 1.45,
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _editorController,
                    onChanged: (_) => setState(() {}),
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    keyboardType: TextInputType.multiline,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 13,
                      height: 1.45,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      contentPadding: EdgeInsets.fromLTRB(10, 10, 10, 10),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomTabs() {
    return Container(
      color: panel,
      child: Column(
        children: [
          Row(
            children: [
              _BottomTab(
                label: 'Problems',
                selected: _selectedBottomTab == 0,
                onTap: () => setState(() => _selectedBottomTab = 0),
              ),
              _BottomTab(
                label: 'Console',
                selected: _selectedBottomTab == 1,
                onTap: () => setState(() => _selectedBottomTab = 1),
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Очистить',
                onPressed: () => setState(() => _consoleLines.clear()),
                icon: const Icon(Icons.cleaning_services, size: 16),
              ),
            ],
          ),
          const Divider(height: 1, color: border),
          Expanded(
            child: _selectedBottomTab == 0
                ? const Center(
                    child: Text(
                      'Нет найденных проблем',
                      style: TextStyle(color: sage, fontSize: 12),
                    ),
                  )
                : ListView.builder(
                    controller: _consoleScrollController,
                    padding: const EdgeInsets.all(8),
                    itemCount: _consoleLines.length,
                    itemBuilder: (context, index) => SelectableText(
                      _consoleLines[index],
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildActionPanel() {
    return Container(
      color: panel,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Запуск', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          DropdownButton<DartPadProfile>(
            value: _profile,
            isExpanded: true,
            items: const [
              DropdownMenuItem(
                value: DartPadProfile.complexCoder,
                child: Text('Qwen2.5-Coder-7B'),
              ),
              DropdownMenuItem(
                value: DartPadProfile.fastCoder,
                child: Text('Qwen2.5-Coder-3B'),
              ),
              DropdownMenuItem(
                value: DartPadProfile.sqlite,
                child: Text('flash-sqlite-4b'),
              ),
            ],
            onChanged: (profile) {
              if (profile == null) return;
              setState(() => _profile = profile);
            },
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _run,
            icon: const Icon(Icons.play_arrow, size: 17),
            label: const Text('Run'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _restart,
            icon: const Icon(Icons.restart_alt, size: 17),
            label: const Text('Restart'),
          ),
          const SizedBox(height: 6),
          OutlinedButton.icon(
            onPressed: _running ? _stop : null,
            icon: const Icon(Icons.stop, size: 17),
            label: const Text('Stop'),
          ),
          const Divider(height: 20),
          TextField(
            controller: _promptController,
            minLines: 3,
            maxLines: 5,
            decoration: const InputDecoration(
              hintText: 'Задача для CODER...',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _sendExplainPrompt,
            child: const Text('Explain'),
          ),
          const SizedBox(height: 6),
          FilledButton(
            onPressed: _sendImprovePrompt,
            child: const Text('Improve'),
          ),
          if (_improvedPreview != null) ...[
            const SizedBox(height: 8),
            Container(
              constraints: const BoxConstraints(maxHeight: 150),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF0B100D),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: border),
              ),
              child: SingleChildScrollView(
                child: SelectableText(
                  _improvedPreview!,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            OutlinedButton(
              onPressed: _applyImprovedPreview,
              child: const Text('Применить вручную'),
            ),
          ],
          const Spacer(),
          Row(
            children: [
              Icon(
                _running ? Icons.circle : Icons.circle_outlined,
                size: 10,
                color: _running ? success : warning,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _running ? 'процесс запущен' : 'ожидание',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BottomTab extends StatelessWidget {
  const _BottomTab({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? const Color(0xFFA3B899) : Colors.transparent,
              width: 2,
            ),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? const Color(0xFFA3B899) : const Color(0xFF9FB0A5),
            fontSize: 12,
          ),
        ),
      ),
    );
  }
}

class _DartSyntaxEditingController extends TextEditingController {
  _DartSyntaxEditingController({required super.text});

  static final keywordPattern = RegExp(
    r'\b(?:abstract|as|assert|async|await|break|case|catch|class|const|continue|default|deferred|do|dynamic|else|enum|export|extends|extension|external|factory|final|finally|for|Function|if|implements|import|in|interface|is|late|library|mixin|new|null|on|operator|part|required|rethrow|return|sealed|set|static|super|switch|sync|this|throw|try|typedef|var|void|when|while|with|yield)\b',
  );
  static final typePattern = RegExp(
    r'\b(?:bool|double|int|num|String|Object|List|Map|Set|Iterable|Future|Stream|BuildContext|Widget|State)\b',
  );
  static final stringPattern = RegExp(r"""(?:'[^']*'|"[^"]*")""");

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final source = text;
    final matches = <({int start, int end, TextStyle style})>[];
    void addMatches(RegExp pattern, TextStyle matchStyle) {
      for (final match in pattern.allMatches(source)) {
        matches.add((start: match.start, end: match.end, style: matchStyle));
      }
    }

    addMatches(keywordPattern, const TextStyle(color: Color(0xFFC792EA)));
    addMatches(typePattern, const TextStyle(color: Color(0xFF82AAFF)));
    addMatches(stringPattern, const TextStyle(color: Color(0xFFC3E88D)));
    addMatches(
      RegExp(r'@[A-Za-z_][A-Za-z0-9_]*'),
      const TextStyle(color: Color(0xFFF0A36B)),
    );
    addMatches(
      RegExp(r'//.*$', multiLine: true),
      const TextStyle(color: Color(0xFF6A806F)),
    );
    matches.sort((left, right) => left.start.compareTo(right.start));

    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in matches) {
      if (match.start < cursor || match.end <= match.start) continue;
      if (match.start > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: source.substring(match.start, match.end),
          style: match.style,
        ),
      );
      cursor = match.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor)));
    }
    return TextSpan(style: style, children: spans);
  }
}

typedef DartPadModulePanel = CoderModePanel;
