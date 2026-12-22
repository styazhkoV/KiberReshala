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

enum ArtifactVerificationStatus {
  needsReview,
  verifiedByUser,
  rejected;

  String get wireValue => name;

  static ArtifactVerificationStatus fromWire(String? value) {
    switch (value?.trim()) {
      case 'verifiedByUser':
      case 'verified_by_user':
      case 'VERIFIED_BY_USER':
        return ArtifactVerificationStatus.verifiedByUser;
      case 'rejected':
      case 'REJECTED':
        return ArtifactVerificationStatus.rejected;
      case 'needsReview':
      case 'needs_review':
      case 'NEEDS_REVIEW':
      default:
        return ArtifactVerificationStatus.needsReview;
    }
  }
}

enum ArtifactIndexStatus {
  pending,
  indexed,
  failed;

  String get wireValue => name;
  String get dbValue => name.toUpperCase();

  static ArtifactIndexStatus fromWire(String? value) {
    switch (value?.trim().toUpperCase()) {
      case 'INDEXED':
        return ArtifactIndexStatus.indexed;
      case 'FAILED':
        return ArtifactIndexStatus.failed;
      case 'PENDING':
      default:
        return ArtifactIndexStatus.pending;
    }
  }
}

enum ArtifactKind {
  document,
  code,
  config,
  schema,
  database,
  image,
  archive,
  other;

  String get wireValue => name;

  static ArtifactKind fromWire(String? value) {
    switch (value?.trim().toLowerCase()) {
      case 'document':
      case 'office_doc':
      case 'office doc':
      case 'pdf':
        return ArtifactKind.document;
      case 'code':
        return ArtifactKind.code;
      case 'config':
        return ArtifactKind.config;
      case 'schema':
        return ArtifactKind.schema;
      case 'database':
        return ArtifactKind.database;
      case 'image':
        return ArtifactKind.image;
      case 'archive':
        return ArtifactKind.archive;
      default:
        return ArtifactKind.other;
    }
  }

  static ArtifactKind fromExtension(String value) {
    final ext = value
        .trim()
        .toLowerCase()
        .split(RegExp(r'[?#]'))
        .first
        .replaceFirst(RegExp(r'^\.'), '');

    switch (ext) {
      case 'doc':
      case 'docx':
      case 'pdf':
      case 'rtf':
      case 'txt':
      case 'md':
      case 'markdown':
        return ArtifactKind.document;
      case 'json':
      case 'wsdl':
      case 'xml':
      case 'xsd':
        return ext == 'json' ? ArtifactKind.config : ArtifactKind.schema;
      case 'yaml':
      case 'yml':
      case 'toml':
      case 'ini':
      case 'env':
      case 'conf':
      case 'config':
        return ArtifactKind.config;
      case 'db':
      case 'sqlite':
      case 'sqlite3':
      case 'sql':
        return ArtifactKind.database;
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'bmp':
      case 'tiff':
      case 'webp':
        return ArtifactKind.image;
      case 'zip':
      case 'rar':
      case '7z':
      case 'tar':
      case 'gz':
        return ArtifactKind.archive;
      case 'dart':
      case 'rs':
      case 'py':
      case 'js':
      case 'ts':
      case 'jsx':
      case 'tsx':
      case 'java':
      case 'kt':
      case 'cs':
      case 'c':
      case 'cpp':
      case 'h':
      case 'hpp':
      case 'go':
      case 'php':
      case 'rb':
      case 'sh':
      case 'bash':
      case 'ps1':
        return ArtifactKind.code;
      default:
        return ArtifactKind.other;
    }
  }
}

@Deprecated('Use ArtifactIndexStatus')
enum ArtifactStatus {
  pending('PENDING'),
  indexed('INDEXED'),
  failed('FAILED');

  const ArtifactStatus(this.dbValue);
  final String dbValue;

  ArtifactIndexStatus get indexStatus {
    switch (this) {
      case ArtifactStatus.indexed:
        return ArtifactIndexStatus.indexed;
      case ArtifactStatus.failed:
        return ArtifactIndexStatus.failed;
      case ArtifactStatus.pending:
        return ArtifactIndexStatus.pending;
    }
  }

  static ArtifactStatus fromDb(String? value) {
    switch (ArtifactIndexStatus.fromWire(value)) {
      case ArtifactIndexStatus.indexed:
        return ArtifactStatus.indexed;
      case ArtifactIndexStatus.failed:
        return ArtifactStatus.failed;
      case ArtifactIndexStatus.pending:
        return ArtifactStatus.pending;
    }
  }
}

