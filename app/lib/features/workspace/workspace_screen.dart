import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/artifacts_json_store.dart';
import '../../data/messages_json_store.dart';
import '../../data/sessions_json_store.dart';
import '../../domain/artifact_models.dart';
import '../../domain/message_models.dart';
import '../../domain/session_models.dart';
import '../../services/artifacts_context_service.dart';
import '../../services/llm_client.dart';
import 'artifacts_panel.dart';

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
  static const List<({String code, String label})> _roles = [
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

  _RightInspectorTab _rightTab = _RightInspectorTab.artifacts;
  String _selectedModel = 'qwen3.5:4b';
  bool _llmHealthy = false;
  bool _loading = true;
  bool _isStreaming = false;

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
    final healthy = await _llmClient.checkHealth();

    if (!mounted) return;
    setState(() {
      _sessions = sessions;
      _activeSessionId = activeId;
      _messages = messages;
      _artifacts = artifacts;
      _llmHealthy = healthy;
      _loading = false;
    });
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
    final messages = await _loadSessionMessages(session.id);
    final artifacts = await _artifactsStore.listForSession(session.id);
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
    });
  }

  Future<void> _deleteSession(ChatSession session) async {
    if (_sessions.length <= 1) return;
    final next = _sessions.where((s) => s.id != session.id).toList();
    await _sessionsStore.saveSessions(next);
    await _messagesStore.deleteSession(session.id);

    final nextActive = next.first;
    final messages = await _loadSessionMessages(nextActive.id);
    final artifacts = await _artifactsStore.listForSession(nextActive.id);
    if (!mounted) return;
    setState(() {
      _sessions = next;
      _activeSessionId = nextActive.id;
      _messages = messages;
      _artifacts = artifacts;
    });
  }

  Future<void> _sendPrompt() async {
    final session = _activeSession;
    final prompt = _inputController.text.trim();
    if (session == null || prompt.isEmpty || _isStreaming) return;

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
      createdAt: now,
    );

    setState(() {
      _messages = [..._messages, userMsg, assistantDraft];
      _isStreaming = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeSession = _activeSession;

    if (_loading) {
      return const Scaffold(
        backgroundColor: Color(0xFF0A0F0C),
        body: Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      backgroundColor: _OliveTokens.bg,
      body: Row(
        children: [
          Container(
            width: 240,
            color: _OliveTokens.surface,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Сессии',
                  style: TextStyle(
                    color: _OliveTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _createSession,
                  child: const Text('Новая сессия'),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView.builder(
                    itemCount: _sessions.length,
                    itemBuilder: (context, index) {
                      final session = _sessions[index];
                      final selected = session.id == _activeSessionId;
                      return ListTile(
                        selected: selected,
                        title: Text(
                          session.title,
                          style: const TextStyle(color: _OliveTokens.textPrimary),
                        ),
                        subtitle: Text(
                          session.caseId,
                          style: const TextStyle(color: _OliveTokens.textSecondary),
                        ),
                        onTap: () => _selectSession(session),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline, size: 18),
                          onPressed: () => _deleteSession(session),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 56,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  alignment: Alignment.centerLeft,
                  decoration: const BoxDecoration(
                    color: _OliveTokens.surface,
                    border: Border(bottom: BorderSide(color: _OliveTokens.border)),
                  ),
                  child: Text(
                    activeSession?.title ?? 'Workspace',
                    style: const TextStyle(
                      color: _OliveTokens.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView.builder(
                    controller: _messagesScroll,
                    padding: const EdgeInsets.all(16),
                    itemCount: _messages.length,
                    itemBuilder: (context, index) {
                      final message = _messages[index];
                      final isUser = message.sender == 'user';
                      return Align(
                        alignment:
                            isUser ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: const BoxConstraints(maxWidth: 720),
                          margin: const EdgeInsets.symmetric(vertical: 6),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isUser
                                ? _OliveTokens.surfaceElevated
                                : _OliveTokens.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: _OliveTokens.border),
                          ),
                          child: Text(
                            message.content.isEmpty
                                ? 'Ответ формируется…'
                                : message.content,
                            style: const TextStyle(
                              color: _OliveTokens.textPrimary,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: const BoxDecoration(
                    color: _OliveTokens.surface,
                    border: Border(top: BorderSide(color: _OliveTokens.border)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _inputController,
                          style:
                              const TextStyle(color: _OliveTokens.textPrimary),
                          decoration: const InputDecoration(
                            hintText: 'Введите сообщение',
                            hintStyle:
                                TextStyle(color: _OliveTokens.textSecondary),
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => _sendPrompt(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        onPressed: _isStreaming ? null : _sendPrompt,
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            width: 300,
            color: _OliveTokens.surface,
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Артефакты',
                  style: TextStyle(
                    color: _OliveTokens.textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: _artifacts.isEmpty
                      ? const Center(
                          child: Text(
                            'Нет артефактов',
                            style:
                                TextStyle(color: _OliveTokens.textSecondary),
                          ),
                        )
                      : ListView.builder(
                          itemCount: _artifacts.length,
                          itemBuilder: (context, index) {
                            final artifact = _artifacts[index];
                            return ListTile(
                              title: Text(
                                artifact.fileName,
                                style: const TextStyle(
                                  color: _OliveTokens.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                artifact.fileType.dbValue,
                                style: const TextStyle(
                                  color: _OliveTokens.textSecondary,
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}