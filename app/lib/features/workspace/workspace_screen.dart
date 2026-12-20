import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../data/messages_json_store.dart';
import '../../data/sessions_json_store.dart';
import '../../domain/message_models.dart';
import '../../domain/session_models.dart';
import '../../services/windows_telemetry_service.dart';

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key, this.telemetryService});

  final WindowsTelemetryService? telemetryService;

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen>
    with WidgetsBindingObserver {
  static const List<({String code, String label})> _roles = [
    (code: 'BA', label: 'BA · Бизнес-анализ'),
    (code: 'SA', label: 'SA · Системный анализ'),
    (code: 'ARCHITECT', label: 'ARCHITECT · Архитектура'),
    (code: 'CODER', label: 'CODER · Код'),
  ];

  static const List<String> _models = [
    'qwen3.5:4b',
    'qwen2.5-coder:7b',
    'llama3.2:3b',
  ];

  final SessionsJsonStore _sessionsStore = SessionsJsonStore();
  final MessagesJsonStore _messagesStore = MessagesJsonStore();
  late final WindowsTelemetryService _telemetryService;

  final TextEditingController _searchController = TextEditingController();
  final TextEditingController _promptController = TextEditingController();
  final ScrollController _messagesController = ScrollController();

  List<ChatSession> _sessions = [];
  Map<String, List<ChatMessage>> _messagesBySession = {};
  String? _activeSessionId;

  String _selectedModel = _models.first;
  bool _ollamaOk = false;
  bool _loading = true;
  bool _isStreaming = false;
  HttpClient? _activeStreamClient;

  Timer? _healthTimer;
  StreamSubscription<TelemetrySnapshot>? _telemetrySubscription;
  TelemetrySnapshot _telemetry = TelemetrySnapshot.unavailable;
  String _rightPanelTab = 'telemetry';
  String? _selectedTelemetryCard;

  ChatSession? get _activeSession {
    final id = _activeSessionId;
    if (id == null) return null;
    for (final s in _sessions) {
      if (s.id == id) return s;
    }
    return _sessions.isNotEmpty ? _sessions.first : null;
  }

  List<ChatMessage> get _activeMessages {
    final session = _activeSession;
    if (session == null) return const [];
    return _messagesBySession[session.id] ?? const [];
  }

  @override
  void initState() {
    super.initState();
    _telemetryService =
        widget.telemetryService ?? WindowsTelemetryService();
    WidgetsBinding.instance.addObserver(this);
    _initWorkspace();
    _checkOllamaHealth();
    _telemetryService.start();
    _telemetrySubscription =
        _telemetryService.stream.listen((snapshot) {
      if (mounted) setState(() => _telemetry = snapshot);
    });
    _healthTimer = Timer.periodic(
      const Duration(seconds: 8),
      (_) => _checkOllamaHealth(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _healthTimer?.cancel();
    _telemetrySubscription?.cancel();
    _telemetryService.dispose();
    _activeStreamClient?.close(force: true);
    _searchController.dispose();
    _promptController.dispose();
    _messagesController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      _telemetryService.pause();
    } else if (state == AppLifecycleState.resumed) {
      _telemetryService.resume();
    }
  }

  Future<void> _initWorkspace() async {
    try {
      final sessions = await _sessionsStore.loadSessions();
      final messages = await _messagesStore.loadAllBySession();

      final normalizedMessages = <String, List<ChatMessage>>{};
      var hadStuckStreaming = false;

      for (final entry in messages.entries) {
        final fixed = entry.value.map((m) {
          if (m.status == MessageStatus.streaming) {
            hadStuckStreaming = true;
            return m.copyWith(
              status: MessageStatus.cancelled,
              errorMessage:
                  m.errorMessage ?? 'Генерация прервана при перезапуске',
            );
          }
          return m;
        }).toList();
        normalizedMessages[entry.key] = fixed;
      }

      if (hadStuckStreaming) {
        await _messagesStore.saveAllBySession(normalizedMessages);
      }

      if (!mounted) return;
      setState(() {
        _sessions = sessions;
        _messagesBySession = normalizedMessages;
        _activeSessionId = sessions.isNotEmpty ? sessions.first.id : null;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
      });
    }
  }

  Future<void> _checkOllamaHealth() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
    var ok = false;
    try {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:11434/api/tags'));
      final res = await req.close().timeout(const Duration(seconds: 2));
      ok = res.statusCode == 200;
      await res.drain<void>();
    } catch (_) {
      ok = false;
    } finally {
      client.close(force: true);
    }

    if (!mounted) return;
    if (ok != _ollamaOk) {
      setState(() => _ollamaOk = ok);
    }
  }

  Future<void> _createSession() async {
    final now = DateTime.now();
    final id = 'sess-${now.microsecondsSinceEpoch}';
    final created = ChatSession(
      id: id,
      title: 'Новое дело ${_sessions.length + 1}',
      caseId: 'CASE-${(_sessions.length + 1).toString().padLeft(3, '0')}',
      stage: 'BUSINESS_REQUIREMENTS',
      activeRoleCode: 'BA',
      shareMemory: true,
      updatedAt: now,
    );

    final updated = [created, ..._sessions];
    setState(() {
      _sessions = updated;
      _activeSessionId = created.id;
      _messagesBySession[created.id] = const [];
    });
    await _sessionsStore.saveSessions(updated);
  }

  Future<void> _toggleShareMemory(ChatSession session) async {
    final updatedSession = session.copyWith(
      shareMemory: !session.shareMemory,
      updatedAt: DateTime.now(),
    );
    final updatedList = _sessions
        .map((s) => s.id == session.id ? updatedSession : s)
        .toList();
    setState(() => _sessions = updatedList);
    await _sessionsStore.saveSessions(updatedList);
  }

  Future<void> _deleteSession(ChatSession session) async {
    final updatedList = _sessions.where((s) => s.id != session.id).toList();
    final updatedMessages = Map<String, List<ChatMessage>>.from(_messagesBySession)
      ..remove(session.id);

    setState(() {
      _sessions = updatedList;
      _messagesBySession = updatedMessages;
      if (_activeSessionId == session.id) {
        _activeSessionId = updatedList.isNotEmpty ? updatedList.first.id : null;
      }
    });

    await _sessionsStore.saveSessions(updatedList);
    await _messagesStore.deleteSession(session.id);
  }

  Future<void> _selectRole(String roleCode) async {
    final session = _activeSession;
    if (session == null) return;

    final updatedSession = session.copyWith(
      activeRoleCode: roleCode,
      updatedAt: DateTime.now(),
    );
    final updatedList = _sessions
        .map((s) => s.id == session.id ? updatedSession : s)
        .toList();
    setState(() => _sessions = updatedList);
    await _sessionsStore.saveSessions(updatedList);
  }

  Future<void> _sendPrompt() async {
    final session = _activeSession;
    final text = _promptController.text.trim();
    if (session == null || text.isEmpty || _isStreaming) return;

    _promptController.clear();

    final now = DateTime.now();
    final userMsg = ChatMessage(
      id: 'msg-u-${now.microsecondsSinceEpoch}',
      sessionId: session.id,
      sender: 'user',
      agentRole: session.activeRoleCode,
      content: text,
      status: MessageStatus.completed,
      createdAt: now,
    );

    final assistantId = 'msg-a-${now.microsecondsSinceEpoch + 1}';
    final assistantMsg = ChatMessage(
      id: assistantId,
      sessionId: session.id,
      sender: 'assistant',
      agentRole: session.activeRoleCode,
      content: '',
      status: MessageStatus.streaming,
      createdAt: now.add(const Duration(milliseconds: 1)),
      modelName: _selectedModel,
    );

    final currentList = List<ChatMessage>.from(_activeMessages)
      ..addAll([userMsg, assistantMsg]);

    setState(() {
      _messagesBySession[session.id] = currentList;
      _isStreaming = true;
    });
    _scrollToBottom();

    await _messagesStore.saveForSession(session.id, currentList);

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 5);
    _activeStreamClient = client;

    final buffer = StringBuffer();
    try {
      final history = currentList
          .where((m) => m.id != assistantId && m.status != MessageStatus.error)
          .map((m) => {
                'role': m.sender == 'user' ? 'user' : 'assistant',
                'content': m.content,
              })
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

      final req = await client.postUrl(Uri.parse('http://127.0.0.1:11434/api/chat'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(payload));

      final res = await req.close();
      if (res.statusCode != 200) {
        throw HttpException('Ollama HTTP ${res.statusCode}');
      }

      final lines = res.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (line.trim().isEmpty) continue;
        final chunk = jsonDecode(line) as Map<String, dynamic>;
        final msg = chunk['message'] as Map<String, dynamic>?;
        final delta = msg?['content'] as String? ?? '';
        if (delta.isNotEmpty) {
          buffer.write(delta);
          _updateAssistantMessage(
            sessionId: session.id,
            messageId: assistantId,
            content: buffer.toString(),
            status: MessageStatus.streaming,
          );
        }
      }

      _updateAssistantMessage(
        sessionId: session.id,
        messageId: assistantId,
        content: buffer.toString(),
        status: MessageStatus.completed,
      );
    } catch (e) {
      final wasCancelled = _activeStreamClient == null;
      _updateAssistantMessage(
        sessionId: session.id,
        messageId: assistantId,
        content: buffer.toString(),
        status: wasCancelled ? MessageStatus.cancelled : MessageStatus.error,
        errorMessage: wasCancelled ? 'Генерация остановлена' : e.toString(),
      );
    } finally {
      _activeStreamClient = null;
      client.close(force: true);
      if (mounted) {
        setState(() => _isStreaming = false);
      }
      final latest = _messagesBySession[session.id] ?? const [];
      await _messagesStore.saveForSession(session.id, latest);
    }
  }

  void _stopStreaming() {
    final client = _activeStreamClient;
    _activeStreamClient = null;
    client?.close(force: true);
  }

  void _updateAssistantMessage({
    required String sessionId,
    required String messageId,
    required String content,
    required MessageStatus status,
    String? errorMessage,
  }) {
    if (!mounted) return;
    final list = List<ChatMessage>.from(_messagesBySession[sessionId] ?? const []);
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
            .where((s) =>
                s.title.toLowerCase().contains(query) ||
                s.caseId.toLowerCase().contains(query))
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
                SizedBox(
                  width: 290,
                  child: _buildContextPanel(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTopBar() {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Row(
        children: [
          const Icon(Icons.eco_outlined, size: 20),
          const SizedBox(width: 8),
          const Flexible(
            child: Text(
              'KiberРешала',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
            ),
          ),
          const SizedBox(width: 14),
          DropdownButton<String>(
            value: _selectedModel,
            underline: const SizedBox.shrink(),
            items: _models
                .map((m) => DropdownMenuItem(value: m, child: Text(m)))
                .toList(),
            onChanged: (value) {
              if (value != null) setState(() => _selectedModel = value);
            },
          ),
          const Spacer(),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: _ollamaOk ? Colors.greenAccent : Colors.orangeAccent,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.circle,
                  size: 8,
                  color: _ollamaOk ? Colors.greenAccent : Colors.orangeAccent,
                ),
                const SizedBox(width: 6),
                Text(
                  _ollamaOk ? '127.0.0.1:11434 OK' : 'Ollama недоступна',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsSidebar(List<ChatSession> sessions) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Сессии',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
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
                          ? Theme.of(context)
                              .colorScheme
                              .primaryContainer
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
                        onTap: () => setState(() => _activeSessionId = session.id),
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
                      ),
                    );
                  },
                ),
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
                alignment:
                    isUser ? Alignment.centerRight : Alignment.centerLeft,
                child: Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  constraints: const BoxConstraints(maxWidth: 680),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${msg.sender.toUpperCase()} · ${msg.agentRole} · ${msg.status.wireValue}',
                        style: const TextStyle(fontSize: 11),
                      ),
                      const SizedBox(height: 4),
                      SelectableText(
                        msg.content.isEmpty && msg.status == MessageStatus.streaming
                            ? 'Генерация...'
                            : msg.content,
                      ),
                      if (msg.errorMessage != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          msg.errorMessage!,
                          style: const TextStyle(
                            color: Colors.orangeAccent,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _promptController,
                  minLines: 1,
                  maxLines: 4,
                  onSubmitted: (_) => _sendPrompt(),
                  decoration: const InputDecoration(
                    hintText: 'Спросить агента или поставить задачу...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                onPressed: _isStreaming ? _stopStreaming : _sendPrompt,
                icon: Icon(_isStreaming ? Icons.stop : Icons.arrow_upward),
                tooltip: _isStreaming ? 'Остановить' : 'Отправить',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildContextPanel() {
    final session = _activeSession;
    final scheme = Theme.of(context).colorScheme;

    return Container(
      color: const Color(0xFF0D130F),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
      child: Column(
        children: [
          Container(
            height: 38,
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: const Color(0xFF151D17),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: scheme.outlineVariant),
            ),
            child: Row(
              children: [
                _buildPanelTab('telemetry', Icons.monitor_heart_outlined,
                    'Телеметрия'),
                _buildPanelTab('artifacts', Icons.folder_copy_outlined,
                    'Артефакты'),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _rightPanelTab == 'telemetry'
                ? _buildTelemetryTab()
                : _buildArtifactsTab(session),
          ),
        ],
      ),
    );
  }

  Widget _buildPanelTab(String value, IconData icon, String label) {
    final selected = _rightPanelTab == value;
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _rightPanelTab = value),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF293729) : Colors.transparent,
            borderRadius: BorderRadius.circular(16),
            border: selected
                ? Border.all(color: const Color(0xFF8CA57F), width: 0.6)
                : null,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 14,
                  color: selected
                      ? const Color(0xFFC8D7BF)
                      : const Color(0xFF8C988D)),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? const Color(0xFFDDE7D8)
                        : const Color(0xFF8C988D),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTelemetryTab() {
    return Column(
      children: [
        Container(
          height: 28,
          padding: const EdgeInsets.only(left: 2),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Производительность',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFDDE7D8),
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _telemetryService.refresh,
                icon: const Icon(Icons.refresh, size: 16),
                tooltip: 'Обновить сейчас',
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        Expanded(
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: true),
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _buildMetricCard(
                  id: 'cpu',
                  title: 'ЦП',
                  accent: const Color(0xFF52C7D9),
                  history: _telemetryService.cpuHistory(),
                  leading:
                      '${_telemetry.cpuPercent.toStringAsFixed(0)}%',
                  detail:
                      '${_telemetry.cpuFrequencyGHz.toStringAsFixed(2)} ГГц',
                ),
                _buildMetricCard(
                  id: 'memory',
                  title: 'Память',
                  accent: const Color(0xFFB58AD6),
                  history: _telemetryService.memoryHistory(),
                  leading:
                      '${_telemetry.memoryUsedGb.toStringAsFixed(1)} / ${_telemetry.memoryTotalGb.toStringAsFixed(1)} ГБ',
                  detail:
                      '${_telemetry.memoryPercent.toStringAsFixed(0)}%',
                ),
                for (var i = 0; i < _telemetry.disks.length; i++)
                  _buildDiskCard(i, _telemetry.disks[i]),
                _buildNetworkCard(),
                _buildMetricCard(
                  id: 'gpu',
                  title: 'Графический процессор',
                  accent: const Color(0xFF91B36E),
                  history: _telemetryService.gpuHistory(),
                  leading:
                      '${_telemetry.gpu.loadPercent.toStringAsFixed(0)}%',
                  detail:
                      '${_telemetry.gpu.temperatureC.toStringAsFixed(0)} °C',
                  subtitle: _telemetry.gpu.model,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildArtifactsTab(ChatSession? session) {
    return ListView(
      padding: EdgeInsets.zero,
      children: [
        Container(
          height: 28,
          alignment: Alignment.centerLeft,
          child: const Text(
            'Артефакты и контекст',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFFDDE7D8),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF151D17),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF303B32)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(Icons.description_outlined, size: 18),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Спецификации / файлы',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'PENDING · INDEXED · FAILED',
                style: TextStyle(fontSize: 11, color: Color(0xFF9DAA9F)),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: Text(
                  session?.caseId ?? '—',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: Color(0xFFC8D7BF),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        const Text(
          'Стадия дела',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 6),
        Text(session?.stage ?? 'BUSINESS_REQUIREMENTS'),
        const SizedBox(height: 6),
        Text(
          session?.shareMemory == true
              ? 'Общая память: ВКЛ'
              : 'Общая память: ВЫКЛ',
        ),
      ],
    );
  }

  Widget _buildMetricCard({
    required String id,
    required String title,
    required Color accent,
    required List<double> history,
    required String leading,
    required String detail,
    String? subtitle,
  }) {
    final selected = _selectedTelemetryCard == id;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => setState(() => _selectedTelemetryCard = id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: subtitle == null ? 112 : 128,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected ? const Color(0xFF1A251C) : const Color(0xFF131A15),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? accent : const Color(0xFF303B32),
              width: selected ? 1.2 : 0.7,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    detail,
                    style: TextStyle(
                      fontSize: 11,
                      color: accent,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFFAAB3A7),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  SizedBox(
                    width: 78,
                    child: Text(
                      leading,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: SizedBox(
                      height: 38,
                      child: CustomPaint(
                        painter: SparklinePainter(history, accent),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDiskCard(int index, DiskTelemetry disk) {
    final id = 'disk-${disk.drive}';
    final accent = index.isEven
        ? const Color(0xFF69AFC2)
        : const Color(0xFF9DAF72);
    return _buildMetricCard(
      id: id,
      title: 'Диск $index (${disk.drive})',
      accent: accent,
      history: _telemetryService.diskHistory(disk.drive),
      leading: '${disk.activityPercent.toStringAsFixed(0)}%',
      detail: disk.type,
      subtitle: disk.name.isEmpty ? 'Локальный диск' : disk.name,
    );
  }

  Widget _buildNetworkCard() {
    final selected = _selectedTelemetryCard == 'network';
    String formatSpeed(double kbps) {
      if (kbps >= 1000) {
        return '${(kbps / 1000).toStringAsFixed(1)} Мбит/с';
      }
      return '${kbps.toStringAsFixed(0)} Кбит/с';
    }

    final history = [
      _telemetry.networkReceiveKbps,
      _telemetry.networkSendKbps,
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GestureDetector(
        onTap: () => setState(() => _selectedTelemetryCard = 'network'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 112,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: selected
                ? const Color(0xFF1A251C)
                : const Color(0xFF131A15),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected
                  ? const Color(0xFF52C7D9)
                  : const Color(0xFF303B32),
              width: selected ? 1.2 : 0.7,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ethernet',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'П: ${formatSpeed(_telemetry.networkReceiveKbps)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF69C8B5),
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'О: ${formatSpeed(_telemetry.networkSendKbps)}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF91AFCB),
                            ),
                          ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: 100,
                      height: 42,
                      child: CustomPaint(
                        painter: SparklinePainter(
                          history,
                          const Color(0xFF69C8B5),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class SparklinePainter extends CustomPainter {
  SparklinePainter(this.values, this.color);

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFF2A342D)
      ..strokeWidth = 0.5;
    for (var i = 1; i < 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (values.isEmpty) return;
    var maxValue = values.reduce((a, b) => a > b ? a : b);
    if (maxValue <= 0) maxValue = 1;

    final points = <Offset>[];
    for (var i = 0; i < values.length; i++) {
      final x = values.length == 1
          ? size.width / 2
          : size.width * i / (values.length - 1);
      final normalized = (values[i] / maxValue).clamp(0.0, 1.0);
      final y = size.height - normalized * (size.height - 4) - 2;
      points.add(Offset(x, y));
    }

    final fillPath = Path()..moveTo(points.first.dx, size.height);
    for (final point in points) {
      fillPath.lineTo(point.dx, point.dy);
    }
    fillPath.lineTo(points.last.dx, size.height);
    fillPath.close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..color = color.withValues(alpha: 0.12)
        ..style = PaintingStyle.fill,
    );

    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      linePath.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(SparklinePainter oldDelegate) =>
      oldDelegate.values != values || oldDelegate.color != color;
}