@Deprecated('Use ArtifactKind')
enum ArtifactFileType {
  code('CODE'),
  officeDoc('OFFICE_DOC'),
  excel('EXCEL'),
  pdf('PDF'),
  specification('SPECIFICATION');

  const ArtifactFileType(this.dbValue);
  final String dbValue;

  static ArtifactFileType fromExtension(String ext) {
    switch (ArtifactKind.fromExtension(ext)) {
      case ArtifactKind.code:
        return ArtifactFileType.code;
      case ArtifactKind.document:
        return ext.toLowerCase().replaceFirst('.', '') == 'pdf'
            ? ArtifactFileType.pdf
            : ArtifactFileType.officeDoc;
      case ArtifactKind.database:
      case ArtifactKind.schema:
        return ArtifactFileType.specification;
      default:
        return ArtifactFileType.specification;
    }
  }

  static ArtifactFileType fromDb(String? value) {
    return ArtifactFileType.values.firstWhere(
      (item) => item.dbValue == value?.toUpperCase(),
      orElse: () => ArtifactFileType.specification,
    );
  }
}

class ArtifactItem {
  ArtifactItem({
    required this.id,
    String? caseId,
    String? sessionId,
    String? title,
    String? fileName,
    String? relativePath,
    String? filePath,
    String? fileExtension,
    String? sha256,
    String? fileHash,
    ArtifactKind? kind,
    ArtifactFileType? fileType,
    ArtifactVerificationStatus? verificationStatus,
    bool? verifiedByUser,
    bool? needsReview,
    ArtifactIndexStatus? indexStatus,
    ArtifactStatus? status,
    required this.createdAt,
    DateTime? updatedAt,
    this.mimeType,
    int? sizeBytes,
    int? fileSizeBytes,
    String? extractedTextPreview,
    String? extractedText,
    this.userNote,
    this.sourceUrl,
    this.normCitation,
    this.effectiveDate,
    this.errorMessage,
    List<String>? tags,
    bool? enabledForLlm,
  }) : caseId = caseId ?? sessionId ?? '',
       title = title ?? fileName ?? 'artifact',
       relativePath = relativePath ?? filePath ?? '',
       fileExtension = fileExtension ?? '',
       sha256 = sha256 ?? fileHash ?? '',
       kind = kind ?? fileTypeToKind(fileType) ?? ArtifactKind.other,
       verificationStatus =
           verificationStatus ??
           (verifiedByUser == true
               ? ArtifactVerificationStatus.verifiedByUser
               : needsReview == false
               ? ArtifactVerificationStatus.rejected
               : ArtifactVerificationStatus.needsReview),
       indexStatus =
           indexStatus ?? status?.indexStatus ?? ArtifactIndexStatus.pending,
       updatedAt = updatedAt ?? createdAt,
       sizeBytes = sizeBytes ?? fileSizeBytes,
       extractedTextPreview = extractedTextPreview ?? extractedText,
       tags = tags == null
           ? const <String>[]
           : List<String>.unmodifiable(tags.whereType<String>()),
       enabledForLlm = enabledForLlm ?? true;

  final String id;
  final String caseId;
  final String title;
  final String relativePath;
  final String fileExtension;
  final String sha256;
  final ArtifactKind kind;
  final ArtifactVerificationStatus verificationStatus;
  final ArtifactIndexStatus indexStatus;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? mimeType;
  final int? sizeBytes;
  final String? extractedTextPreview;
  final String? userNote;
  final String? sourceUrl;
  final String? normCitation;
  final DateTime? effectiveDate;
  final String? errorMessage;
  final List<String> tags;
  final bool enabledForLlm;

  String get sessionId => caseId;
  String get fileName => title;
  String get filePath => relativePath;
  String get fileHash => sha256;
  int get fileSizeBytes => sizeBytes ?? 0;
  String get extractedText => extractedTextPreview ?? '';
  ArtifactStatus get status => switch (indexStatus) {
    ArtifactIndexStatus.indexed => ArtifactStatus.indexed,
    ArtifactIndexStatus.failed => ArtifactStatus.failed,
    ArtifactIndexStatus.pending => ArtifactStatus.pending,
  };
  ArtifactFileType get fileType => switch (kind) {
    ArtifactKind.code => ArtifactFileType.code,
    ArtifactKind.document => ArtifactFileType.officeDoc,
    ArtifactKind.database ||
    ArtifactKind.schema ||
    ArtifactKind.config ||
    ArtifactKind.image ||
    ArtifactKind.archive ||
    ArtifactKind.other => ArtifactFileType.specification,
  };
  bool get verifiedByUser =>
      verificationStatus == ArtifactVerificationStatus.verifiedByUser;
  bool get needsReview =>
      verificationStatus == ArtifactVerificationStatus.needsReview;

