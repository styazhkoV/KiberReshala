import 'package:flutter_test/flutter_test.dart';
import 'package:kiber_reshala/services/windows_telemetry_service.dart';

void main() {
  test('stale fallback preserves the last valid snapshot values', () {
    const valid = TelemetrySnapshot(
      cpuPercent: 42,
      cpuFrequencyGHz: 3.2,
      memoryUsedGb: 8,
      memoryTotalGb: 16,
      memoryPercent: 50,
      disks: [
        DiskTelemetry(
          name: 'System',
          drive: 'C:',
          type: 'NVMe',
          activityPercent: 12,
        ),
      ],
      networkReceiveKbps: 125,
      networkSendKbps: 25,
      gpu: GpuTelemetry(model: 'Test GPU', loadPercent: 30, temperatureC: 60),
    );
    final updatedAt = DateTime.utc(2026, 1, 1);

    final stale = valid.copyWithStatus(
      isStale: true,
      lastError: 'Таймаут опроса Windows',
      lastUpdatedAt: updatedAt,
    );

    expect(stale.isStale, isTrue);
    expect(stale.lastError, 'Таймаут опроса Windows');
    expect(stale.lastUpdatedAt, updatedAt);
    expect(stale.cpuPercent, 42);
    expect(stale.memoryPercent, 50);
    expect(stale.disks.single.drive, 'C:');
    expect(stale.gpu.loadPercent, 30);
  });

  test('unavailable snapshot has an explicit waiting state', () {
    final waiting = TelemetrySnapshot.unavailable.copyWithStatus(
      isStale: true,
      lastError: 'Ожидание первого успешного снимка',
      lastUpdatedAt: null,
    );

    expect(waiting.isStale, isTrue);
    expect(waiting.lastUpdatedAt, isNull);
    expect(waiting.lastError, 'Ожидание первого успешного снимка');
    expect(waiting.cpuPercent, 0);
  });
}
