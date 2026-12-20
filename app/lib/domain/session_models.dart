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

  factory ChatSession.fromJson(Map<String, dynamic> json) {
    final rawShare = json.containsKey('share_memory')
        ? json['share_memory']
        : json['shareMemory'];

    return ChatSession(
      id: json['id'] is String ? json['id'] as String : 'sess-unknown',
      title: json['title'] is String ? json['title'] as String : 'Без названия',
      caseId: json['case_id'] is String
          ? json['case_id'] as String
          : 'CASE-DEFAULT',
      stage: json['stage'] is String
          ? json['stage'] as String
          : 'BUSINESS_REQUIREMENTS',
      activeRoleCode: json['active_agent_role'] is String
          ? json['active_agent_role'] as String
          : json['activeRoleCode'] is String
          ? json['activeRoleCode'] as String
          : 'BA',
      shareMemory: _parseBool(rawShare, fallback: true),
      updatedAt:
          DateTime.tryParse(
            json['updated_at'] is String ? json['updated_at'] as String : '',
          ) ??
          DateTime.now(),
    );
  }

  static bool _parseBool(dynamic value, {required bool fallback}) {
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final normalized = value.trim().toLowerCase();
      if (normalized == 'true' || normalized == '1') return true;
      if (normalized == 'false' || normalized == '0') return false;
    }
    return fallback;
  }
}