  ArtifactItem copyWith({
    String? id,
    String? caseId,
    String? sessionId,
    String? title,
    String? fileName,
    String? relativePath,
    String? filePath,
    String? fileExtension,
    String? sha256,
    String? fileHash,
    ArtifactKind? kind,
    ArtifactFileType? fileType,
    ArtifactVerificationStatus? verificationStatus,
    bool? verifiedByUser,
    bool? needsReview,
    ArtifactIndexStatus? indexStatus,
    ArtifactStatus? status,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? mimeType,
    int? sizeBytes,
    int? fileSizeBytes,
    String? extractedTextPreview,
    String? extractedText,
    String? userNote,
    String? sourceUrl,
    String? normCitation,
    DateTime? effectiveDate,
    String? errorMessage,
    List<String>? tags,
    bool? enabledForLlm,
    bool clearMimeType = false,
    bool clearUserNote = false,
    bool clearSourceUrl = false,
    bool clearNormCitation = false,
    bool clearEffectiveDate = false,
    bool clearErrorMessage = false,
  }) {
    final nextVerification =
        verificationStatus ??
        (verifiedByUser != null
            ? (verifiedByUser
                  ? ArtifactVerificationStatus.verifiedByUser
                  : needsReview == true
                  ? ArtifactVerificationStatus.needsReview
                  : ArtifactVerificationStatus.rejected)
            : needsReview != null
            ? (needsReview
                  ? ArtifactVerificationStatus.needsReview
                  : ArtifactVerificationStatus.rejected)
            : this.verificationStatus);

    return ArtifactItem(
      id: id ?? this.id,
      caseId: caseId ?? sessionId ?? this.caseId,
      title: title ?? fileName ?? this.title,
      relativePath: relativePath ?? filePath ?? this.relativePath,
      fileExtension: fileExtension ?? this.fileExtension,
      sha256: sha256 ?? fileHash ?? this.sha256,
      kind: kind ?? fileTypeToKind(fileType) ?? this.kind,
      verificationStatus: nextVerification,
      indexStatus: indexStatus ?? status?.indexStatus ?? this.indexStatus,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      mimeType: clearMimeType ? null : (mimeType ?? this.mimeType),
      sizeBytes: sizeBytes ?? fileSizeBytes ?? this.sizeBytes,
      extractedTextPreview:
          extractedTextPreview ?? extractedText ?? this.extractedTextPreview,
      userNote: clearUserNote ? null : (userNote ?? this.userNote),
      sourceUrl: clearSourceUrl ? null : (sourceUrl ?? this.sourceUrl),
      normCitation: clearNormCitation
          ? null
          : (normCitation ?? this.normCitation),
      effectiveDate: clearEffectiveDate
          ? null
          : (effectiveDate ?? this.effectiveDate),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      tags: tags ?? this.tags,
      enabledForLlm: enabledForLlm ?? this.enabledForLlm,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'case_id': caseId,
    'session_id': caseId,
    'title': title,
    'file_name': title,
    'relative_path': relativePath,
    'file_path': relativePath,
    'file_extension': fileExtension,
    'sha256': sha256,
    'file_hash': sha256,
    'kind': kind.wireValue,
    'file_type': fileType.dbValue,
    'verification_status': verificationStatus.wireValue,
    'verified_by_user': verifiedByUser,
    'needs_review': needsReview,
    'index_status': indexStatus.wireValue,
    'status': status.dbValue,
    'created_at': createdAt.toIso8601String(),
    'updated_at': updatedAt.toIso8601String(),
    'mime_type': mimeType,
    'size_bytes': sizeBytes,
    'file_size_bytes': sizeBytes ?? 0,
    'extracted_text_preview': extractedTextPreview,
    'extracted_text': extractedTextPreview ?? '',
    'user_note': userNote,
    'source_url': sourceUrl,
    'norm_citation': normCitation,
    'effective_date': effectiveDate?.toIso8601String(),
    'error_message': errorMessage,
    'tags': tags,
    'enabled_for_llm': enabledForLlm,
  };

  factory ArtifactItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'] is String ? json['id'] as String : '';
    final caseId = json['case_id'] is String
        ? json['case_id'] as String
        : json['session_id'] is String
        ? json['session_id'] as String
        : '';
    final title = json['title'] is String
        ? json['title'] as String
        : json['file_name'] is String
        ? json['file_name'] as String
        : 'artifact';
    final relativePath = json['relative_path'] is String
        ? json['relative_path'] as String
        : json['file_path'] is String
        ? json['file_path'] as String
        : '';
    final fileExtension = json['file_extension'] is String
        ? json['file_extension'] as String
        : '';
    final sha256 = json['sha256'] is String
        ? json['sha256'] as String
        : json['file_hash'] is String
        ? json['file_hash'] as String
        : '';
    final kind = json['kind'] is String
        ? ArtifactKind.fromWire(json['kind'] as String)
        : json['file_type'] is String
        ? fileTypeToKind(
                ArtifactFileType.fromDb(json['file_type'] as String),
              ) ??
              ArtifactKind.fromExtension(relativePath)
        : ArtifactKind.fromExtension(relativePath);
    final verificationStatus = json['verification_status'] is String
        ? ArtifactVerificationStatus.fromWire(
            json['verification_status'] as String,
          )
        : json['verified_by_user'] is bool && json['verified_by_user'] as bool
        ? ArtifactVerificationStatus.verifiedByUser
        : json['needs_review'] is bool && json['needs_review'] as bool
        ? ArtifactVerificationStatus.needsReview
        : ArtifactVerificationStatus.needsReview;
    final indexStatus = json['index_status'] is String
        ? ArtifactIndexStatus.fromWire(json['index_status'] as String)
        : json['status'] is String
        ? ArtifactIndexStatus.fromWire(json['status'] as String)
        : ArtifactIndexStatus.pending;
    final createdAt =
        DateTime.tryParse(
          json['created_at'] is String ? json['created_at'] as String : '',
        ) ??
        DateTime.now();
    final updatedAt =
        DateTime.tryParse(
          json['updated_at'] is String ? json['updated_at'] as String : '',
        ) ??
        createdAt;
    final tags = json['tags'] is List
        ? (json['tags'] as List).whereType<String>().toList()
        : const <String>[];

    return ArtifactItem(
      id: id,
      caseId: caseId,
      title: title,
      relativePath: relativePath,
      fileExtension: fileExtension,
      sha256: sha256,
      kind: kind,
      verificationStatus: verificationStatus,
      indexStatus: indexStatus,
      createdAt: createdAt,
      updatedAt: updatedAt,
      mimeType: json['mime_type'] is String
          ? json['mime_type'] as String
          : null,
      sizeBytes: json.containsKey('size_bytes')
          ? json['size_bytes'] is num
                ? (json['size_bytes'] as num).toInt()
                : null
          : json['file_size_bytes'] is num
          ? (json['file_size_bytes'] as num).toInt()
          : null,
      extractedTextPreview:
          json.containsKey('extracted_text_preview') &&
              json['extracted_text_preview'] is String
          ? json['extracted_text_preview'] as String
          : json['extracted_text'] is String &&
                (json['extracted_text'] as String).isNotEmpty
          ? json['extracted_text'] as String
          : null,
      userNote: json['user_note'] is String
          ? json['user_note'] as String
          : null,
      sourceUrl: json['source_url'] is String
          ? json['source_url'] as String
          : null,
      normCitation: json['norm_citation'] is String
          ? json['norm_citation'] as String
          : null,
      effectiveDate: DateTime.tryParse(
        json['effective_date'] is String
            ? json['effective_date'] as String
            : '',
      ),
      errorMessage: json['error_message'] is String
          ? json['error_message'] as String
          : null,
      tags: tags,
      enabledForLlm: json['enabled_for_llm'] is bool
          ? json['enabled_for_llm'] as bool
          : true,
    );
  }

