import 'dart:core';
import 'dart:io';

import 'package:file_picker/file_picker.dart' as file_picker;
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
  const WorkspaceScreen({super.key});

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

  final TextEditingController _inputController = TextEditingController();
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _messagesScroll = ScrollController();

  LlmClient _llmClient = LlmClient(
    config: const LlmClientConfig(
      baseUrl: 'http://127.0.0.1:11434',
      model: 'qwen3.5:4b',
      mode: LlmBackendMode.ollama,
    ),
  );
  LlmCancelToken? _activeCancelToken;

  List<ChatSession> _sessions = [];
  String? _activeSessionId;
  List<ChatMessage> _messages = [];
  List<ArtifactRecord> _artifacts = [];
  final Map<String, List<RagChunk>> _ragChunksByArtifact = {};
  final List<Map<String, dynamic>> _caseTurnJournalBuffer = [];

  _RightInspectorTab _rightTab = _RightInspectorTab.telemetry;
  String _selectedModel = 'qwen3.5:4b';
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

<<<<<<< HEAD
  Future<void> _checkOllamaHealth() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    var ok = false;
    try {
      final req = await client.getUrl(
        Uri.parse('http://127.0.0.1:11434/api/tags'),
      );
      final res = await req.close().timeout(const Duration(seconds: 2));
      ok = res.statusCode == 200;
      await res.drain<void>();
    } catch (_) {
      ok = false;
    } finally {
      client.close(force: true);
=======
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
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
    }
    return normalized;
  }

  Future<void> _selectSession(ChatSession session) async {
    _activeCancelToken?.cancel();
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
<<<<<<< HEAD
    final updatedList = _sessions.where((s) => s.id != session.id).toList();
    final updatedMessages = Map<String, List<ChatMessage>>.from(
      _messagesBySession,
    )..remove(session.id);

    setState(() {
      _sessions = updatedList;
      _messagesBySession = updatedMessages;
      if (_activeSessionId == session.id) {
        _activeSessionId = updatedList.isNotEmpty ? updatedList.first.id : null;
      }
    });

    await _sessionsStore.saveSessions(updatedList);
=======
    if (_sessions.length <= 1) return;
    final next = _sessions.where((s) => s.id != session.id).toList();
    await _sessionsStore.saveSessions(next);
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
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
    if (!mounted) return;
    setState(() => _sessions = next);
  }

  void _cancelGeneration() {
    _activeCancelToken?.cancel();
  }

  Future<void> _sendPrompt() async {
    final session = _activeSession;
    final prompt = _inputController.text.trim();
    if (session == null || prompt.isEmpty || _isStreaming) return;

    if (!_llmHealthy) {
      final healthy = await _llmClient.checkHealth();
      if (!mounted) return;
      setState(() => _llmHealthy = healthy);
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
      modelName: _selectedModel,
    );

    _recordCaseTurn(session, userMsg);
    _recordCaseTurn(session, assistantDraft);

    var nextMessages = [..._messages, userMsg, assistantDraft];
    await _messagesStore.saveForSession(session.id, nextMessages);

    final cancelToken = LlmCancelToken();
    _activeCancelToken = cancelToken;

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

    final buffer = StringBuffer();
    var finalStatus = MessageStatus.completed;
    String? errorMessage;

    try {
<<<<<<< HEAD
      final history = currentList
          .where((m) => m.id != assistantId && m.status != MessageStatus.error)
          .map(
            (m) => {
              'role': m.sender == 'user' ? 'user' : 'assistant',
              'content': m.content,
            },
          )
          .toList();

      final payload = {
        'model': _selectedModel,
        'stream': true,
        'messages': [
          {
            'role': 'system',
            'content':
                'Ты агент KiberРешала в роли ${session.activeRoleCode} на стадии ${session.stage}. Отвечай кратко, по делу и на русском языке.',
          },
          ...history,
        ],
      };

      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:11434/api/chat'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));

      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('Ollama HTTP ${res.statusCode}');
=======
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
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
      }
    } on LlmException catch (e) {
      finalStatus = e.isCancelled
          ? MessageStatus.cancelled
          : MessageStatus.error;
      errorMessage = e.message;
    } catch (e) {
      finalStatus = MessageStatus.error;
      errorMessage = '$e';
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

    late ChatMessage finalAssistant;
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
<<<<<<< HEAD
    final list = List<ChatMessage>.from(
      _messagesBySession[sessionId] ?? const [],
    );
    final idx = list.indexWhere((m) => m.id == messageId);
    if (idx == -1) return;

    list[idx] = list[idx].copyWith(
      content: content,
      status: status,
      errorMessage: errorMessage,
    );
    setState(() => _messagesBySession[sessionId] = list);
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_messagesController.hasClients) return;
      _messagesController.jumpTo(_messagesController.position.maxScrollExtent);
    });
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchController.text.trim().toLowerCase();
    final filteredSessions = query.isEmpty
        ? _sessions
        : _sessions
              .where(
                (s) =>
                    s.title.toLowerCase().contains(query) ||
                    s.caseId.toLowerCase().contains(query),
              )
              .toList();

    return Scaffold(
      body: Column(
        children: [
          _buildTopBar(),
          Expanded(
            child: Row(
              children: [
                SizedBox(
                  width: 260,
                  child: _buildSessionsSidebar(filteredSessions),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _buildChatArea()),
                const VerticalDivider(width: 1),
                SizedBox(width: 290, child: _buildContextPanel()),
              ],
            ),
=======
    setState(() {
      _messages = nextMessages;
      _isStreaming = false;
    });
  }

  Future<void> _pickArtifactFiles() async {
    final session = _activeSession;
    if (session == null) return;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Файлоприёмник артефактов (RAG)'),
        content: const Text(
          'Выберите один или несколько файлов. Поддерживаются текстовые документы и исходный код.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'manual'),
            child: const Text('Путь'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'pick'),
            child: const Text('Выбрать файлы'),
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
          ),
        ],
      ),
    );
    if (action == null) return;
    if (action == 'manual') {
      await _pickArtifactFilesByManualPath(session);
      return;
    }

    final result = await file_picker.FilePicker.platform.pickFiles(
      type: file_picker.FileType.custom,
      allowedExtensions: ArtifactFormatIndexer.pickerExtensions,
      allowMultiple: true,
    );
    if (result == null) return;

    setState(() => _artifactsBusy = true);
    try {
      for (final selected in result.files) {
        final path = selected.path;
        if (path == null || path.isEmpty) continue;
        final ingested = await _artifactsService.ingestFile(
          sessionId: session.id,
          file: File(path),
        );
        if (ingested.status == ArtifactStatus.indexed &&
            ingested.extractedText.isNotEmpty) {
          _ragChunksByArtifact[ingested.id] = _ragChunker.chunkArtifact(
            ingested,
          );
        }
      }
      final updated = await _artifactsStore.listForSession(session.id);
      if (!mounted) return;
      setState(() => _artifacts = updated);
    } finally {
      if (mounted) setState(() => _artifactsBusy = false);
    }
  }

  Future<void> _pickArtifactFilesByManualPath(ChatSession session) async {
    final controller = TextEditingController();
    final path = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Файлоприёмник артефактов (RAG)'),
        content: SizedBox(
          width: 460,
          child: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: 'Путь к документу',
              hintText: 'Форматы: .txt, .md, .markdown, .json, .yaml, .yml, .xml, .csv, .sql, .dart, .rs, .py, .js, .ts, .ps1, .log',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Загрузить и нарезать'),
          ),
        ],
      ),
    );
    controller.dispose();

    if (path == null || path.isEmpty) return;

    setState(() => _artifactsBusy = true);
    try {
      final ingested = await _artifactsService.ingestFile(
        sessionId: session.id,
        file: File(path),
      );
      if (ingested.status == ArtifactStatus.indexed &&
          ingested.extractedText.isNotEmpty) {
        _ragChunksByArtifact[ingested.id] = _ragChunker.chunkArtifact(ingested);
      }
      final updated = await _artifactsStore.listForSession(session.id);
      if (!mounted) return;
      setState(() => _artifacts = updated);
    } finally {
      if (mounted) setState(() => _artifactsBusy = false);
    }
  }

  Future<void> _submitPastedArtifactText(String title, String text) async {
    final session = _activeSession;
    if (session == null) return;

    setState(() => _artifactsBusy = true);
    try {
      final ingested = await _artifactsService.ingestPastedText(
        sessionId: session.id,
        title: title,
        text: text,
      );
      _ragChunksByArtifact[ingested.id] = _ragChunker.chunkArtifact(ingested);
      final updated = await _artifactsStore.listForSession(session.id);
      if (!mounted) return;
      setState(() => _artifacts = updated);
    } finally {
      if (mounted) setState(() => _artifactsBusy = false);
    }
  }

  Future<void> _toggleArtifactEnabled(ArtifactRecord item) async {
    final session = _activeSession;
    if (session == null) return;
    await _artifactsStore.upsert(
      item.copyWith(enabledForLlm: !item.enabledForLlm),
    );
    final updated = await _artifactsStore.listForSession(session.id);
    if (!mounted) return;
    setState(() => _artifacts = updated);
  }

  Future<void> _toggleArtifactVerified(ArtifactRecord item) async {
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

  Future<void> _deleteArtifact(ArtifactRecord item) async {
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
            _buildTopBar(active),
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                children: [
                  SizedBox(width: 250, child: _buildSessionsRail()),
                  const SizedBox(width: 12),
                  Expanded(child: _buildChatCanvas(active)),
                  const SizedBox(width: 12),
                  SizedBox(width: 310, child: _buildRightInspector(active)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(ChatSession? active) {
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
              DropdownMenuItem(value: 'qwen3.5:4b', child: Text('qwen3.5:4b')),
              DropdownMenuItem(
                value: 'qwen2.5-coder:7b',
                child: Text('qwen2.5-coder:7b'),
              ),
            ],
            onChanged: (v) {
              if (v == null) return;
              setState(() {
                _selectedModel = v;
                _llmClient = LlmClient(
                  config: _llmClient.config.copyWith(model: v),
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

  Widget _buildSessionsRail() {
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
                  child: ListTile(
                    dense: true,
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

  Widget _buildChatCanvas(ChatSession? active) {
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
<<<<<<< HEAD
              ),
              IconButton(
                onPressed: _createSession,
                icon: const Icon(Icons.add),
                tooltip: 'Новая сессия',
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Поиск по делу / названию...',
              prefixIcon: Icon(Icons.search, size: 18),
              isDense: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : ListView.builder(
                  itemCount: sessions.length,
                  itemBuilder: (_, index) {
                    final session = sessions[index];
                    final selected = session.id == _activeSession?.id;
                    return Material(
                      color: selected
                          ? Theme.of(context).colorScheme.primaryContainer
                                .withValues(alpha: 0.35)
                          : Colors.transparent,
                      child: ListTile(
                        dense: true,
                        selected: selected,
                        title: Text(
                          session.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${session.caseId} · ${session.activeRoleCode}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () =>
                            setState(() => _activeSessionId = session.id),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              session.shareMemory
                                  ? Icons.hub_outlined
                                  : Icons.lock_outline,
                              size: 16,
                            ),
                            PopupMenuButton<String>(
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                minWidth: 32,
                                minHeight: 32,
                              ),
                              iconSize: 18,
                              onSelected: (value) {
                                if (value == 'toggle_memory') {
                                  _toggleShareMemory(session);
                                } else if (value == 'delete') {
                                  _deleteSession(session);
                                }
                              },
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'toggle_memory',
                                  child: Text('Переключить общую память'),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Text('Удалить сессию'),
                                ),
                              ],
                            ),
                          ],
                        ),
=======
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.psychology_alt,
                      size: 18,
                      color: _OliveTokens.sageAccent,
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Навыки:',
                      style: TextStyle(
                        color: _OliveTokens.textSecondary,
                        fontWeight: FontWeight.w500,
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
                      ),
                    ),
                    const SizedBox(width: 4),
                    DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        key: const Key('skills_role_dropdown'),
                        value:
                            _roles.any((r) => r.code == active.activeRoleCode)
                            ? active.activeRoleCode
                            : 'BA',
                        isDense: true,
                        dropdownColor: _OliveTokens.surfaceElevated,
                        icon: const Icon(
                          Icons.keyboard_arrow_down,
                          size: 18,
                          color: _OliveTokens.textSecondary,
                        ),
                        style: const TextStyle(color: _OliveTokens.textPrimary),
                        items: _roles
                            .map(
                              (r) => DropdownMenuItem(
                                value: r.code,
                                child: Text(r.label),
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
                  ],
                ),
<<<<<<< HEAD
        ),
      ],
    );
  }

  Widget _buildChatArea() {
    final session = _activeSession;
    final messages = _activeMessages;

    return Column(
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: _roles.map((role) {
              final active = session?.activeRoleCode == role.code;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(role.label),
                  selected: active,
                  onSelected: (_) => _selectRole(role.code),
                ),
              );
            }).toList(),
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: ListView.builder(
            controller: _messagesController,
            padding: const EdgeInsets.all(14),
            itemCount: messages.length,
            itemBuilder: (_, index) {
              final msg = messages[index];
              final isUser = msg.sender == 'user';
              return Align(
                alignment: isUser
                    ? Alignment.centerRight
                    : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
=======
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
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: m.sender == 'user'
                        ? _OliveTokens.sageAccent.withValues(alpha: 0.14)
                        : _OliveTokens.surfaceElevated,
                    borderRadius: BorderRadius.circular(12),
<<<<<<< HEAD
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
=======
                    border: Border.all(
                      color: m.status == MessageStatus.error
                          ? Colors.redAccent.withValues(alpha: 0.65)
                          : m.sender == 'user'
                          ? _OliveTokens.sageAccent.withValues(alpha: 0.35)
                          : _OliveTokens.border,
                    ),
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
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
<<<<<<< HEAD
                        msg.content.isEmpty &&
                                msg.status == MessageStatus.streaming
                            ? 'Генерация...'
                            : msg.content,
=======
                        m.content.isEmpty && m.status == MessageStatus.streaming
                            ? 'Формируется ответ…'
                            : m.content,
                        style: const TextStyle(
                          color: _OliveTokens.textPrimary,
                          height: 1.35,
                        ),
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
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
<<<<<<< HEAD
=======

  Widget _buildRightInspector(ChatSession? active) {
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
                  )
                : ArtifactsPanel(
                    items: _artifacts,
                    isBusy: _artifactsBusy,
                    onPickFiles: _pickArtifactFiles,
                    onSubmitText: _submitPastedArtifactText,
                    onToggleEnabled: _toggleArtifactEnabled,
                    onToggleVerified: _toggleArtifactVerified,
                    onDelete: _deleteArtifact,
                  ),
          ),
        ],
      ),
    );
  }
>>>>>>> 234149f5ccf42d74413ffc769ea178a408ed23d1
}
