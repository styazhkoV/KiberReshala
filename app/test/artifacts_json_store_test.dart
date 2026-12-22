import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/data/artifacts_json_store.dart';
import 'package:kiber_reshala/domain/artifact_models.dart';

void main() {
  test('upsert adds the first artifact to an empty store', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_artifact_store',
    );
    final storeFile = File(
      '${tempDirectory.path}${Platform.pathSeparator}artifacts.json',
    );
    final store = ArtifactsJsonStore(file: storeFile);
    final artifact = ArtifactItem(
      id: 'artifact-1',
      caseId: 'case-1',
      title: 'case.txt',
      relativePath: 'case.txt',
      sha256: 'hash-1',
      kind: ArtifactKind.document,
      verificationStatus: ArtifactVerificationStatus.needsReview,
      indexStatus: ArtifactIndexStatus.pending,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );

    await store.upsert(artifact);

    final stored = await store.listForSession('case-1');
    expect(stored, hasLength(1));
    expect(stored.single.id, 'artifact-1');

    await tempDirectory.delete(recursive: true);
  });

  test('upsert replaces an existing artifact by id', () async {
    final tempDirectory = await Directory.systemTemp.createTemp(
      'kiber_reshala_artifact_store',
    );
    final storeFile = File(
      '${tempDirectory.path}${Platform.pathSeparator}artifacts.json',
    );
    final store = ArtifactsJsonStore(file: storeFile);
    final original = ArtifactItem(
      id: 'artifact-1',
      caseId: 'case-1',
      title: 'case.txt',
      relativePath: 'case.txt',
      sha256: 'hash-1',
      kind: ArtifactKind.document,
      verificationStatus: ArtifactVerificationStatus.needsReview,
      indexStatus: ArtifactIndexStatus.pending,
      createdAt: DateTime.utc(2026, 1, 1),
      updatedAt: DateTime.utc(2026, 1, 1),
    );
    await store.upsert(original);

    await store.upsert(
      original.copyWith(
        verificationStatus: ArtifactVerificationStatus.verifiedByUser,
        indexStatus: ArtifactIndexStatus.indexed,
      ),
    );

    final stored = await store.listForSession('case-1');
    expect(stored, hasLength(1));
    expect(
      stored.single.verificationStatus,
      ArtifactVerificationStatus.verifiedByUser,
    );
    expect(stored.single.indexStatus, ArtifactIndexStatus.indexed);

    await tempDirectory.delete(recursive: true);
  });
}