  String toJsonString() => jsonEncode(toJson());

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! ArtifactItem) return false;

    return id == other.id &&
        caseId == other.caseId &&
        title == other.title &&
        relativePath == other.relativePath &&
        fileExtension == other.fileExtension &&
        sha256 == other.sha256 &&
        kind == other.kind &&
        verificationStatus == other.verificationStatus &&
        indexStatus == other.indexStatus &&
        createdAt == other.createdAt &&
        updatedAt == other.updatedAt &&
        mimeType == other.mimeType &&
        sizeBytes == other.sizeBytes &&
        extractedTextPreview == other.extractedTextPreview &&
        userNote == other.userNote &&
        sourceUrl == other.sourceUrl &&
        normCitation == other.normCitation &&
        effectiveDate == other.effectiveDate &&
        errorMessage == other.errorMessage &&
        enabledForLlm == other.enabledForLlm &&
        _listEquals(tags, other.tags);
  }

  @override
  int get hashCode => Object.hashAll(<Object?>[
    id,
    caseId,
    title,
    relativePath,
    fileExtension,
    sha256,
    kind,
    verificationStatus,
    indexStatus,
    createdAt,
    updatedAt,
    mimeType,
    sizeBytes,
    extractedTextPreview,
    userNote,
    sourceUrl,
    normCitation,
    effectiveDate,
    errorMessage,
    enabledForLlm,
    ...tags,
  ]);
}

