import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kiber_reshala/features/workspace/telemetry_panel.dart';
import 'package:kiber_reshala/services/execution_log_service.dart';
import 'package:kiber_reshala/services/windows_telemetry_service.dart';

void main() {
  test('execution log ring buffer keeps only the latest entries', () {
    final logService = ExecutionLogService(capacity: 3);

    for (var index = 1; index <= 5; index++) {
      logService.info(ExecutionLogSource.ui, 'entry-$index');
    }

    expect(logService.entries, hasLength(3));
    expect(logService.entries.map((entry) => entry.message), <String>[
      'entry-3',
      'entry-4',
      'entry-5',
    ]);
  });

  test('execution log stream emits entries and clear', () async {
    final logService = ExecutionLogService();
    final emitted = <List<ExecutionLogEntry>>[];
    final subscription = logService.stream.listen(emitted.add);

    logService.warn(ExecutionLogSource.rag, 'RAG warning');
    logService.clear();
    await Future<void>.delayed(Duration.zero);

    expect(emitted, isNotEmpty);
    expect(emitted.last, isEmpty);
    expect(logService.entries, isEmpty);

    await subscription.cancel();
  });

  test('execution log filtering combines level and source', () {
    final logService = ExecutionLogService();
    logService.info(ExecutionLogSource.llm, 'LLM info');
    logService.error(ExecutionLogSource.llm, 'LLM error');
    logService.error(ExecutionLogSource.rag, 'RAG error');

    final filtered = logService.filter(
      level: ExecutionLogLevel.error,
      source: ExecutionLogSource.llm,
    );

    expect(filtered, hasLength(1));
    expect(filtered.single.message, 'LLM error');
  });

  test('log stream source contract emits backend events', () async {
    final source = _TestLogSource();
    final logService = ExecutionLogService(sources: <LogStreamSource>[source]);

    source.emit(
      ExecutionLogEntry(
        timestamp: DateTime.utc(2026, 1, 1),
        level: ExecutionLogLevel.error,
        source: ExecutionLogSource.llm,
        message: 'backend failure',
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(logService.entries.single.message, 'backend failure');
    await logService.dispose();
  });

  testWidgets('telemetry panel renders execution log window', (
    WidgetTester tester,
  ) async {
    final logService = ExecutionLogService();
    logService.error(ExecutionLogSource.telemetry, 'poll failed');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 400,
            height: 700,
            child: TelemetryPanel(
              caseId: 'CASE-1',
              stage: 'BUSINESS_REQUIREMENTS',
              shareMemory: true,
              llmHealthy: false,
              service: WindowsTelemetryService(enabled: false),
              logService: logService,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Журнал исполнения'), findsOneWidget);
    expect(find.textContaining('poll failed'), findsOneWidget);
  });
}

class _TestLogSource implements LogStreamSource {
  final StreamController<ExecutionLogEntry> _controller =
      StreamController<ExecutionLogEntry>.broadcast();

  @override
  Stream<ExecutionLogEntry> get stream => _controller.stream;

  void emit(ExecutionLogEntry entry) {
    _controller.add(entry);
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}
