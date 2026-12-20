import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/main.dart';

void main() {
  testWidgets('KiberReshalaApp builds workspace', (WidgetTester tester) async {
    await tester.pumpWidget(const KiberReshalaApp());
    await tester.pump();

    expect(find.text('KiberРешала'), findsOneWidget);
  });
}
