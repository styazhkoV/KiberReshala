import 'dart:async';
import 'dart:convert';
import 'dart:io';

class DiskTelemetry {
  const DiskTelemetry({
    required this.name,
    required this.drive,
    required this.type,
    required this.activityPercent,
  });

  final String name;
  final String drive;
  final String type;
  final double activityPercent;
}

class GpuTelemetry {
  const GpuTelemetry({
    required this.model,
    required this.loadPercent,
    required this.temperatureC,
  });

  final String model;
  final double loadPercent;
  final double temperatureC;
}

class TelemetrySnapshot {
  const TelemetrySnapshot({
    required this.cpuPercent,
    required this.cpuFrequencyGHz,
    required this.memoryUsedGb,
    required this.memoryTotalGb,
    required this.memoryPercent,
    required this.disks,
    required this.networkReceiveKbps,
    required this.networkSendKbps,
    required this.gpu,
  });

  final double cpuPercent;
  final double cpuFrequencyGHz;
  final double memoryUsedGb;
  final double memoryTotalGb;
  final double memoryPercent;
  final List<DiskTelemetry> disks;
  final double networkReceiveKbps;
  final double networkSendKbps;
  final GpuTelemetry gpu;

  static const unavailable = TelemetrySnapshot(
    cpuPercent: 0,
    cpuFrequencyGHz: 0,
    memoryUsedGb: 0,
    memoryTotalGb: 0,
    memoryPercent: 0,
    disks: [],
    networkReceiveKbps: 0,
    networkSendKbps: 0,
    gpu: GpuTelemetry(model: 'N/A', loadPercent: 0, temperatureC: 0),
  );
}

class WindowsTelemetryService {
  WindowsTelemetryService({
    this.pollInterval = const Duration(seconds: 2),
    this.enabled = true,
  });

  final Duration pollInterval;
  final bool enabled;
  final _controller = StreamController<TelemetrySnapshot>.broadcast();
  final _cpuHistory = <double>[];
  final _memoryHistory = <double>[];
  final _gpuHistory = <double>[];
  final Map<String, List<double>> _diskHistory = {};

  Timer? _timer;
  bool _paused = false;
  bool _refreshing = false;

  Stream<TelemetrySnapshot> get stream => _controller.stream;

  void start() {
    if (!enabled || !Platform.isWindows || _timer != null) return;
    unawaited(refresh());
    _timer = Timer.periodic(pollInterval, (_) => refresh());
  }

  void pause() {
    _paused = true;
  }

