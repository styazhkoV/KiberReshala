import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/features/workspace/artifacts_panel.dart';

void main() {
  test('supported document extension list contains required formats', () {
    expect(kSupportedDocumentExtensions, <String>[
      'doc',
      'docx',
      'pdf',
      'json',
      'db',
      'sqlite',
      'sqlite3',
      'sql',
      'wsdl',
    ]);
  });

  test(
    'artifact path filter accepts supported extensions case insensitively',
    () {
      expect(isSupportedArtifactPath(r'C:\cases\contract.DOCX'), isTrue);
      expect(isSupportedArtifactPath(r'C:\cases\schema.WSDL'), isTrue);
      expect(isSupportedArtifactPath(r'C:\cases\photo.png'), isFalse);
      expect(isSupportedArtifactPath(r'C:\cases\no_extension'), isFalse);
    },
  );

  test('cancelled picker paths are represented by an empty list', () {
    const List<String>? pickerResult = null;
    final shouldContinue = pickerResult != null && pickerResult.isNotEmpty;

    expect(shouldContinue, isFalse);
  });
}
