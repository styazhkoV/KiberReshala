import 'package:material_ui/material_ui.dart';

import '../../services/windows_telemetry_service.dart';

class TelemetryPanel extends StatefulWidget {
  TelemetryPanel({
    super.key,
    required this.caseId,
    required this.stage,
    required this.shareMemory,
    required this.llmHealthy,
    WindowsTelemetryService? service,
  }) : service = service ?? WindowsTelemetryService();

  final String caseId;
  final String stage;
  final bool shareMemory;
  final bool llmHealthy;
  final WindowsTelemetryService service;

  @override
  State<TelemetryPanel> createState() => _TelemetryPanelState();
}

class _TelemetryPanelState extends State<TelemetryPanel> {
  Map<String, dynamic>? _snap;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    if (_loading) return;
    setState(() => _loading = true);
    try {
      final dynamic service = widget.service;
      dynamic result;

      try {
        result = await service.collect();
      } on NoSuchMethodError {
        try {
          result = await service.collectTelemetry();
        } on NoSuchMethodError {
          try {
            result = await service.getSnapshot();
          } on NoSuchMethodError {
            result = await service.snapshot();
          }
        }
      }

      final data = Map<String, dynamic>.from(result as Map);
      if (!mounted) return;
      setState(() => _snap = data);
    } catch (_) {
      // Не роняем панель при недоступности счётчиков Windows
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cpu = _snap?['cpu_percent']?.toString() ?? '—';
    final ram = _snap?['ram_summary']?.toString() ?? '—';
    final diskC = _snap?['disk_c']?.toString() ?? '—';
    final diskD = _snap?['disk_d']?.toString() ?? '—';
    final net = _snap?['ethernet']?.toString() ?? '—';
    final gpu = _snap?['gpu_summary']?.toString() ?? '—';

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Производительность',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
            IconButton(
              tooltip: 'Обновить',
              onPressed: _loading ? null : _refresh,
              icon: const Icon(Icons.refresh, size: 18),
            ),
          ],
        ),
        const SizedBox(height: 6),
        _MetricCard(title: 'ЦП', value: '$cpu%'),
        _MetricCard(title: 'Память', value: ram),
        _MetricCard(title: 'Диск 0 (C:)', value: diskC),
        _MetricCard(title: 'Диск 1 (D:)', value: diskD),
        _MetricCard(title: 'Ethernet', value: net),
        _MetricCard(title: 'Графический процессор', value: gpu),
        const Divider(height: 20),
        Text('Дело: ${widget.caseId}'),
        Text('Стадия: ${widget.stage}'),
        Text('Общая память: ${widget.shareMemory ? 'ВКЛ' : 'ВЫКЛ'}'),
        Text('LLM: ${widget.llmHealthy ? '127.0.0.1:11434 OK' : 'offline'}'),
      ],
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
          Expanded(child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 8),
          Text(value, style: const TextStyle(color: Color(0xFF8FB38A))),
        ],
      ),
    );
  }
}