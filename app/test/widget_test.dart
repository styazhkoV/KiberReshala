import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/main.dart';
import 'package:kiber_reshala/domain/message_models.dart';
import 'package:kiber_reshala/domain/session_models.dart';
import 'package:kiber_reshala/services/windows_telemetry_service.dart';
import 'package:kiber_reshala/features/workspace/workspace_screen.dart';

void main() {
  testWidgets('KiberReshalaApp builds workspace', (WidgetTester tester) async {
    await tester.pumpWidget(
      KiberReshalaApp(
        telemetryService: WindowsTelemetryService(enabled: false),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 2)),
    );
    await tester.pump();

    expect(find.byType(WorkspaceScreen), findsOneWidget);
  });

  test('ChatMessage.fromJson ignores malformed field types', () {
    final message = ChatMessage.fromJson({
      'id': 42,
      'session_id': false,
      'sender': 7,
      'agent_role': [],
      'content': {},
      'status': 123,
      'model_name': [],
      'error_message': false,
      'prompt_tokens': 'not-a-number',
      'completion_tokens': null,
      'created_at': 123,
    });

    expect(message.id, '');
    expect(message.sessionId, '');
    expect(message.sender, 'assistant');
    expect(message.agentRole, 'BA');
    expect(message.content, '');
    expect(message.status, MessageStatus.completed);
    expect(message.modelName, isNull);
    expect(message.errorMessage, isNull);
    expect(message.promptTokens, 0);
    expect(message.completionTokens, 0);
  });

  test('ChatSession.fromJson ignores malformed field types', () {
    final session = ChatSession.fromJson({
      'id': 42,
      'title': false,
      'case_id': [],
      'stage': {},
      'active_agent_role': 7,
      'activeRoleCode': false,
      'share_memory': 'unknown',
      'updated_at': 123,
    });

    expect(session.id, 'sess-unknown');
    expect(session.title, 'Без названия');
    expect(session.caseId, 'CASE-DEFAULT');
    expect(session.stage, 'BUSINESS_REQUIREMENTS');
    expect(session.activeRoleCode, 'BA');
    expect(session.shareMemory, true);
  });
}
