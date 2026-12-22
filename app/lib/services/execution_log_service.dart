import 'dart:async';
import 'dart:collection';

enum ExecutionLogLevel {
  info,
  warn,
  error;

  String get label => switch (this) {
    ExecutionLogLevel.info => 'INFO',
    ExecutionLogLevel.warn => 'WARN',
    ExecutionLogLevel.error => 'ERROR',
  };
}

enum ExecutionLogSource {
  llm,
  rag,
  telemetry,
  ui;

  String get label => switch (this) {
    ExecutionLogSource.llm => 'LLM',
    ExecutionLogSource.rag => 'RAG',
    ExecutionLogSource.telemetry => 'TEL',
    ExecutionLogSource.ui => 'UI',
  };
}

class ExecutionLogEntry {
  const ExecutionLogEntry({
    required this.timestamp,
    required this.level,
    required this.source,
    required this.message,
  });

  final DateTime timestamp;
  final ExecutionLogLevel level;
  final ExecutionLogSource source;
  final String message;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ExecutionLogEntry &&
          timestamp == other.timestamp &&
          level == other.level &&
          source == other.source &&
          message == other.message;

  @override
  int get hashCode => Object.hash(timestamp, level, source, message);
}

abstract class LogStreamSource {
  Stream<ExecutionLogEntry> get stream;

  Future<void> dispose();
}

class ExecutionLogService {
  ExecutionLogService({this.capacity = 200, Iterable<LogStreamSource>? sources})
    : assert(capacity > 0, 'capacity must be greater than zero') {
    for (final source in sources ?? const <LogStreamSource>[]) {
      _sourceSubscriptions.add(source.stream.listen(_appendEntry));
    }
  }

  final int capacity;
  final ListQueue<ExecutionLogEntry> _entries = ListQueue<ExecutionLogEntry>();
  final StreamController<List<ExecutionLogEntry>> _controller =
      StreamController<List<ExecutionLogEntry>>.broadcast();
  final List<StreamSubscription<ExecutionLogEntry>> _sourceSubscriptions =
      <StreamSubscription<ExecutionLogEntry>>[];

  Stream<List<ExecutionLogEntry>> get stream => _controller.stream;

  List<ExecutionLogEntry> get entries =>
      List<ExecutionLogEntry>.unmodifiable(_entries);

  List<ExecutionLogEntry> filter({
    ExecutionLogLevel? level,
    ExecutionLogSource? source,
  }) {
    return entries
        .where((entry) => level == null || entry.level == level)
        .where((entry) => source == null || entry.source == source)
        .toList(growable: false);
  }

  void add({
    required ExecutionLogLevel level,
    required ExecutionLogSource source,
    required String message,
    DateTime? timestamp,
  }) {
    _appendEntry(
      ExecutionLogEntry(
        timestamp: timestamp ?? DateTime.now(),
        level: level,
        source: source,
        message: message,
      ),
    );
  }

  void _appendEntry(ExecutionLogEntry entry) {
    _entries.addLast(entry);
    while (_entries.length > capacity) {
      _entries.removeFirst();
    }
    if (!_controller.isClosed) {
      _controller.add(entries);
    }
  }

  void info(ExecutionLogSource source, String message) {
    add(level: ExecutionLogLevel.info, source: source, message: message);
  }

  void warn(ExecutionLogSource source, String message) {
    add(level: ExecutionLogLevel.warn, source: source, message: message);
  }

  void error(ExecutionLogSource source, String message) {
    add(level: ExecutionLogLevel.error, source: source, message: message);
  }

  void clear() {
    _entries.clear();
    if (!_controller.isClosed) {
      _controller.add(entries);
    }
  }

  Future<void> dispose() async {
    for (final subscription in _sourceSubscriptions) {
      await subscription.cancel();
    }
    _sourceSubscriptions.clear();
    await _controller.close();
  }
}
