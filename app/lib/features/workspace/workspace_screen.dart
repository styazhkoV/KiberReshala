import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../../data/messages_json_store.dart';
import '../../data/sessions_json_store.dart';
import '../../domain/message_models.dart';
import '../../domain/session_models.dart';

enum AgentRole {
  ba('BA', 'Бизнес-анализ', Color(0xFF8FB996)),
  sa('SA', 'Системный анализ', Color(0xFFA7C4A0)),
  architect('ARCHITECT', 'Архитектура', Color(0xFFC2B280)),
  coder('CODER', 'Код', Color(0xFF6EE7B7));

  const AgentRole(this.code, this.label, this.accent);
  final String code;
  final String label;
  final Color accent;

  static AgentRole fromCode(String code) {
    return AgentRole.values.firstWhere(
      (r) => r.code == code,
      orElse: () => AgentRole.ba,
    );
  }
}

class _OliveTokens {
  static const bgCanvas = Color(0xFF0A0F0C);
  static const surfaceRail = Color(0xFF101713);
  static const surfaceCard = Color(0xFF151F18);
  static const surfaceElevated = Color(0xFF1B271F);
  static const borderSoft = Color(0xFF2B3A30);
  static const borderActive = Color(0xFF688268);
  static const textPrimary = Color(0xFFE7EFE8);
  static const textSecondary = Color(0xFFA3B5A6);
  static const sageAccent = Color(0xFFB5C9A8);
}

class WorkspaceScreen extends StatefulWidget {
  const WorkspaceScreen({super.key});