  void resume() {
    _paused = false;
    if (!_refreshing) unawaited(refresh());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  List<double> cpuHistory() => List.unmodifiable(_cpuHistory);
  List<double> memoryHistory() => List.unmodifiable(_memoryHistory);
  List<double> gpuHistory() => List.unmodifiable(_gpuHistory);
  List<double> diskHistory(String drive) =>
      List.unmodifiable(_diskHistory[drive] ?? const []);

  Future<void> refresh() async {
    if (!enabled || _paused || _refreshing || !Platform.isWindows) return;
    _refreshing = true;
    try {
      final snapshot = await _readSnapshot();
      _append(_cpuHistory, snapshot.cpuPercent);
      _append(_memoryHistory, snapshot.memoryPercent);
      _append(_gpuHistory, snapshot.gpu.loadPercent);
      for (final disk in snapshot.disks) {
        _append(
          _diskHistory.putIfAbsent(disk.drive, () => <double>[]),
          disk.activityPercent,
        );
      }
      if (!_controller.isClosed) _controller.add(snapshot);
    } catch (_) {
      if (!_controller.isClosed) {
        _controller.add(TelemetrySnapshot.unavailable);
      }
    } finally {
      _refreshing = false;
    }
  }

  void dispose() {
    stop();
    unawaited(_controller.close());
  }

  void _append(List<double> history, double value) {
    history.add(value);
    if (history.length > 60) history.removeAt(0);
  }

  Future<TelemetrySnapshot> _readSnapshot() async {
    const script = r'''
$ErrorActionPreference = 'SilentlyContinue'
function Num([object] $v) { if ($null -eq $v) { return 0 } return [double]$v }

$cpu = 0.0
try {
  $cpuSample = Get-Counter '\Processor(_Total)\% Processor Time' -MaxSamples 1
  $cpu = Num($cpuSample.CounterSamples[0].CookedValue)
} catch {}

$processor = Get-CimInstance Win32_Processor | Select-Object -First 1
$frequency = if ($processor) { [double]$processor.MaxClockSpeed / 1000.0 } else { 0.0 }

$computer = Get-CimInstance Win32_ComputerSystem
$os = Get-CimInstance Win32_OperatingSystem
$totalBytes = Num($computer.TotalPhysicalMemory)
$freeBytes = Num($os.FreePhysicalMemory) * 1024
$usedBytes = [math]::Max([double]$totalBytes - [double]$freeBytes, 0)
$memoryPercent = if ($totalBytes -gt 0) { $usedBytes * 100.0 / $totalBytes } else { 0.0 }

$diskSamples = @{}
try {
  $diskCounters = Get-Counter '\LogicalDisk(*)\% Disk Time' -MaxSamples 1
  foreach ($sample in $diskCounters.CounterSamples) {
    $instance = $sample.InstanceName
    if ($instance -match '^([A-Z]):') { $diskSamples[$Matches[1]] = Num($sample.CookedValue) }
  }
} catch {}

$diskList = @()
try {
  $drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"
  foreach ($drive in $drives) {
    $letter = [string]$drive.DeviceID
    $activity = if ($diskSamples.ContainsKey($letter.Substring(0,1).ToUpper())) {
      $diskSamples[$letter.Substring(0,1).ToUpper()]
    } else { 0.0 }
    $diskType = 'SSD'
    try {
      $physical = Get-CimInstance Win32_DiskDrive | Where-Object {
        $_.Index -ge 0 -and $_.Model
      } | Select-Object -First 1
      if ($physical.MediaType -match 'NVMe') { $diskType = 'NVMe' }
      elseif ($physical.MediaType -match 'HDD|Removable') { $diskType = 'HDD' }
      elseif ([string]$physical.InterfaceType -match 'NVMe') { $diskType = 'NVMe' }
    } catch {}
    $diskList += [ordered]@{
      name = [string]$drive.VolumeName
      drive = $letter
      type = $diskType
      activityPercent = $activity
    }
  }
} catch {}

$receiveBytes = 0.0
$sendBytes = 0.0
try {
  $netCounters = Get-Counter '\Network Interface(*)\Bytes Received/sec','\Network Interface(*)\Bytes Sent/sec' -MaxSamples 1
  foreach ($sample in $netCounters.CounterSamples) {
    if ($sample.Path -match 'Bytes Received') { $receiveBytes += Num($sample.CookedValue) }
    if ($sample.Path -match 'Bytes Sent') { $sendBytes += Num($sample.CookedValue) }
  }
} catch {}

$gpuModel = 'N/A'
$gpuLoad = 0.0
$gpuTemp = 0.0
try {
  $gpuText = & nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>$null
  if ($LASTEXITCODE -eq 0 -and $gpuText) {
    $gpuParts = ($gpuText | Select-Object -First 1).Split(',')
    $gpuModel = $gpuParts[0].Trim()
    if ($gpuParts.Count -gt 1) { $gpuLoad = Num($gpuParts[1].Trim()) }
    if ($gpuParts.Count -gt 2) { $gpuTemp = Num($gpuParts[2].Trim()) }
  }
} catch {}

[ordered]@{
  cpuPercent = $cpu
  cpuFrequencyGHz = $frequency
  memoryUsedGb = $usedBytes / 1073741824.0
  memoryTotalGb = $totalBytes / 1073741824.0
  memoryPercent = $memoryPercent
  disks = $diskList
  networkReceiveKbps = $receiveBytes * 8.0 / 1000.0
  networkSendKbps = $sendBytes * 8.0 / 1000.0
  gpuModel = $gpuModel
  gpuLoadPercent = $gpuLoad
  gpuTemperatureC = $gpuTemp
} | ConvertTo-Json -Compress -Depth 4
''';

    final result = await Process.run(
      'powershell.exe',
      ['-NoProfile', '-NonInteractive', '-Command', script],
      runInShell: false,
    ).timeout(const Duration(seconds: 5), onTimeout: () {
      throw TimeoutException('Windows telemetry timed out');
    });

    if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty) {
      throw const FormatException('Windows telemetry unavailable');
    }

    final json =
        jsonDecode(result.stdout.toString()) as Map<String, dynamic>;
    final diskJson = json['disks'];
    final disks = diskJson is List
        ? diskJson.map((item) {
            final disk = item as Map<String, dynamic>;
            return DiskTelemetry(
              name: disk['name']?.toString() ?? '',
              drive: disk['drive']?.toString() ?? '',
              type: disk['type']?.toString() ?? 'N/A',
              activityPercent: _number(disk['activityPercent']),
            );
          }).toList()
        : <DiskTelemetry>[];

    return TelemetrySnapshot(
      cpuPercent: _number(json['cpuPercent']),
      cpuFrequencyGHz: _number(json['cpuFrequencyGHz']),
      memoryUsedGb: _number(json['memoryUsedGb']),
      memoryTotalGb: _number(json['memoryTotalGb']),
      memoryPercent: _number(json['memoryPercent']),
      disks: disks,
      networkReceiveKbps: _number(json['networkReceiveKbps']),
      networkSendKbps: _number(json['networkSendKbps']),
      gpu: GpuTelemetry(
        model: json['gpuModel']?.toString() ?? 'N/A',
        loadPercent: _number(json['gpuLoadPercent']),
        temperatureC: _number(json['gpuTemperatureC']),
      ),
    );
  }

  double _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;
}