typedef ArtifactRecord = ArtifactItem;

ArtifactKind? fileTypeToKind(ArtifactFileType? fileType) {
  if (fileType == null) return null;
  switch (fileType) {
    case ArtifactFileType.code:
      return ArtifactKind.code;
    case ArtifactFileType.officeDoc:
    case ArtifactFileType.pdf:
      return ArtifactKind.document;
    case ArtifactFileType.excel:
    case ArtifactFileType.specification:
      return ArtifactKind.other;
  }
}

bool _listEquals(List<String> left, List<String> right) {
  if (left.length != right.length) return false;
  for (var index = 0; index < left.length; index++) {
    if (left[index] != right[index]) return false;
  }
  return true;
}

class ArtifactChunk {
  ArtifactChunk({
    required this.chunkId,
    required this.artifactId,
    required this.chunkIndex,
    required this.content,
    required this.sha256,
    this.docId,
    this.articleRef,
    this.editionDate,
    this.isExpired = false,
  });

  final String chunkId;
  final String artifactId;
  final int chunkIndex;
  final String content;
  final String sha256;
  final String? docId;
  final String? articleRef;
  final DateTime? editionDate;
  final bool isExpired;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'chunk_id': chunkId,
    'artifact_id': artifactId,
    'chunk_index': chunkIndex,
    'content': content,
    'sha256': sha256,
    'doc_id': docId,
    'article_ref': articleRef,
    'edition_date': editionDate?.toIso8601String(),
    'is_expired': isExpired,
  };

  factory ArtifactChunk.fromJson(Map<String, dynamic> json) => ArtifactChunk(
    chunkId: json['chunk_id'] is String ? json['chunk_id'] as String : '',
    artifactId: json['artifact_id'] is String
        ? json['artifact_id'] as String
        : '',
    chunkIndex: json['chunk_index'] is num
        ? (json['chunk_index'] as num).toInt()
        : 0,
    content: json['content'] is String ? json['content'] as String : '',
    sha256: json['sha256'] is String ? json['sha256'] as String : '',
    docId: json['doc_id'] is String ? json['doc_id'] as String : null,
    articleRef: json['article_ref'] is String
        ? json['article_ref'] as String
        : null,
    editionDate: DateTime.tryParse(
      json['edition_date'] is String ? json['edition_date'] as String : '',
    ),
    isExpired: json['is_expired'] is bool ? json['is_expired'] as bool : false,
  );
}

class CitationRef {
  const CitationRef({
    required this.docId,
    required this.article,
    required this.paragraph,
    required this.editionDate,
    this.sourceUrl,
  });

  final String docId;
  final String article;
  final String paragraph;
  final DateTime? editionDate;
  final String? sourceUrl;

  bool get isValidForExport =>
      docId.trim().isNotEmpty &&
      article.trim().isNotEmpty &&
      paragraph.trim().isNotEmpty &&
      editionDate != null &&
      sourceUrl?.trim().isNotEmpty == true;

  String? validateForExport() {
    if (docId.trim().isEmpty) return 'docId обязателен';
    if (article.trim().isEmpty) return 'article обязателен';
    if (paragraph.trim().isEmpty) return 'paragraph обязателен';
    if (editionDate == null) return 'editionDate обязателен';
    if (sourceUrl?.trim().isNotEmpty != true) return 'sourceUrl обязателен';
    return null;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'doc_id': docId,
    'article': article,
    'paragraph': paragraph,
    'edition_date': editionDate?.toIso8601String(),
    'source_url': sourceUrl,
  };

  factory CitationRef.fromJson(Map<String, dynamic> json) => CitationRef(
    docId: json['doc_id'] is String ? json['doc_id'] as String : '',
    article: json['article'] is String ? json['article'] as String : '',
    paragraph: json['paragraph'] is String ? json['paragraph'] as String : '',
    editionDate: DateTime.tryParse(
      json['edition_date'] is String ? json['edition_date'] as String : '',
    ),
    sourceUrl: json['source_url'] is String
        ? json['source_url'] as String
        : null,
  );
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