  @override
  State<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends State<WorkspaceScreen> {
  final SessionsJsonStore _sessionsStore = SessionsJsonStore();
  final MessagesJsonStore _messagesStore = MessagesJsonStore();
  final TextEditingController _promptController = TextEditingController();

  List<ChatSession> _sessions = [];
  String? _activeSessionId;
  String _sessionQuery = '';
  bool _loadingSessions = true;

  AgentRole _role = AgentRole.ba;
  String _model = 'qwen3.5:4b';
  bool _loopbackOnline = false;

  final Map<String, List<ChatMessage>> _messagesBySession = {};

  @override
  void initState() {
    super.initState();
    _initSessions();
  }

  @override
  void dispose() {
    _promptController.dispose();
    super.dispose();
  }

  ChatSession? get _activeSession {
    if (_sessions.isEmpty) return null;
    return _sessions.firstWhere(
      (s) => s.id == _activeSessionId,
      orElse: () => _sessions.first,
    );
  }

  Future<List<ChatMessage>> _loadNormalizedMessages(String sessionId) async {
    final raw = await _messagesStore.loadForSession(sessionId);
    var changed = false;
    final normalized = raw.map((m) {
      if (m.status == MessageStatus.streaming) {
        changed = true;
        return m.copyWith(
          status: MessageStatus.cancelled,
          errorMessage: 'Прервано при перезапуске приложения',
        );
      }
      return m;
    }).toList();
    if (changed) {
      await _messagesStore.saveForSession(sessionId, normalized);
    }
    return normalized;
  }

  Future<void> _initSessions() async {
    final loaded = await _sessionsStore.loadSessions();
    if (!mounted) return;

    final first = loaded.isNotEmpty ? loaded.first : null;
    List<ChatMessage> firstMessages = const [];
    if (first != null) {
      firstMessages = await _loadNormalizedMessages(first.id);
      if (firstMessages.isEmpty) {
        firstMessages = [
          ChatMessage(
            id: 'sys-${first.id}',
            sessionId: first.id,
            sender: 'system',
            agentRole: first.activeRoleCode,
            content: 'Сессия «${first.title}» (${first.caseId}) загружена.',
            status: MessageStatus.completed,
            createdAt: DateTime.now(),
          ),
        ];
        await _messagesStore.saveForSession(first.id, firstMessages);
      }
    }

    if (!mounted) return;
    setState(() {
      _sessions = loaded;
      _activeSessionId = first?.id;
      _role = first != null
          ? AgentRole.fromCode(first.activeRoleCode)
          : AgentRole.ba;
      _loadingSessions = false;
      if (first != null) {
        _messagesBySession[first.id] = firstMessages;
      }
    });
  }

  Future<void> _selectSession(ChatSession session) async {
    final loaded = await _loadNormalizedMessages(session.id);
    if (!mounted) return;

    setState(() {
      _activeSessionId = session.id;
      _role = AgentRole.fromCode(session.activeRoleCode);
      _messagesBySession[session.id] = loaded.isEmpty
          ? [
              ChatMessage(
                id: 'sys-${session.id}',
                sessionId: session.id,
                sender: 'system',
                agentRole: session.activeRoleCode,
                content:
                    'Активна сессия «${session.title}» · этап ${session.stage}.',
                status: MessageStatus.completed,
                createdAt: DateTime.now(),
              ),
            ]
          : loaded;
    });
  }

  Future<void> _createSession() async {
    final baseCaseId = _activeSession?.caseId ?? 'CASE-001';
    final now = DateTime.now();
    final created = ChatSession(
      id: 'sess-${now.millisecondsSinceEpoch}',
      title: 'Сессия ${_sessions.length + 1}',
      caseId: baseCaseId,
      stage: 'BUSINESS_REQUIREMENTS',
      activeRoleCode: _role.code,
      shareMemory: true,
      updatedAt: now,
    );
    final updated = [created, ..._sessions];
    await _sessionsStore.saveSessions(updated);

    final initialMessages = [
      ChatMessage(
        id: 'sys-${created.id}',
        sessionId: created.id,
        sender: 'system',
        agentRole: _role.code,
        content: 'Создана сессия «${created.title}» (${created.caseId}).',
        status: MessageStatus.completed,
        createdAt: now,
      ),
    ];
    await _messagesStore.saveForSession(created.id, initialMessages);
    if (!mounted) return;

    setState(() {
      _sessions = updated;
      _activeSessionId = created.id;
      _messagesBySession[created.id] = initialMessages;
    });
  }

  Future<void> _updateActiveSessionRole(AgentRole role) async {
    final current = _activeSession;
    if (current == null) return;

    final updatedSession = current.copyWith(
      activeRoleCode: role.code,
      updatedAt: DateTime.now(),
    );
    final updatedList =
        _sessions.map((s) => s.id == current.id ? updatedSession : s).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    await _sessionsStore.saveSessions(updatedList);
    if (!mounted) return;

    setState(() {
      _role = role;
      _sessions = updatedList;
    });
  }

  Future<void> _toggleShareMemory(ChatSession session) async {
    final updatedSession = session.copyWith(
      shareMemory: !session.shareMemory,
      updatedAt: DateTime.now(),
    );
    final updatedList = _sessions
        .map((s) => s.id == session.id ? updatedSession : s)
        .toList();

    await _sessionsStore.saveSessions(updatedList);
    if (!mounted) return;
    setState(() => _sessions = updatedList);
  }

  Future<void> _deleteSession(ChatSession session) async {
    if (_sessions.length <= 1) return;
    final next = _sessions.where((s) => s.id != session.id).toList();
    await _sessionsStore.saveSessions(next);
    await _messagesStore.deleteSession(session.id);
    if (!mounted) return;

    setState(() {
      _sessions = next;
      _messagesBySession.remove(session.id);
      if (_activeSessionId == session.id) {
        _activeSessionId = next.first.id;
        _role = AgentRole.fromCode(next.first.activeRoleCode);
      }
    });
  }

  Future<void> _sendPrompt() async {
    final text = _promptController.text.trim();
    final session = _activeSession;
    if (text.isEmpty || session == null) return;

    final now = DateTime.now();
    final currentList = List<ChatMessage>.from(
      _messagesBySession[session.id] ?? const [],
    );
    currentList.add(
      ChatMessage(
        id: 'msg-${now.microsecondsSinceEpoch}-u',
        sessionId: session.id,
        sender: 'user',
        agentRole: _role.code,
        content: text,
        status: MessageStatus.completed,
        createdAt: now,
      ),
    );
    currentList.add(
      ChatMessage(
        id: 'msg-${now.microsecondsSinceEpoch + 1}-a',
        sessionId: session.id,
        sender: 'assistant',
        agentRole: _role.code,
        content:
            'Черновик ответа в режиме ${_role.code} (модель $_model). Подключите клиент 127.0.0.1 для потокового вывода.',
        status: MessageStatus.completed,
        modelName: _model,
        createdAt: now.add(const Duration(milliseconds: 1)),
      ),
    );

    final updatedSession = session.copyWith(updatedAt: now);
    final updatedSessions =
        _sessions.map((s) => s.id == session.id ? updatedSession : s).toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    await _sessionsStore.saveSessions(updatedSessions);
    await _messagesStore.saveForSession(session.id, currentList);
    if (!mounted) return;

    setState(() {
      _messagesBySession[session.id] = currentList;
      _sessions = updatedSessions;
      _promptController.clear();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _OliveTokens.bgCanvas,
      body: Padding(
        padding: const EdgeInsets.all(10),
        child: Column(
          children: [
            _buildTopBar(),
            const SizedBox(height: 10),
            Expanded(
              child: Row(
                children: [
                  _buildSessionsRail(),
                  const SizedBox(width: 10),
                  Expanded(child: _buildChatCanvas()),
                  const SizedBox(width: 10),
                  _buildArtifactsDrawer(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    final active = _activeSession;
    return Container(
      height: 54,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: _OliveTokens.surfaceRail,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _OliveTokens.borderSoft),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.eco_outlined,
            color: _OliveTokens.sageAccent,
            size: 20,
          ),
          const SizedBox(width: 10),
          const Flexible(
            child: Text(
              'KiberРешала',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 15,
                color: _OliveTokens.textPrimary,
              ),
            ),
          ),
          if (active != null) ...[
            const SizedBox(width: 14),
            Flexible(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _OliveTokens.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _OliveTokens.borderSoft),
                ),
                child: Text(
                  '${active.caseId} · ${active.stage}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: _OliveTokens.textSecondary,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(width: 14),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 170),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _model,
                  isDense: true,
                  isExpanded: true,
                  dropdownColor: _OliveTokens.surfaceElevated,
                  borderRadius: BorderRadius.circular(16),
                  style: const TextStyle(
                    color: _OliveTokens.textPrimary,
                    fontSize: 13,
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: 'qwen3.5:4b',
                      child: Text('Ollama · qwen3.5:4b'),
                    ),
                    DropdownMenuItem(
                      value: 'llama-server',
                      child: Text('llama-server · GGUF'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _model = v ?? _model),
                ),
              ),
            ),
          ),
          const Spacer(),
          Flexible(
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => _loopbackOnline = !_loopbackOnline),
              child: Container(
                constraints: const BoxConstraints(maxWidth: 190),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: _loopbackOnline
                      ? const Color(0xFF1A3324)
                      : const Color(0xFF2B2918),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _loopbackOnline
                        ? const Color(0xFF4ADE80).withValues(alpha: 0.45)
                        : const Color(0xFFC2B280).withValues(alpha: 0.45),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.circle,
                      size: 9,
                      color: _loopbackOnline
                          ? const Color(0xFF4ADE80)
                          : const Color(0xFFD4C07A),
                    ),
                    const SizedBox(width: 7),
                    Flexible(
                      child: Text(
                        _loopbackOnline
                            ? '127.0.0.1 OK'
                            : 'Loopback не проверен',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: _OliveTokens.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSessionsRail() {
    final query = _sessionQuery.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _sessions
        : _sessions.where((s) {
            return s.title.toLowerCase().contains(query) ||
                s.caseId.toLowerCase().contains(query);
          }).toList();

    return SizedBox(
      width: 268,
      child: Container(
        decoration: BoxDecoration(
          color: _OliveTokens.surfaceRail,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _OliveTokens.borderSoft),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Text(
                  'Сессии',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: _OliveTokens.textPrimary,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(
                    Icons.add_rounded,
                    size: 20,
                    color: _OliveTokens.sageAccent,
                  ),
                  onPressed: _loadingSessions ? null : _createSession,
                  tooltip: 'Новая сессия',
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (v) => setState(() => _sessionQuery = v),
              style: const TextStyle(
                fontSize: 13,
                color: _OliveTokens.textPrimary,
              ),
              decoration: InputDecoration(
                hintText: 'Поиск по делу / названию...',
                hintStyle: const TextStyle(
                  color: _OliveTokens.textSecondary,
                  fontSize: 12,
                ),
                prefixIcon: const Icon(
                  Icons.search,
                  size: 18,
                  color: _OliveTokens.textSecondary,
                ),
                filled: true,
                fillColor: _OliveTokens.surfaceCard,
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(
                  vertical: 10,
                  horizontal: 12,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: _OliveTokens.borderSoft),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(
                    color: _OliveTokens.borderActive,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: _loadingSessions
                  ? const Center(
                      child: CircularProgressIndicator(
                        color: _OliveTokens.sageAccent,
                      ),
                    )
                  : ListView.separated(
                      itemCount: filtered.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final s = filtered[index];
                        final selected = s.id == _activeSessionId;
                        return AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          decoration: BoxDecoration(
                            color: selected
                                ? _OliveTokens.surfaceElevated
                                : _OliveTokens.surfaceCard,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(
                              color: selected
                                  ? _OliveTokens.borderActive
                                  : _OliveTokens.borderSoft,
                            ),
                          ),
                          child: ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.only(
                              left: 12,
                              right: 4,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                            onTap: () => _selectSession(s),
                            title: Text(
                              s.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: _OliveTokens.textPrimary,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            subtitle: Text(
                              '${s.caseId} · ${s.activeRoleCode}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 11,
                                color: _OliveTokens.textSecondary,
                              ),
                            ),
                            trailing: SizedBox(
                              width: 64,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    onTap: () => _toggleShareMemory(s),
                                    child: Padding(
                                      padding: const EdgeInsets.all(6),
                                      child: Icon(
                                        s.shareMemory
                                            ? Icons.hub
                                            : Icons.hub_outlined,
                                        size: 16,
                                        color: s.shareMemory
                                            ? _OliveTokens.sageAccent
                                            : _OliveTokens.textSecondary,
                                      ),
                                    ),
                                  ),
                                  PopupMenuButton<String>(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                      minWidth: 28,
                                    ),
                                    color: _OliveTokens.surfaceElevated,
                                    icon: const Icon(
                                      Icons.more_vert,
                                      size: 16,
                                      color: _OliveTokens.textSecondary,
                                    ),
                                    onSelected: (action) {
                                      if (action == 'delete') {
                                        _deleteSession(s);
                                      }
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
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildChatCanvas() {
    final activeId = _activeSessionId;
    final messages = activeId != null
        ? (_messagesBySession[activeId] ?? const <ChatMessage>[])
        : const <ChatMessage>[];

    return Container(
      decoration: BoxDecoration(
        color: _OliveTokens.surfaceRail,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: _OliveTokens.borderSoft),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: _OliveTokens.borderSoft),
              ),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: AgentRole.values.map((role) {
                  final selected = role == _role;
                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      selected: selected,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      backgroundColor: _OliveTokens.surfaceCard,
                      selectedColor: role.accent.withValues(alpha: 0.20),
                      side: BorderSide(
                        color: selected ? role.accent : _OliveTokens.borderSoft,
                      ),
                      label: Text(
                        '${role.code} · ${role.label}',
                        style: TextStyle(
                          fontSize: 12,
                          color: selected
                              ? _OliveTokens.textPrimary
                              : _OliveTokens.textSecondary,
                        ),
                      ),
                      onSelected: (_) => _updateActiveSessionRole(role),
                    ),
                  );
                }).toList(),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(24, 20, 24, 16),
              itemCount: messages.length,
              itemBuilder: (context, index) {
                final m = messages[index];
                final role = AgentRole.fromCode(m.agentRole);
                final isUser = m.sender == 'user';
                return Align(
                  alignment: isUser
                      ? Alignment.centerRight
                      : Alignment.centerLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 740),
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: isUser
                          ? const Color(0xFF223326)
                          : _OliveTokens.surfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color: isUser
                            ? _OliveTokens.borderActive
                            : role.accent.withValues(alpha: 0.32),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${m.sender.toUpperCase()} · ${role.code} · ${m.status.name}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 0.4,
                            color: role.accent,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          m.content,
                          style: const TextStyle(
                            color: _OliveTokens.textPrimary,
                            height: 1.45,
                          ),
                        ),
                        if (m.errorMessage != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            m.errorMessage!,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFFE5A93C),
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
          _buildFrostedComposer(),
        ],
      ),
    );
  }

  Widget _buildFrostedComposer() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: ShaderMask(
            shaderCallback: (rect) {
              return const LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0.0, 0.03, 0.97, 1.0],
              ).createShader(rect);
            },
            blendMode: BlendMode.dstIn,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  padding: const EdgeInsets.fromLTRB(18, 10, 10, 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1A251D).withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(26),
                    border: Border.all(
                      color: _OliveTokens.sageAccent.withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _promptController,
                          minLines: 1,
                          maxLines: 4,
                          onSubmitted: (_) => _sendPrompt(),
                          style: const TextStyle(
                            color: _OliveTokens.textPrimary,
                            fontSize: 14,
                          ),
                          decoration: InputDecoration(
                            hintText:
                                'Спросить ${_role.code} или поставить задачу...',
                            hintStyle: const TextStyle(
                              color: _OliveTokens.textSecondary,
                              fontSize: 13,
                            ),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      FilledButton(
                        onPressed: _sendPrompt,
                        style: FilledButton.styleFrom(
                          backgroundColor: _OliveTokens.sageAccent,
                          foregroundColor: _OliveTokens.bgCanvas,
                          shape: const CircleBorder(),
                          padding: const EdgeInsets.all(10),
                        ),
                        child: const Icon(Icons.arrow_upward_rounded, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildArtifactsDrawer() {
    return SizedBox(
      width: 276,
      child: Container(
        decoration: BoxDecoration(
          color: _OliveTokens.surfaceRail,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: _OliveTokens.borderSoft),
        ),
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Артефакты и контекст',
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: _OliveTokens.textPrimary,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              decoration: BoxDecoration(
                color: _OliveTokens.surfaceCard,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: _OliveTokens.borderSoft),
              ),
              child: const ListTile(
                dense: true,
                leading: Icon(
                  Icons.description_outlined,
                  color: _OliveTokens.sageAccent,
                ),
                title: Text(
                  'Спецификации / файлы',
                  style: TextStyle(color: _OliveTokens.textPrimary),
                ),
                subtitle: Text(
                  'Статусы: PENDING · INDEXED · FAILED',
                  style: TextStyle(
                    fontSize: 11,
                    color: _OliveTokens.textSecondary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Активные стадии',
              style: TextStyle(fontSize: 12, color: _OliveTokens.textSecondary),
            ),
            const SizedBox(height: 8),
            for (final stage in const [
              'BUSINESS_REQUIREMENTS',
              'TECHNICAL_SPEC',
              'ARCHITECTURE',
            ])
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: _OliveTokens.surfaceCard,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: _OliveTokens.borderSoft),
                ),
                child: Text(
                  '• $stage',
                  style: const TextStyle(
                    fontSize: 12,
                    color: _OliveTokens.textPrimary,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
