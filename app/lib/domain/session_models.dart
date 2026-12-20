class ChatSession {
  const ChatSession({
    required this.id,
    required this.title,
    required this.caseId,
    required this.stage,
    required this.activeRoleCode,
    required this.shareMemory,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String caseId;
  final String stage;
  final String activeRoleCode;
  final bool shareMemory;
  final DateTime updatedAt;

  ChatSession copyWith({
    String? id,
    String? title,
    String? caseId,
    String? stage,
    String? activeRoleCode,
    bool? shareMemory,
    DateTime? updatedAt,
  }) {
    return ChatSession(
      id: id ?? this.id,
      title: title ?? this.title,
      caseId: caseId ?? this.caseId,
      stage: stage ?? this.stage,
      activeRoleCode: activeRoleCode ?? this.activeRoleCode,
      shareMemory: shareMemory ?? this.shareMemory,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    return ChatSession(
      id: json['id'] as String? ?? '',
      title: json['title'] as String? ?? 'Новая сессия',
      caseId: json['case_id'] as String? ?? 'CASE-001',
      stage: json['stage'] as String? ?? 'BUSINESS_REQUIREMENTS',
      activeRoleCode: json['active_role_code'] as String? ?? 'BA',
      shareMemory: json['share_memory'] as bool? ?? true,
      updatedAt:
          DateTime.tryParse(json['updated_at'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'case_id': caseId,
    'stage': stage,
    'active_role_code': activeRoleCode,
    'share_memory': shareMemory,
    'updated_at': updatedAt.toIso8601String(),
  };
}
