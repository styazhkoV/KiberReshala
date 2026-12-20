import 'dart:convert';

class ArtifactFormatIndexer {
  static const List<String> pickerExtensions = [
    'txt',
    'md',
    'markdown',
    'rtf',
    'json',
    'yaml',
    'yml',
    'xml',
    'csv',
    'html',
    'css',
    'sql',
    'dart',
    'rs',
    'py',
    'js',
    'ts',
    'jsx',
    'tsx',
    'java',
    'kt',
    'cs',
    'c',
    'cpp',
    'h',
    'hpp',
    'go',
    'php',
    'rb',
    'sh',
    'bash',
    'toml',
    'ini',
    'env',
    'ps1',
    'log',
    'pdf',
    'doc',
    'docx',
    'xls',
    'xlsx',
  ];
}

enum ArtifactStatus {
  pending('PENDING'),
  indexed('INDEXED'),
  failed('FAILED');

  const ArtifactStatus(this.dbValue);
  final String dbValue;

  static ArtifactStatus fromDb(String? value) {
    switch (value?.toUpperCase()) {
      case 'INDEXED':
        return ArtifactStatus.indexed;
      case 'FAILED':
        return ArtifactStatus.failed;
      default:
        return ArtifactStatus.pending;
    }
  }
}

enum ArtifactFileType {
  code('CODE'),
  officeDoc('OFFICE_DOC'),
  excel('EXCEL'),
  pdf('PDF'),
  specification('SPECIFICATION');

  const ArtifactFileType(this.dbValue);
  final String dbValue;

  static ArtifactFileType fromExtension(String ext) {
    switch (ext.toLowerCase().replaceFirst('.', '')) {
      case 'dart':
      case 'rs':
      case 'py':
      case 'js':
      case 'ts':
      case 'json':
      case 'sql':
      case 'yaml':
      case 'yml':
      case 'ps1':
        return ArtifactFileType.code;
      case 'doc':
      case 'docx':
      case 'rtf':
        return ArtifactFileType.officeDoc;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return ArtifactFileType.excel;
      case 'pdf':
        return ArtifactFileType.pdf;
      default:
        return ArtifactFileType.specification;
    }
  }

  static ArtifactFileType fromDb(String? value) {
    return ArtifactFileType.values.firstWhere(
      (e) => e.dbValue == value?.toUpperCase(),
      orElse: () => ArtifactFileType.specification,
    );
  }
}

class ArtifactRecord {
  const ArtifactRecord({
    required this.id,
    required this.sessionId,
    required this.fileName,
    required this.filePath,
    required this.fileExtension,
    required this.fileType,
    required this.fileHash,
    required this.fileSizeBytes,
    required this.status,
    required this.createdAt,
    this.extractedText = '',
    this.enabledForLlm = true,
    this.verifiedByUser = false,
    this.needsReview = true,
    this.errorMessage,
  });

  final String id;
  final String? sessionId;
  final String fileName;
  final String filePath;
  final String fileExtension;
  final ArtifactFileType fileType;
  final String fileHash;
  final int fileSizeBytes;
  final ArtifactStatus status;
  final DateTime createdAt;
  final String extractedText;
  final bool enabledForLlm;
  final bool verifiedByUser;
  final bool needsReview;
  final String? errorMessage;

  ArtifactRecord copyWith({
    String? id,
    String? sessionId,
    String? fileName,
    String? filePath,
    String? fileExtension,
    ArtifactFileType? fileType,
    String? fileHash,
    int? fileSizeBytes,
    ArtifactStatus? status,
    DateTime? createdAt,
    String? extractedText,
    bool? enabledForLlm,
    bool? verifiedByUser,
    bool? needsReview,
    String? errorMessage,
    bool clearError = false,
  }) {
    return ArtifactRecord(
      id: id ?? this.id,
      sessionId: sessionId ?? this.sessionId,
      fileName: fileName ?? this.fileName,
      filePath: filePath ?? this.filePath,
      fileExtension: fileExtension ?? this.fileExtension,
      fileType: fileType ?? this.fileType,
      fileHash: fileHash ?? this.fileHash,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      extractedText: extractedText ?? this.extractedText,
      enabledForLlm: enabledForLlm ?? this.enabledForLlm,
      verifiedByUser: verifiedByUser ?? this.verifiedByUser,
      needsReview: needsReview ?? this.needsReview,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'session_id': sessionId,
    'file_name': fileName,
    'file_path': filePath,
    'file_extension': fileExtension,
    'file_type': fileType.dbValue,
    'file_hash': fileHash,
    'file_size_bytes': fileSizeBytes,
    'status': status.dbValue,
    'created_at': createdAt.toIso8601String(),
    'extracted_text': extractedText,
    'enabled_for_llm': enabledForLlm,
    'verified_by_user': verifiedByUser,
    'needs_review': needsReview,
    'error_message': errorMessage,
  };

  factory ArtifactRecord.fromJson(Map<String, dynamic> json) {
    return ArtifactRecord(
      id: json['id'] as String? ?? '',
      sessionId: json['session_id'] as String?,
      fileName: json['file_name'] as String? ?? 'artifact',
      filePath: json['file_path'] as String? ?? '',
      fileExtension: json['file_extension'] as String? ?? '',
      fileType: ArtifactFileType.fromDb(json['file_type'] as String?),
      fileHash: json['file_hash'] as String? ?? '',
      fileSizeBytes: (json['file_size_bytes'] as num?)?.toInt() ?? 0,
      status: ArtifactStatus.fromDb(json['status'] as String?),
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '') ??
          DateTime.now(),
      extractedText: json['extracted_text'] as String? ?? '',
      enabledForLlm: json['enabled_for_llm'] as bool? ?? true,
      verifiedByUser: json['verified_by_user'] as bool? ?? false,
      needsReview: json['needs_review'] as bool? ?? true,
      errorMessage: json['error_message'] as String?,
    );
  }

  String toJsonString() => jsonEncode(toJson());
}

abstract class ArtifactsRepository {
  Future<List<ArtifactRecord>> listForSession(String sessionId);
  Future<ArtifactRecord?> findByHash(String sessionId, String sha256);
  Future<void> upsert(ArtifactRecord record);
  Future<void> delete(String id);
  Future<List<String>> searchChunks(
    String sessionId,
    String query, {
    int limit = 6,
  });
}
