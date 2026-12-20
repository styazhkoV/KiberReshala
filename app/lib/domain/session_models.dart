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
  final String stage; // BUSINESS_REQUIREMENTS | TECHNICAL_SPEC | ARCHITECTURE
  final String activeRoleCode; // BA | SA | ARCHITECT | CODER
  final bool shareMemory;
  final DateTime updatedAt;

  ChatSession copyWith({
    String? title,
    String? caseId,
    String? stage,
    String? activeRoleCode,
    bool? shareMemory,
    DateTime? updatedAt,
  }) {
    return ChatSession(
      id: id,
      title: title ?? this.title,
      caseId: caseId ?? this.caseId,
      stage: stage ?? this.stage,
      activeRoleCode: activeRoleCode ?? this.activeRoleCode,
      shareMemory: shareMemory ?? this.shareMemory,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'case_id': caseId,
        'stage': stage,
        'active_agent_role': activeRoleCode,
        'share_memory': shareMemory ? 1 : 0,
        'updated_at': updatedAt.toIso8601String(),
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) => ChatSession(
        id: json['id'] as String,
        title: json['title'] as String? ?? 'Без названия',
        caseId: json['case_id'] as String? ?? 'CASE-DEFAULT',
        stage: json['stage'] as String? ?? 'BUSINESS_REQUIREMENTS',
        activeRoleCode: json['active_agent_role'] as String? ?? 'BA',
        shareMemory: (json['share_memory'] as int? ?? 1) == 1,
        updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ??
            DateTime.now(),
      );
}