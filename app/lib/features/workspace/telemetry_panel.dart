import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../services/execution_log_service.dart';
import '../../services/windows_telemetry_service.dart';

class TelemetryPanel extends StatefulWidget {
  TelemetryPanel({
    super.key,
    required this.caseId,
    required this.stage,
    required this.shareMemory,
    required this.llmHealthy,
    WindowsTelemetryService? service,
    ExecutionLogService? logService,
  }) : service = service ?? WindowsTelemetryService(),
       logService = logService ?? ExecutionLogService();

  final String caseId;
  final String stage;
  final bool shareMemory;
  final bool llmHealthy;
  final WindowsTelemetryService service;
  final ExecutionLogService logService;

  @override
  State<TelemetryPanel> createState() => _TelemetryPanelState();
}

class _TelemetryPanelState extends State<TelemetryPanel> {
  TelemetrySnapshot? _snap;
  bool _loading = false;
  StreamSubscription<TelemetrySnapshot>? _subscription;
  StreamSubscription<List<ExecutionLogEntry>>? _logSubscription;
  List<ExecutionLogEntry> _logs = const <ExecutionLogEntry>[];
  final ScrollController _logScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _snap = widget.service.currentSnapshot;
    _logs = widget.logService.entries;
    _logSubscription = widget.logService.stream.listen((entries) {
      if (!mounted) return;
      setState(() => _logs = entries);
      _scrollLogsToEnd();
    });
    if (_logs.isEmpty) {
      widget.logService.info(
        ExecutionLogSource.telemetry,
        'Служба телеметрии готова',
      );
    }
    _subscription = widget.service.stream.listen((snapshot) {
      if (!mounted) return;
      setState(() {
        _snap = snapshot;
        _loading = false;
      });
      if (snapshot.isStale) {
        widget.logService.warn(
          ExecutionLogSource.telemetry,
          snapshot.lastError ?? 'Используется кэшированный снимок',
        );
      }
    });
    _refresh();
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _logSubscription?.cancel();
    _logScrollController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    widget.logService.info(
      ExecutionLogSource.telemetry,
      'Запущен ручной опрос счётчиков',
    );
    await widget.service.refresh();
    if (!mounted) return;
    setState(() {
      _snap = widget.service.currentSnapshot;
      _loading = false;
    });
  }

  void _scrollLogsToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_logScrollController.hasClients) return;
      _logScrollController.jumpTo(
        _logScrollController.position.maxScrollExtent,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap;
    final cpu = snap == null ? '—' : snap.cpuPercent.toStringAsFixed(1);
    final ram = snap == null
        ? '—'
        : '${snap.memoryUsedGb.toStringAsFixed(1)} / ${snap.memoryTotalGb.toStringAsFixed(1)} ГБ';
    final diskC = snap == null ? '—' : _diskValue(snap, 'C');
    final diskD = snap == null ? '—' : _diskValue(snap, 'D');
    final net = snap == null
        ? '—'
        : '${snap.networkReceiveKbps.toStringAsFixed(0)} / ${snap.networkSendKbps.toStringAsFixed(0)} Кбит/с';
    final gpuModel = snap?.gpu.model ?? '—';
    final gpuMetrics = snap == null ? '—' : _gpuMetricsText(snap.gpu);
    final gpuSource = snap?.gpu.source;
    final isStale = snap?.isStale ?? true;
    final statusText = _statusText(snap);
    final statusTooltip =
        snap?.lastError ??
        (snap?.lastUpdatedAt == null
            ? 'Ожидание первого успешного снимка'
            : 'Данные актуальны');

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Производительность',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Tooltip(
                message: statusTooltip,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isStale
                        ? const Color(0x33F0A36B)
                        : const Color(0x338FB38A),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isStale
                          ? const Color(0x80F0A36B)
                          : const Color(0x808FB38A),
                    ),
                  ),
                  child: Text(statusText, style: const TextStyle(fontSize: 11)),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Обновить',
                onPressed: _loading ? null : _refresh,
                icon: const Icon(Icons.refresh, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _MetricCard(title: 'ЦП', value: '$cpu%'),
                _MetricCard(title: 'Память', value: ram),
                _MetricCard(title: 'Диск 0 (C:)', value: diskC),
                _MetricCard(title: 'Диск 1 (D:)', value: diskD),
                _MetricCard(title: 'Ethernet', value: net),
                _GpuMetricCard(
                  model: gpuModel,
                  metricsText: gpuMetrics,
                  source: gpuSource,
                ),
                const Divider(height: 20),
                Text('Дело: ${widget.caseId}'),
                Text('Стадия: ${widget.stage}'),
                Text('Общая память: ${widget.shareMemory ? 'ВКЛ' : 'ВЫКЛ'}'),
                Text(
                  'LLM: ${widget.llmHealthy ? '127.0.0.1:11434 OK' : 'offline'}',
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 260,
                  child: _ExecutionLogWindow(
                    entries: _logs,
                    scrollController: _logScrollController,
                    onClear: () => widget.logService.clear(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _gpuMetricsText(GpuTelemetry gpu) {
    final loadText = gpu.loadPercent != null
        ? '${gpu.loadPercent!.toStringAsFixed(1)}%'
        : 'N/A';
    final tempText = gpu.temperatureC != null
        ? '${gpu.temperatureC!.toStringAsFixed(0)}°C'
        : 'N/A';
    return '$loadText · $tempText';
  }

  String _statusText(TelemetrySnapshot? snap) {
    final updatedAt = snap?.lastUpdatedAt;
    if (updatedAt == null) {
      return snap?.isStale == true ? 'ожидание' : 'обновление';
    }
    final elapsed = DateTime.now().difference(updatedAt);
    final seconds = elapsed.inSeconds.clamp(0, 9999);
    return '${snap?.isStale == true ? 'кэш · ' : ''}обновлено ${seconds}s назад';
  }

  String _diskValue(TelemetrySnapshot snap, String driveLetter) {
    for (final disk in snap.disks) {
      if (disk.drive.toUpperCase().startsWith(driveLetter)) {
        return '${disk.activityPercent.toStringAsFixed(1)}%';
      }
    }
    return '—';
  }
}

class _GpuMetricCard extends StatelessWidget {
  const _GpuMetricCard({
    required this.model,
    required this.metricsText,
    this.source,
  });

  final String model;
  final String metricsText;
  final String? source;

  @override
  Widget build(BuildContext context) {
    final tooltip = source == null || source!.isEmpty || source == 'unavailable'
        ? model
        : '$model · $source';

    return Tooltip(
      message: tooltip,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF16211B),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0xFF28382F)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Графический процессор',
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  metricsText,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: const TextStyle(
                    color: Color(0xFF8FB38A),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              model,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12,
                color: Color(0xFF9FB0A5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExecutionLogWindow extends StatefulWidget {
  const _ExecutionLogWindow({
    required this.entries,
    required this.scrollController,
    required this.onClear,
  });

  final List<ExecutionLogEntry> entries;
  final ScrollController scrollController;
  final VoidCallback onClear;

  @override
  State<_ExecutionLogWindow> createState() => _ExecutionLogWindowState();
}

class _ExecutionLogWindowState extends State<_ExecutionLogWindow> {
  ExecutionLogLevel? _level;
  ExecutionLogSource? _source;

  @override
  Widget build(BuildContext context) {
    final visibleEntries = widget.entries
        .where((entry) => _level == null || entry.level == _level)
        .where((entry) => _source == null || entry.source == _source)
        .toList(growable: false);
    final latestError = visibleEntries.lastWhere(
      (entry) => entry.level == ExecutionLogLevel.error,
      orElse: () => ExecutionLogEntry(
        timestamp: DateTime(0),
        level: ExecutionLogLevel.info,
        source: ExecutionLogSource.ui,
        message: '',
      ),
    );
    final visibleText = visibleEntries.map(_formatEntry).join('\n');

    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0D1310),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF28382F)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 4, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'Журнал исполнения',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
                if (latestError.message.isNotEmpty)
                  IconButton(
                    tooltip: 'Копировать последнюю ошибку',
                    onPressed: () => Clipboard.setData(
                      ClipboardData(text: latestError.message),
                    ),
                    icon: const Icon(Icons.copy_all, size: 16),
                  ),
                IconButton(
                  tooltip: 'Копировать видимый журнал',
                  onPressed: visibleText.isEmpty
                      ? null
                      : () =>
                            Clipboard.setData(ClipboardData(text: visibleText)),
                  icon: const Icon(Icons.content_copy, size: 16),
                ),
                IconButton(
                  tooltip: 'Очистить журнал',
                  onPressed: widget.entries.isEmpty ? null : widget.onClear,
                  icon: const Icon(Icons.delete_outline, size: 16),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                _FilterChip<ExecutionLogLevel?>(
                  label: 'ALL',
                  value: null,
                  groupValue: _level,
                  onSelected: (value) => setState(() => _level = value),
                  labels: const <ExecutionLogLevel?, String>{null: 'ALL'},
                ),
                for (final level in ExecutionLogLevel.values)
                  _FilterChip<ExecutionLogLevel?>(
                    label: level.label,
                    value: level,
                    groupValue: _level,
                    onSelected: (value) => setState(() => _level = value),
                  ),
                const SizedBox(width: 2),
                _FilterChip<ExecutionLogSource?>(
                  label: 'ALL',
                  value: null,
                  groupValue: _source,
                  onSelected: (value) => setState(() => _source = value),
                  labels: const <ExecutionLogSource?, String>{null: 'ALL'},
                ),
                for (final source in ExecutionLogSource.values)
                  _FilterChip<ExecutionLogSource?>(
                    label: source.label,
                    value: source,
                    groupValue: _source,
                    onSelected: (value) => setState(() => _source = value),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: visibleEntries.isEmpty
                ? const Center(
                    child: Text(
                      'Записей не найдено',
                      style: TextStyle(color: Color(0xFF9FB0A5), fontSize: 12),
                    ),
                  )
                : ListView.builder(
                    controller: widget.scrollController,
                    padding: const EdgeInsets.all(8),
                    itemCount: visibleEntries.length,
                    itemBuilder: (context, index) {
                      final entry = visibleEntries[index];
                      final color = switch (entry.level) {
                        ExecutionLogLevel.info => const Color(0xFF9FB0A5),
                        ExecutionLogLevel.warn => const Color(0xFFF0A36B),
                        ExecutionLogLevel.error => const Color(0xFFFF6B6B),
                      };
                      final time =
                          '${entry.timestamp.hour.toString().padLeft(2, '0')}:'
                          '${entry.timestamp.minute.toString().padLeft(2, '0')}:'
                          '${entry.timestamp.second.toString().padLeft(2, '0')}';
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: SelectableText(
                          '$time ${entry.level.label} ${entry.source.label} ${entry.message}',
                          style: TextStyle(
                            color: color,
                            fontFamily: 'monospace',
                            fontSize: 11,
                            height: 1.25,
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _formatEntry(ExecutionLogEntry entry) {
    final time =
        '${entry.timestamp.hour.toString().padLeft(2, '0')}:'
        '${entry.timestamp.minute.toString().padLeft(2, '0')}:'
        '${entry.timestamp.second.toString().padLeft(2, '0')}';
    return '$time ${entry.level.label} ${entry.source.label} ${entry.message}';
  }
}

class _FilterChip<T> extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.value,
    required this.groupValue,
    required this.onSelected,
    this.labels,
  });

  final String label;
  final T value;
  final T groupValue;
  final ValueChanged<T> onSelected;
  final Map<T, String>? labels;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(
        labels?[value] ?? label,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 10),
      ),
      selected: value == groupValue,
      onSelected: (_) => onSelected(value),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
    );
  }
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF16211B),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF28382F)),
      ),
      child: Row(
        children: [
          Flexible(
            flex: 0,
            child: Text(
              title,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Color(0xFF8FB38A)),
            ),
          ),
        ],
      ),
    );
  }
}