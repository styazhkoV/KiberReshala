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
    this.source = 'unavailable',
  });

  final String model;
  final double? loadPercent;
  final double? temperatureC;
  final String source;

  bool get hasLoad => loadPercent != null;
  bool get hasTemperature => temperatureC != null;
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
    this.isStale = false,
    this.lastError,
    this.lastUpdatedAt,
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
  final bool isStale;
  final String? lastError;
  final DateTime? lastUpdatedAt;

  static const unavailable = TelemetrySnapshot(
    cpuPercent: 0,
    cpuFrequencyGHz: 0,
    memoryUsedGb: 0,
    memoryTotalGb: 0,
    memoryPercent: 0,
    disks: [],
    networkReceiveKbps: 0,
    networkSendKbps: 0,
    gpu: GpuTelemetry(
      model: 'N/A',
      loadPercent: null,
      temperatureC: null,
      source: 'unavailable',
    ),
  );

  TelemetrySnapshot copyWithStatus({
    required bool isStale,
    required String? lastError,
    required DateTime? lastUpdatedAt,
  }) {
    return TelemetrySnapshot(
      cpuPercent: cpuPercent,
      cpuFrequencyGHz: cpuFrequencyGHz,
      memoryUsedGb: memoryUsedGb,
      memoryTotalGb: memoryTotalGb,
      memoryPercent: memoryPercent,
      disks: disks,
      networkReceiveKbps: networkReceiveKbps,
      networkSendKbps: networkSendKbps,
      gpu: gpu,
      isStale: isStale,
      lastError: lastError,
      lastUpdatedAt: lastUpdatedAt,
    );
  }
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
  TelemetrySnapshot? _lastValidSnapshot;
  DateTime? _lastUpdatedAt;
  String? _lastError;

  Stream<TelemetrySnapshot> get stream => _controller.stream;

  TelemetrySnapshot get currentSnapshot =>
      _lastValidSnapshot?.copyWithStatus(
        isStale: _lastValidSnapshot != null && _lastError != null,
        lastError: _lastError,
        lastUpdatedAt: _lastUpdatedAt,
      ) ??
      TelemetrySnapshot.unavailable.copyWithStatus(
        isStale: true,
        lastError: _lastError ?? 'Ожидание первого успешного снимка',
        lastUpdatedAt: null,
      );

  DateTime? get lastUpdatedAt => _lastUpdatedAt;
  String? get lastError => _lastError;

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
      _lastValidSnapshot = snapshot;
      _lastUpdatedAt = DateTime.now();
      _lastError = null;
      final snapshotWithStatus = snapshot.copyWithStatus(
        isStale: false,
        lastError: null,
        lastUpdatedAt: _lastUpdatedAt,
      );
      _append(_cpuHistory, snapshotWithStatus.cpuPercent);
      _append(_memoryHistory, snapshotWithStatus.memoryPercent);
      if (snapshotWithStatus.gpu.loadPercent != null) {
        _append(_gpuHistory, snapshotWithStatus.gpu.loadPercent!);
      }
      for (final disk in snapshotWithStatus.disks) {
        _append(
          _diskHistory.putIfAbsent(disk.drive, () => <double>[]),
          disk.activityPercent,
        );
      }
      if (!_controller.isClosed) _controller.add(snapshotWithStatus);
    } catch (error) {
      _lastError = error is TimeoutException
          ? 'Таймаут опроса Windows'
          : error.toString();
      if (!_controller.isClosed) {
        final fallback =
            _lastValidSnapshot?.copyWithStatus(
              isStale: true,
              lastError: _lastError,
              lastUpdatedAt: _lastUpdatedAt,
            ) ??
            TelemetrySnapshot.unavailable.copyWithStatus(
              isStale: true,
              lastError: _lastError,
              lastUpdatedAt: null,
            );
        _controller.add(fallback);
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
function Num([object] $v) { if ($null -eq $v) { return 0.0 } return [double]$v }
function TryNum([string] $raw) {
  if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
  $norm = $raw.Trim().Replace(',', '.')
  $parsed = 0.0
  if ([double]::TryParse($norm, [System.Globalization.NumberStyles]::Any, [System.Globalization.CultureInfo]::InvariantCulture, [ref]$parsed)) {
    return $parsed
  }
  return $null
}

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

$physicalDisks = @()
try { $physicalDisks = @(Get-CimInstance Win32_DiskDrive) } catch {}
$defaultDiskType = 'SSD'
if ($physicalDisks.Count -gt 0) {
  $firstDisk = $physicalDisks[0]
  if ($firstDisk.MediaType -match 'NVMe' -or [string]$firstDisk.InterfaceType -match 'NVMe') { $defaultDiskType = 'NVMe' }
  elseif ($firstDisk.MediaType -match 'HDD|Removable') { $defaultDiskType = 'HDD' }
}

$diskList = @()
try {
  $drives = Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3"
  foreach ($drive in $drives) {
    $letter = [string]$drive.DeviceID
    $key = $letter.Substring(0, 1).ToUpper()
    $activity = if ($diskSamples.ContainsKey($key)) { $diskSamples[$key] } else { 0.0 }
    $diskList += [ordered]@{
      name = [string]$drive.VolumeName
      drive = $letter
      type = $defaultDiskType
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
$gpuLoad = $null
$gpuTemp = $null
$gpuSource = 'unavailable'

try {
  $gpuText = & nvidia-smi --query-gpu=name,utilization.gpu,temperature.gpu --format=csv,noheader,nounits 2>$null
  if ($LASTEXITCODE -eq 0 -and $gpuText) {
    $firstGpuLine = ($gpuText | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
    if ($firstGpuLine) {
      $gpuParts = $firstGpuLine.Split(',')
      $gpuModel = $gpuParts[0].Trim()
      if ($gpuParts.Count -gt 1) { $gpuLoad = TryNum($gpuParts[1]) }
      if ($gpuParts.Count -gt 2) { $gpuTemp = TryNum($gpuParts[2]) }
      if ($gpuModel -ne '' -or $null -ne $gpuLoad -or $null -ne $gpuTemp) {
        $gpuSource = 'nvidia-smi'
      }
    }
  }
} catch {}

if ($null -eq $gpuLoad) {
  try {
    $gpuEngine = Get-Counter '\GPU Engine(*engtype_3D)\Utilization Percentage' -MaxSamples 1
    if ($gpuEngine -and $gpuEngine.CounterSamples) {
      $sumUtil = ($gpuEngine.CounterSamples | Measure-Object -Property CookedValue -Sum).Sum
      if ($null -ne $sumUtil) {
        $gpuLoad = [math]::Min([math]::Max([double]$sumUtil, 0.0), 100.0)
        if ($gpuSource -eq 'unavailable') { $gpuSource = 'pdh' }
        if ($gpuModel -eq 'N/A') {
          $adapter = Get-CimInstance Win32_VideoController | Select-Object -First 1
          if ($adapter -and -not [string]::IsNullOrWhiteSpace([string]$adapter.Name)) {
            $gpuModel = [string]$adapter.Name
          } else {
            $gpuModel = 'GPU (PDH)'
          }
        }
      }
    }
  } catch {}
}

if ($gpuModel -eq 'N/A') {
  try {
    $adapter = Get-CimInstance Win32_VideoController | Select-Object -First 1
    if ($adapter -and -not [string]::IsNullOrWhiteSpace([string]$adapter.Name)) {
      $gpuModel = [string]$adapter.Name
    }
  } catch {}
}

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
  gpuSource = $gpuSource
} | ConvertTo-Json -Compress -Depth 4
''';

    final result =
        await Process.run('powershell.exe', [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          script,
        ], runInShell: false).timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            throw TimeoutException('Windows telemetry timed out');
          },
        );

    if (result.exitCode != 0 || result.stdout.toString().trim().isEmpty) {
      throw const FormatException('Windows telemetry unavailable');
    }

    final json = jsonDecode(result.stdout.toString()) as Map<String, dynamic>;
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

    final snapshot = TelemetrySnapshot(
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
        loadPercent: _nullableNumber(json['gpuLoadPercent']),
        temperatureC: _nullableNumber(json['gpuTemperatureC']),
        source: json['gpuSource']?.toString() ?? 'unavailable',
      ),
    );

    if (snapshot.memoryTotalGb <= 0 &&
        snapshot.cpuFrequencyGHz <= 0 &&
        snapshot.disks.isEmpty &&
        snapshot.gpu.model == 'N/A') {
      throw const FormatException(
        'Windows telemetry counters returned no usable values',
      );
    }
    return snapshot;
  }

  double _number(Object? value) =>
      value is num ? value.toDouble() : double.tryParse('$value') ?? 0;

  double? _nullableNumber(Object? value) {
    if (value == null) return null;
    if (value is num) return value.isFinite ? value.toDouble() : null;
    final parsed = double.tryParse(value.toString().replaceAll(',', '.'));
    return parsed != null && parsed.isFinite ? parsed : null;
  }
}