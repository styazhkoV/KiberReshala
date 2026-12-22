import 'dart:async';
import 'dart:core';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/artifacts_json_store.dart';
import '../../data/messages_json_store.dart';
import '../../data/sessions_json_store.dart';
import '../../domain/artifact_models.dart';
import '../../domain/message_models.dart';
import '../../domain/session_models.dart';
import '../../services/artifacts_context_service.dart';
import '../../services/llm_client.dart';
import '../../services/rag_chunker_service.dart';
import '../../services/execution_log_service.dart';
import 'coder_workspace_panel.dart';
import '../../services/windows_telemetry_service.dart';
import 'artifacts_panel.dart';
import 'telemetry_panel.dart';

class _OliveTokens {
  static const bg = Color(0xFF0A0F0C);
  static const surface = Color(0xFF101713);
  static const surfaceElevated = Color(0xFF16211B);
  static const border = Color(0xFF28382F);
  static const sageAccent = Color(0xFF8FB38A);
  static const textPrimary = Color(0xFFE6EFE8);
  static const textSecondary = Color(0xFF9FB0A5);
}

enum _RightInspectorTab { telemetry, artifacts }

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key, this.telemetryService});

  final WindowsTelemetryService? telemetryService;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  static const _roles = [
    (code: 'BA', label: 'BA · Бизнес-анализ'),
    (code: 'SA', label: 'SA · Системный анализ'),
    (code: 'ARCHITECT', label: 'ARCHITECT · Архитектура'),
    (code: 'CODER', label: 'CODER · Код'),
  ];

  final SessionsJsonStore _sessionsStore = SessionsJsonStore();
  final MessagesJsonStore _messagesStore = MessagesJsonStore();
  final ArtifactsJsonStore _artifactsStore = ArtifactsJsonStore();
  late final ArtifactsContextService _artifactsService =
      ArtifactsContextService(_artifactsStore);
  final RagChunkerService _ragChunker = const RagChunkerService();
  final ExecutionLogService _executionLogService = ExecutionLogService();

  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _messagesScroll = ScrollController();

  LlmClient _llmClient = LlmClient(
    config: const LlmClientConfig(
      baseUrl: 'http://127.0.0.1:11434',
      model: kCoderModel,
      mode: LlmBackendMode.ollama,
    ),
  );
  LlmCancelToken? _activeCancelToken;

  List<ChatSession> _sessions = [];
  String? _activeSessionId;
  List<ChatMessage> _messages = [];
  String? _coderFileContext;
  String? _coderSuggestedCode;
  String? _coderSuggestedSql;
  List<ArtifactRecord> _artifacts = [];
  final Map<String, List<RagChunk>> _ragChunksByArtifact = {};
  final List<Map<String, dynamic>> _caseTurnJournalBuffer = [];

  _RightInspectorTab _rightTab = _RightInspectorTab.telemetry;
  String _selectedModel = kCoderModel;
  bool _llmHealthy = false;
  bool _loading = true;
  bool _isStreaming = false;
  bool _artifactsBusy = false;

  @override
  void initState() {
    super.initState();
    _initWorkspace();
  }

  @override
  void dispose() {
    _activeCancelToken?.cancel();
    unawaited(_executionLogService.dispose());
    _inputController.dispose();
    _searchController.dispose();
    _messagesScroll.dispose();
    super.dispose();
  }

  ChatSession? get _activeSession {
    for (final s in _sessions) {
      if (s.id == _activeSessionId) return s;
    }
    return _sessions.isEmpty ? null : _sessions.first;
  }

  Future<void> _initWorkspace() async {
    final loaded = await _sessionsStore.loadSessions();
    final sessions = loaded.isEmpty
        ? [
            ChatSession(
              id: 'sess-initial',
              title: 'Текущий проект',
              caseId: 'CASE-001',
              stage: 'BUSINESS_REQUIREMENTS',
              activeRoleCode: 'BA',
              shareMemory: true,
              updatedAt: DateTime.now(),
            ),
          ]
        : loaded;

    if (loaded.isEmpty) {
      await _sessionsStore.saveSessions(sessions);
    }

    final activeId = sessions.first.id;
    final messages = await _loadSessionMessages(activeId);
    final artifacts = await _artifactsStore.listForSession(activeId);

    _rebuildChunksForArtifacts(artifacts);

    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _activeSessionId = activeId;
      _messages = messages;
      _artifacts = artifacts;
      _loading = false;
    });

    final healthy = await _llmClient.checkHealth();
    if (!mounted) return;
    setState(() => _llmHealthy = healthy);
  }

  void _rebuildChunksForArtifacts(List<ArtifactRecord> artifacts) {
    _ragChunksByArtifact.clear();
    for (final art in artifacts) {
      if (art.status == ArtifactStatus.indexed &&
          art.extractedText.isNotEmpty) {
        _ragChunksByArtifact[art.id] = _ragChunker.chunkArtifact(art);
      }
    }
  }

  void _recordCaseTurn(ChatSession session, ChatMessage message) {
    final turnRecord = _ragChunker.buildCaseTurnRecord(
      caseId: session.caseId,
      sessionId: session.id,
      message: message,
    );
    _caseTurnJournalBuffer.removeWhere((row) => row['id'] == message.id);
    _caseTurnJournalBuffer.add(turnRecord);
  }

  Future<List<ChatMessage>> _loadSessionMessages(String sessionId) async {
    final raw = await _messagesStore.loadForSession(sessionId);
    var changed = false;
    final normalized = raw.map((m) {
      if (m.status == MessageStatus.streaming) {
        changed = true;
        return m.copyWith(
          status: MessageStatus.cancelled,
          errorMessage: m.errorMessage ?? 'Прервано при перезапуске приложения',
        );
      }
      return m;
    }).toList();

    if (changed) {
      await _messagesStore.saveForSession(sessionId, normalized);
    }
    return normalized;
  }

  Future<void> _selectSession(ChatSession session) async {
    _activeCancelToken?.cancel();
    _executionLogService.info(
      ExecutionLogSource.ui,
      'Переключение сессии: ${session.title} (${session.id})',
    );
    final messages = await _loadSessionMessages(session.id);
    final artifacts = await _artifactsStore.listForSession(session.id);
    _rebuildChunksForArtifacts(artifacts);

    if (!mounted) return;
    setState(() {
      _activeSessionId = session.id;
      _messages = messages;
      _artifacts = artifacts;
      _isStreaming = false;
    });
  }

  Future<void> _createSession() async {
    final idx = _sessions.length + 1;
    final created = ChatSession(
      id: 'sess-${DateTime.now().millisecondsSinceEpoch}',
      title: 'Проект $idx',
      caseId: 'CASE-${idx.toString().padLeft(3, '0')}',
      stage: 'BUSINESS_REQUIREMENTS',
      activeRoleCode: 'BA',
      shareMemory: true,
      updatedAt: DateTime.now(),
    );
    final next = [created, ..._sessions];
    await _sessionsStore.saveSessions(next);
    _executionLogService.info(
      ExecutionLogSource.ui,
      'Создана сессия: ${created.title} (${created.id})',
    );

    if (!mounted) return;
    setState(() {
      _sessions = next;
      _activeSessionId = created.id;
      _messages = [];
      _artifacts = [];
      _ragChunksByArtifact.clear();
    });
  }

  Future<void> _toggleShareMemory(ChatSession session) async {
    final updated = session.copyWith(
      shareMemory: !session.shareMemory,
      updatedAt: DateTime.now(),
    );
    final next = _sessions
        .map((s) => s.id == session.id ? updated : s)
        .toList();
    await _sessionsStore.saveSessions(next);
    if (!mounted) return;
    setState(() => _sessions = next);
  }

  Future<void> _deleteSession(ChatSession session) async {
    if (_sessions.length <= 1) return;
    _executionLogService.info(
      ExecutionLogSource.ui,
      'Удалена сессия: ${session.title} (${session.id})',
    );
    final next = _sessions.where((s) => s.id != session.id).toList();
    await _sessionsStore.saveSessions(next);
    await _messagesStore.deleteSession(session.id);

    final nextActive = next.first;
    final messages = await _loadSessionMessages(nextActive.id);
    final artifacts = await _artifactsStore.listForSession(nextActive.id);
    _rebuildChunksForArtifacts(artifacts);

    if (!mounted) return;
    setState(() {
      _sessions = next;
      _activeSessionId = nextActive.id;
      _messages = messages;
      _artifacts = artifacts;
    });
  }

  Future<void> _selectRole(String roleCode) async {
    final session = _activeSession;
    if (session == null) return;
    final updated = session.copyWith(
      activeRoleCode: roleCode,
      updatedAt: DateTime.now(),
    );
    final next = _sessions
        .map((s) => s.id == session.id ? updated : s)
        .toList();
    await _sessionsStore.saveSessions(next);
    _executionLogService.info(ExecutionLogSource.ui, 'Выбрана роль: $roleCode');
    if (!mounted) return;
    setState(() => _sessions = next);
  }

  void _cancelGeneration() {
    _executionLogService.warn(ExecutionLogSource.llm, 'Отмена запроса к LLM');
    _activeCancelToken?.cancel();
  }

  Future<void> _sendPrompt({
    String? promptOverride,
    String? contextOverride,
  }) async {
    final session = _activeSession;
    final prompt = (promptOverride ?? _inputController.text).trim();
    if (session == null || prompt.isEmpty || _isStreaming) return;
    if (contextOverride != null && contextOverride.trim().isNotEmpty) {
      _coderFileContext = contextOverride;
    }

    if (!_llmHealthy) {
      final healthy = await _llmClient.checkHealth();
      _executionLogService.info(
        ExecutionLogSource.llm,
        healthy ? 'LLM-сервис доступен' : 'LLM-сервис недоступен',
      );
      if (!mounted) return;
      setState(() => _llmHealthy = healthy);
    }

    var effectiveModel = _selectedModel;
    if (session.activeRoleCode == 'CODER') {
      final coderContext = _coderFileContext ?? '';
      final promptLower = prompt.toLowerCase();
      final looksLikeSql =
          coderContext.toLowerCase().contains('.sql') ||
          promptLower.contains('select ') ||
          promptLower.contains('insert ') ||
          promptLower.contains('update ') ||
          promptLower.contains('delete ') ||
          promptLower.contains('ddl') ||
          promptLower.contains('sqlite') ||
          promptLower.contains('create table');
      if (looksLikeSql) {
        effectiveModel = kSqlModel;
      }
    }
    if (effectiveModel != _selectedModel) {
      _selectedModel = effectiveModel;
      _llmClient = LlmClient(
        config: _llmClient.config.copyWith(
          model: effectiveModel,
          enableThinking: effectiveModel == kSqlModel ? false : null,
        ),
      );
    }

    _inputController.clear();
    final now = DateTime.now();
    final userMsg = ChatMessage(
      id: 'msg-${now.microsecondsSinceEpoch}-u',
      sessionId: session.id,
      sender: 'user',
      agentRole: session.activeRoleCode,
      content: prompt,
      status: MessageStatus.completed,
      createdAt: now,
    );

    final assistantId = 'msg-${now.microsecondsSinceEpoch + 1}-a';
    final assistantDraft = ChatMessage(
      id: assistantId,
      sessionId: session.id,
      sender: 'assistant',
      agentRole: session.activeRoleCode,
      content: '',
      status: MessageStatus.streaming,
      createdAt: now.add(const Duration(milliseconds: 1)),
      modelName: effectiveModel,
    );

    _recordCaseTurn(session, userMsg);
    _recordCaseTurn(session, assistantDraft);

    var nextMessages = [..._messages, userMsg, assistantDraft];
    await _messagesStore.saveForSession(session.id, nextMessages);

    final cancelToken = LlmCancelToken();
    _activeCancelToken = cancelToken;
    _executionLogService.info(
      ExecutionLogSource.llm,
      'Запрос к $_selectedModel начат',
    );

    if (!mounted) return;
    setState(() {
      _messages = nextMessages;
      _isStreaming = true;
    });

    final hasIndexedArtifacts = _artifacts.any(
      (artifact) =>
          artifact.status == ArtifactStatus.indexed &&
          artifact.enabledForLlm &&
          artifact.extractedText.isNotEmpty,
    );
    final artifactsContext = session.shareMemory && hasIndexedArtifacts
        ? await _artifactsService.buildContextBlock(
            sessionId: session.id,
            userPrompt: prompt,
            maxChars: 6000,
          )
        : '';

    final historyMessages = <LlmMessage>[
      LlmMessage(
        role: 'system',
        content:
            'Ты агент KiberРешала в роли ${session.activeRoleCode} (стадия ${session.stage}, дело ${session.caseId}). Отвечай кратко и по делу.',
      ),
      if (session.activeRoleCode == 'CODER' &&
          _coderFileContext?.isNotEmpty == true)
        LlmMessage(
          role: 'system',
          content: 'Контекст открытого файла CODER-режима:\n$_coderFileContext',
        ),
      if (effectiveModel == kSqlModel)
        const LlmMessage(
          role: 'system',
          content: 'SQLite Text-to-SQL: работай только в режиме чтения. Используй только таблицы и колонки из предоставленной схемы и активных INDEXED-артефактов. Запрещены INSERT, UPDATE, DELETE, DDL и любые изменения данных. Дай максимум 1-3 строки допущений. Итоговый запрос помести в последний блок ```sql ... ```.',
        ),
      if (artifactsContext.isNotEmpty)
        LlmMessage(role: 'system', content: artifactsContext),
      ...nextMessages
          .where(
            (m) => m.id != assistantId && m.status == MessageStatus.completed,
          )
          .take(8)
          .map(
            (m) => LlmMessage(
              role: m.sender == 'user' ? 'user' : 'assistant',
              content: m.content,
            ),
          ),
      LlmMessage(role: 'user', content: prompt),
    ];
    _coderFileContext = null;

    final buffer = StringBuffer();
    var finalStatus = MessageStatus.completed;
    String? errorMessage;
    var finalAssistant = assistantDraft;

    try {
      await for (final chunk in _llmClient.streamChat(
        messages: historyMessages,
        cancelToken: cancelToken,
        modelOverride: _selectedModel,
      )) {
        buffer.write(chunk);
        if (!mounted) return;
        setState(() {
          _messages = _messages
              .map(
                (m) => m.id == assistantId
                    ? m.copyWith(
                        content: buffer.toString(),
                        status: MessageStatus.streaming,
                      )
                    : m,
              )
              .toList();
        });
      }
    } on LlmException catch (e) {
      finalStatus = e.isCancelled
          ? MessageStatus.cancelled
          : MessageStatus.error;
      errorMessage = e.message;
      if (e.isCancelled) {
        _executionLogService.warn(
          ExecutionLogSource.llm,
          'Запрос к $_selectedModel отменён',
        );
      } else {
        _executionLogService.error(
          ExecutionLogSource.llm,
          e.statusCode == null
              ? e.message
              : 'HTTP ${e.statusCode}: ${e.message}',
        );
      }
    } catch (e) {
      finalStatus = MessageStatus.error;
      errorMessage = '$e';
      _executionLogService.error(
        ExecutionLogSource.llm,
        'Ошибка запроса к $_selectedModel: $e',
      );
    } finally {
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }

    final streamedContent = buffer.toString();
    final finalContent =
        finalStatus == MessageStatus.error ||
            finalStatus == MessageStatus.cancelled
        ? ''
        : streamedContent;
    if (finalStatus == MessageStatus.completed) {
      _executionLogService.info(
        ExecutionLogSource.llm,
        'Ответ $_selectedModel получен (${streamedContent.length} символов)',
      );
      final fence = RegExp(r'```(?:\w+)?\s*\n([\s\S]*?)\n```');
      final matches = fence.allMatches(streamedContent).toList(growable: false);
      _coderSuggestedCode = matches.isEmpty
          ? null
          : matches.last.group(1)?.trim();
      _coderSuggestedSql = extractLastSqlBlock(streamedContent);
    }

    nextMessages = _messages.map((m) {
      if (m.id != assistantId) return m;
      finalAssistant = m.copyWith(
        content: finalContent,
        status: finalStatus,
        errorMessage: errorMessage,
      );
      return finalAssistant;
    }).toList();

    _recordCaseTurn(session, finalAssistant);
    await _messagesStore.saveForSession(session.id, nextMessages);

    if (!mounted) return;
    setState(() {
      _messages = nextMessages;
      _isStreaming = false;
    });
  }

  Future<void> _pickArtifactFiles() async {
    final session = _activeSession;
    if (session == null) return;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: kSupportedDocumentExtensions,
      allowMultiple: true,
    );
    if (result == null || result.files.isEmpty) return;

    final selectedPaths = result.files
        .map((file) => file.path)
        .whereType<String>()
        .where(isSupportedArtifactPath)
        .toList();
    if (selectedPaths.isEmpty) return;

    await _ingestArtifactPaths(session.id, selectedPaths);
  }

  Future<void> pickArtifactFilesByManualPath(ChatSession session) async {
    final controller = TextEditingController();
    final result = await showDialog<List<String>>(
      context: context,
      barrierColor: const Color(0xE6050806),
      builder: (ctx) => AlertDialog(
        backgroundColor: _OliveTokens.surface,
        surfaceTintColor: _OliveTokens.surface,
        title: const Text('Файлоприёмник артефактов (RAG)'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FilledButton.icon(
                onPressed: () async {
                  final pickerResult = await FilePicker.platform.pickFiles(
                    type: FileType.custom,
                    allowedExtensions: kSupportedDocumentExtensions,
                    allowMultiple: true,
                  );
                  if (pickerResult == null || pickerResult.files.isEmpty) {
                    return;
                  }
                  final paths = pickerResult.files
                      .map((file) => file.path)
                      .whereType<String>()
                      .where(isSupportedArtifactPath)
                      .toList();
                  if (paths.isEmpty) return;
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx, paths);
                },
                icon: const Icon(Icons.folder_open),
                label: const Text('Выбрать в Проводнике…'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: const InputDecoration(
                  labelText: 'Путь к документу',
                  hintText: 'Форматы: .doc, .docx, .pdf, .json, .db, .sqlite, .sqlite3, .sql, .wsdl',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () {
              final path = controller.text.trim();
              Navigator.pop(
                ctx,
                path.isEmpty ? const <String>[] : <String>[path],
              );
            },
            child: const Text('Загрузить и нарезать'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (result == null || result.isEmpty) return;

    await _ingestArtifactPaths(
      session.id,
      result.where(isSupportedArtifactPath).toList(),
    );
  }

  Future<void> _ingestArtifactPaths(
    String sessionId,
    List<String> paths,
  ) async {
    setState(() => _artifactsBusy = true);
    _executionLogService.info(
      ExecutionLogSource.rag,
      'Импорт файлов: ${paths.length}',
    );
    try {
      for (final path in paths) {
        try {
          _executionLogService.info(
            ExecutionLogSource.rag,
            'Загрузка артефакта: ${path.split(RegExp(r"[/\\]")).last}',
          );
          final ingested = await _artifactsService.ingestFile(
            sessionId: sessionId,
            file: File(path),
          );
          if (ingested.status == ArtifactStatus.indexed &&
              ingested.extractedText.isNotEmpty) {
            _ragChunksByArtifact[ingested.id] = _ragChunker.chunkArtifact(
              ingested,
            );
            _executionLogService.info(
              ExecutionLogSource.rag,
              'Артефакт индексирован: ${ingested.fileName}',
            );
          } else if (ingested.errorMessage != null &&
              ingested.errorMessage!.isNotEmpty) {
            _executionLogService.warn(
              ExecutionLogSource.rag,
              'Артефакт не индексирован: ${ingested.fileName}. ${ingested.errorMessage}',
            );
          }
        } catch (error) {
          _executionLogService.error(
            ExecutionLogSource.rag,
            'Ошибка импорта $path: $error',
          );
          continue;
        }
      }
      final updated = await _artifactsStore.listForSession(sessionId);
      if (!mounted) return;
      setState(() => _artifacts = updated);
    } finally {
      if (mounted) setState(() => _artifactsBusy = false);
    }
  }

  Future<void> submitPastedArtifactText(String title, String text) async {
    final session = _activeSession;
    if (session == null) return;

    setState(() => _artifactsBusy = true);
    _executionLogService.info(
      ExecutionLogSource.rag,
      'Импорт текста в RAG: $title',
    );
    try {
      final ingested = await _artifactsService.ingestPastedText(
        sessionId: session.id,
        title: title,
        text: text,
      );
      _ragChunksByArtifact[ingested.id] = _ragChunker.chunkArtifact(ingested);
      _executionLogService.info(
        ExecutionLogSource.rag,
        'Текст нарезан для RAG: $title',
      );
      final updated = await _artifactsStore.listForSession(session.id);
      if (!mounted) return;
      setState(() => _artifacts = updated);
    } finally {
      if (mounted) setState(() => _artifactsBusy = false);
    }
  }

  Future<void> toggleArtifactEnabled(ArtifactRecord item) async {
    final session = _activeSession;
    if (session == null) return;
    await _artifactsStore.upsert(
      item.copyWith(enabledForLlm: !item.enabledForLlm),
    );
    final updated = await _artifactsStore.listForSession(session.id);
    if (!mounted) return;
    setState(() => _artifacts = updated);
  }

  Future<void> toggleArtifactVerified(ArtifactRecord item) async {
    final session = _activeSession;
    if (session == null) return;
    final nextVerified = !item.verifiedByUser;
    await _artifactsStore.upsert(
      item.copyWith(verifiedByUser: nextVerified, needsReview: !nextVerified),
    );
    final updated = await _artifactsStore.listForSession(session.id);
    if (!mounted) return;
    setState(() => _artifacts = updated);
  }

  Future<void> deleteArtifact(ArtifactRecord item) async {
    final session = _activeSession;
    if (session == null) return;
    await _artifactsStore.delete(item.id);
    _ragChunksByArtifact.remove(item.id);
    final updated = await _artifactsStore.listForSession(session.id);
    if (!mounted) return;
    setState(() => _artifacts = updated);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: _OliveTokens.bg,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final active = _activeSession;

    return Scaffold(
      backgroundColor: _OliveTokens.bg,
      body: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            buildTopBar(active),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 250, child: buildSessionsRail()),
                  const SizedBox(width: 12),
                  Expanded(
                    child: active?.activeRoleCode == 'CODER'
                        ? CoderWorkspacePanel(
                            logService: _executionLogService,
                            messages: _messages,
                            suggestedCode: _coderSuggestedCode,
                            suggestedSql: _coderSuggestedSql,
                            caseId: active?.caseId ?? '—',
                            sessionId: active?.id ?? '—',
                            onFileContextChanged: (fileContext) {
                              _coderFileContext = fileContext;
                              if (fileContext?.toLowerCase().contains('.sql') ==
                                  true) {
                                setState(() => _selectedModel = kSqlModel);
                                _llmClient = LlmClient(
                                  config: _llmClient.config.copyWith(
                                    model: kSqlModel,
                                    enableThinking: false,
                                  ),
                                );
                                _executionLogService.info(
                                  ExecutionLogSource.llm,
                                  'Автовыбор модели: flash-sqlite-4b',
                                );
                              }
                            },
                            onSendPrompt: (prompt, fileContext) async {
                              await _sendPrompt(
                                promptOverride: prompt,
                                contextOverride: fileContext,
                              );
                            },
                          )
                        : buildChatCanvas(active),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(width: 310, child: buildRightInspector(active)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget buildTopBar(ChatSession? active) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: _OliveTokens.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _OliveTokens.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.hub, color: _OliveTokens.sageAccent, size: 20),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'KiberРешала',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: _OliveTokens.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 12),
          DropdownButton<String>(
            value: _selectedModel,
            dropdownColor: _OliveTokens.surfaceElevated,
            underline: const SizedBox.shrink(),
            items: const [
              DropdownMenuItem(
                value: kCoderModel,
                child: Text('Qwen2.5-Coder-3B · Dart/Flutter'),
              ),
              DropdownMenuItem(
                value: kBusinessModel,
                child: Text('Qwen3-4B · BA/SA'),
              ),
              DropdownMenuItem(
                value: kSqlModel,
                child: Text('flash-sqlite-4b · SQLite'),
              ),
              DropdownMenuItem(
                value: kComplexCoderModel,
                child: Text('Qwen2.5-Coder-7B · сложное программирование'),
              ),
              DropdownMenuItem(
                value: kRagModel,
                child: Text('Granite 4.0 1B · документы/RAG'),
              ),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _selectedModel = v;
                _llmClient = LlmClient(
                  config: _llmClient.config.copyWith(
                    model: v,
                    enableThinking: v == kSqlModel ? false : null,
                  ),
                );
              });
            },
          ),
          const Spacer(),
          IconButton(
            tooltip: 'Проверить локальный LLM',
            icon: Icon(
              Icons.circle,
              size: 10,
              color: _llmHealthy ? Colors.greenAccent : Colors.orangeAccent,
            ),
            onPressed: () async {
              final ok = await _llmClient.checkHealth();
              if (!mounted) return;
              setState(() => _llmHealthy = ok);
            },
          ),
          Text(
            _llmHealthy ? '127.0.0.1:11434 OK' : '127.0.0.1 offline',
            style: const TextStyle(
              color: _OliveTokens.textSecondary,
              fontSize: 12,
            ),
          ),
          if (active != null) ...[
            const SizedBox(width: 12),
            Text(
              active.caseId,
              style: const TextStyle(
                color: _OliveTokens.sageAccent,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget buildSessionsRail() {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _sessions
        : _sessions
              .where(
                (s) =>
                    s.title.toLowerCase().contains(query) ||
                    s.caseId.toLowerCase().contains(query),
              )
              .toList();

    return Container(
      decoration: BoxDecoration(
        color: _OliveTokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _OliveTokens.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 8, 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Сессии',
                    style: TextStyle(
                      color: _OliveTokens.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Новая сессия',
                  onPressed: _createSession,
                  icon: const Icon(Icons.add, size: 18),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Поиск по делу / назв...',
                prefixIcon: const Icon(Icons.search, size: 16),
                filled: true,
                fillColor: _OliveTokens.surfaceElevated,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide(color: _OliveTokens.border),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              itemCount: filtered.length,
              itemBuilder: (_, index) {
                final s = filtered[index];
                final selected = s.id == _activeSessionId;
                return Material(
                  color: selected
                      ? _OliveTokens.surfaceElevated
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    dense: true,
                    tileColor: Colors.transparent,
                    contentPadding: const EdgeInsets.only(left: 12, right: 4),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    title: Text(
                      s.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: _OliveTokens.textPrimary),
                    ),
                    subtitle: Text(
                      '${s.caseId} ·${s.activeRoleCode}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _OliveTokens.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    onTap: () => _selectSession(s),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _toggleShareMemory(s),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              s.shareMemory ? Icons.hub : Icons.hub_outlined,
                              size: 16,
                              color: s.shareMemory
                                  ? _OliveTokens.sageAccent
                                  : _OliveTokens.textSecondary,
                            ),
                          ),
                        ),
                        PopupMenuButton<String>(
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(minWidth: 28),
                          color: _OliveTokens.surfaceElevated,
                          icon: const Icon(
                            Icons.more_vert,
                            size: 16,
                            color: _OliveTokens.textSecondary,
                          ),
                          onSelected: (action) {
                            if (action == 'delete') _deleteSession(s);
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'delete',
                              enabled: _sessions.length > 1,
                              child: const Text('Удалить'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget buildChatCanvas(ChatSession? active) {
    return Container(
      decoration: BoxDecoration(
        color: _OliveTokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _OliveTokens.border),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        children: [
          if (active != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 280),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: _OliveTokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _OliveTokens.border),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final dropdownWidth = (constraints.maxWidth - 78)
                        .clamp(96.0, 176.0)
                        .toDouble();
                    return Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.psychology_alt,
                          size: 18,
                          color: _OliveTokens.sageAccent,
                        ),
                        const SizedBox(width: 8),
                        const Flexible(
                          flex: 1,
                          child: Text(
                            'Навыки:',
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _OliveTokens.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        SizedBox(
                          width: dropdownWidth,
                          child: DropdownButtonHideUnderline(
                            child: DropdownButton<String>(
                              key: const Key('skills_role_dropdown'),
                              value:
                                  _roles.any(
                                    (r) => r.code == active.activeRoleCode,
                                  )
                                  ? active.activeRoleCode
                                  : 'BA',
                              isDense: true,
                              isExpanded: true,
                              dropdownColor: _OliveTokens.surfaceElevated,
                              icon: const Icon(
                                Icons.keyboard_arrow_down,
                                size: 18,
                                color: _OliveTokens.textSecondary,
                              ),
                              style: const TextStyle(
                                color: _OliveTokens.textPrimary,
                              ),
                              items: _roles
                                  .map(
                                    (r) => DropdownMenuItem(
                                      value: r.code,
                                      child: Text(
                                        r.label,
                                        maxLines: 1,
                                        softWrap: false,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (roleCode) {
                                if (roleCode != null) {
                                  _selectRole(roleCode);
                                }
                              },
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: 10),
          Expanded(
            child: ListView.separated(
              controller: _messagesScroll,
              itemCount: _messages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (_, i) {
                final m = _messages[i];
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: m.sender == 'user'
                        ? _OliveTokens.sageAccent.withValues(alpha: 0.14)
                        : _OliveTokens.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: m.status == MessageStatus.error
                          ? Colors.redAccent.withValues(alpha: 0.65)
                          : m.sender == 'user'
                          ? _OliveTokens.sageAccent.withValues(alpha: 0.35)
                          : _OliveTokens.border,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${m.agentRole} · ${m.sender == 'user' ? 'Пользователь' : 'Ассистент'}${m.sender == 'assistant' && m.modelName != null ? ' · ${m.modelName}' : ''}',
                              style: const TextStyle(
                                color: _OliveTokens.textSecondary,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (m.status == MessageStatus.streaming)
                            const Padding(
                              padding: EdgeInsets.only(left: 8),
                              child: SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      SelectableText(
                        m.content.isEmpty && m.status == MessageStatus.streaming
                            ? 'Формируется ответ…'
                            : m.content,
                        style: const TextStyle(
                          color: _OliveTokens.textPrimary,
                          height: 1.35,
                        ),
                      ),
                      if (m.errorMessage != null &&
                          m.errorMessage!.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          m.errorMessage!,
                          style: const TextStyle(
                            color: Colors.redAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _inputController,
                  enabled: active != null && !_isStreaming,
                  minLines: 1,
                  maxLines: 5,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _sendPrompt(),
                  decoration: InputDecoration(
                    hintText: 'Введите задачу для агента…',
                    filled: true,
                    fillColor: _OliveTokens.surfaceElevated,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: _OliveTokens.border),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _isStreaming
                  ? IconButton.filled(
                      tooltip: 'Остановить генерацию',
                      onPressed: _cancelGeneration,
                      icon: const Icon(Icons.stop),
                    )
                  : IconButton.filled(
                      tooltip: 'Отправить',
                      onPressed: active == null ? null : _sendPrompt,
                      icon: const Icon(Icons.send),
                    ),
            ],
          ),
        ],
      ),
    );
  }

  Widget buildRightInspector(ChatSession? active) {
    return Container(
      decoration: BoxDecoration(
        color: _OliveTokens.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _OliveTokens.border),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
            child: SegmentedButton<_RightInspectorTab>(
              segments: const [
                ButtonSegment(
                  value: _RightInspectorTab.telemetry,
                  label: Text('Телеметрия'),
                ),
                ButtonSegment(
                  value: _RightInspectorTab.artifacts,
                  label: Text('Артефакты'),
                ),
              ],
              selected: {_rightTab},
              onSelectionChanged: (selection) {
                setState(() => _rightTab = selection.first);
              },
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _rightTab == _RightInspectorTab.telemetry
                ? TelemetryPanel(
                    caseId: active?.caseId ?? '—',
                    stage: active?.stage ?? '—',
                    shareMemory: active?.shareMemory ?? false,
                    llmHealthy: _llmHealthy,
                    service: widget.telemetryService,
                    logService: _executionLogService,
                  )
                : ArtifactsPanel(
                    items: _artifacts,
                    isBusy: _artifactsBusy,
                    onPickFiles: _pickArtifactFiles,
                    onSubmitText: submitPastedArtifactText,
                    onToggleEnabled: toggleArtifactEnabled,
                    onToggleVerified: toggleArtifactVerified,
                    onDelete: deleteArtifact,
                  ),
          ),
        ],
      ),
    );
  }
}
