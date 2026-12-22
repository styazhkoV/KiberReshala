import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/domain/artifact_models.dart';

void main() {
  ArtifactItem buildItem({
    ArtifactVerificationStatus verificationStatus =
        ArtifactVerificationStatus.needsReview,
    ArtifactIndexStatus indexStatus = ArtifactIndexStatus.pending,
  }) {
    return ArtifactItem(
      id: 'artifact-1',
      caseId: 'case-1',
      title: 'Contract.docx',
      relativePath: 'documents/Contract.docx',
      sha256: 'abc123',
      kind: ArtifactKind.document,
      verificationStatus: verificationStatus,
      indexStatus: indexStatus,
      createdAt: DateTime.utc(2026, 1, 2),
      updatedAt: DateTime.utc(2026, 1, 3),
      tags: const <String>['contract', 'priority'],
    );
  }

  test('ArtifactItem JSON round trip preserves model values', () {
    final item = buildItem(
      verificationStatus: ArtifactVerificationStatus.verifiedByUser,
      indexStatus: ArtifactIndexStatus.indexed,
    );

    final restored = ArtifactItem.fromJson(item.toJson());

    expect(restored, item);
    expect(restored.toJson(), item.toJson());
  });

  test('ArtifactItem JSON parsing uses safe fallbacks', () {
    final item = ArtifactItem.fromJson(<String, dynamic>{
      'id': 42,
      'case_id': [],
      'title': false,
      'relative_path': {},
      'sha256': 123,
      'kind': 'unknown-kind',
      'verification_status': 'unknown',
      'index_status': 'unknown',
      'created_at': 123,
      'updated_at': 'invalid',
      'tags': <dynamic>[1, 'valid'],
    });

    expect(item.id, '');
    expect(item.caseId, '');
    expect(item.title, 'artifact');
    expect(item.relativePath, '');
    expect(item.sha256, '');
    expect(item.kind, ArtifactKind.other);
    expect(item.verificationStatus, ArtifactVerificationStatus.needsReview);
    expect(item.indexStatus, ArtifactIndexStatus.pending);
    expect(item.tags, const <String>['valid']);
  });

  test('copyWith changes verification and index statuses', () {
    final original = buildItem();
    final verified = original.copyWith(
      verificationStatus: ArtifactVerificationStatus.verifiedByUser,
    );
    final failed = verified.copyWith(indexStatus: ArtifactIndexStatus.failed);

    expect(original.verificationStatus, ArtifactVerificationStatus.needsReview);
    expect(
      verified.verificationStatus,
      ArtifactVerificationStatus.verifiedByUser,
    );
    expect(verified.indexStatus, ArtifactIndexStatus.pending);
    expect(failed.indexStatus, ArtifactIndexStatus.failed);
  });

  test('legacy verified fields map to verification status', () {
    final item = ArtifactItem(
      id: 'artifact-2',
      sessionId: 'case-2',
      fileName: 'report.pdf',
      filePath: 'report.pdf',
      fileHash: 'def456',
      fileType: ArtifactFileType.pdf,
      status: ArtifactStatus.failed,
      createdAt: DateTime.utc(2026, 2, 1),
      updatedAt: DateTime.utc(2026, 2, 2),
      verifiedByUser: true,
      needsReview: false,
    );

    expect(item.caseId, 'case-2');
    expect(item.verificationStatus, ArtifactVerificationStatus.verifiedByUser);
    expect(item.indexStatus, ArtifactIndexStatus.failed);
  });

  test('ArtifactKind identifies required file extensions', () {
    expect(ArtifactKind.fromExtension('.doc'), ArtifactKind.document);
    expect(ArtifactKind.fromExtension('.docx'), ArtifactKind.document);
    expect(ArtifactKind.fromExtension('.pdf'), ArtifactKind.document);
    expect(ArtifactKind.fromExtension('.json'), ArtifactKind.config);
    expect(ArtifactKind.fromExtension('.db'), ArtifactKind.database);
    expect(ArtifactKind.fromExtension('.sqlite'), ArtifactKind.database);
    expect(ArtifactKind.fromExtension('.sqlite3'), ArtifactKind.database);
    expect(ArtifactKind.fromExtension('.sql'), ArtifactKind.database);
    expect(ArtifactKind.fromExtension('.wsdl'), ArtifactKind.schema);
    expect(ArtifactKind.fromExtension('.png'), ArtifactKind.image);
  });

  test('CitationRef validates required export fields', () {
    const incomplete = CitationRef(
      docId: '',
      article: '',
      paragraph: '',
      editionDate: null,
    );

    expect(incomplete.isValidForExport, isFalse);
    expect(incomplete.validateForExport(), isNotNull);

    final complete = CitationRef(
      docId: 'doc-1',
      article: 'Article 4',
      paragraph: '1',
      editionDate: DateTime.utc(2026, 1, 1),
      sourceUrl: 'https://example.test/document',
    );

    expect(complete.isValidForExport, isTrue);
    expect(complete.validateForExport(), isNull);
  });
}
