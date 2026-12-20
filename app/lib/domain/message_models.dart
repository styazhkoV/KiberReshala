enum MessageStatus {
  streaming,
  completed,
  cancelled,
  error;

  String get wireValue => name;

  static MessageStatus fromWire(String? raw) {
    switch (raw) {
      case 'streaming':
        return MessageStatus.streaming;
      case 'cancelled':
        return MessageStatus.cancelled;
      case 'error':
        return MessageStatus.error;
      case 'completed':
      default:
        return MessageStatus.completed;
    }
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.sessionId,
    required this.sender,
    required this.agentRole,
    required this.content,
    required this.status,
    required this.createdAt,
    this.modelName,
    this.errorMessage,
    this.promptTokens = 0,
    this.completionTokens = 0,
  });

  final String id;
  final String sessionId;
  final String sender;
  final String agentRole;
  final String content;
  final MessageStatus status;
  final DateTime createdAt;
  final String? modelName;
  final String? errorMessage;
  final int promptTokens;
  final int completionTokens;

  ChatMessage copyWith({
    String? content,
    MessageStatus? status,
    String? modelName,
    String? errorMessage,
    int? promptTokens,
    int? completionTokens,
  }) {
    return ChatMessage(
      id: id,
      sessionId: sessionId,
      sender: sender,
      agentRole: agentRole,
      content: content ?? this.content,
      status: status ?? this.status,
      createdAt: createdAt,
      modelName: modelName ?? this.modelName,
      errorMessage: errorMessage ?? this.errorMessage,
      promptTokens: promptTokens ?? this.promptTokens,
      completionTokens: completionTokens ?? this.completionTokens,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'session_id': sessionId,
    'sender': sender,
    'agent_role': agentRole,
    'content': content,
    'status': status.wireValue,
    'model_name': modelName,
    'error_message': errorMessage,
    'prompt_tokens': promptTokens,
    'completion_tokens': completionTokens,
    'created_at': createdAt.toIso8601String(),
  };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
    id: json['id'] is String ? json['id'] as String : '',
    sessionId: json['session_id'] is String ? json['session_id'] as String : '',
    sender: json['sender'] is String ? json['sender'] as String : 'assistant',
    agentRole: json['agent_role'] is String
        ? json['agent_role'] as String
        : 'BA',
    content: json['content'] is String ? json['content'] as String : '',
    status: MessageStatus.fromWire(
      json['status'] is String ? json['status'] as String : null,
    ),
    modelName: json['model_name'] is String
        ? json['model_name'] as String
        : null,
    errorMessage: json['error_message'] is String
        ? json['error_message'] as String
        : null,
    promptTokens: json['prompt_tokens'] is num
        ? (json['prompt_tokens'] as num).toInt()
        : 0,
    completionTokens: json['completion_tokens'] is num
        ? (json['completion_tokens'] as num).toInt()
        : 0,
    createdAt:
        DateTime.tryParse(
          json['created_at'] is String ? json['created_at'] as String : '',
        ) ??
        DateTime.now(),
  );
}
