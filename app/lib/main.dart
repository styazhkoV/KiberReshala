import 'package:material_ui/material_ui.dart';

import 'features/workspace/workspace_screen.dart';
import 'services/windows_telemetry_service.dart';

void main() {
  runApp(const KiberReshalaApp());
}

class KiberReshalaApp extends StatelessWidget {
  const KiberReshalaApp({super.key, this.telemetryService});

  final WindowsTelemetryService? telemetryService;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'KiberРешала',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF7A9A76),
          brightness: Brightness.dark,
          surface: const Color(0xFF101713),
        ),
        scaffoldBackgroundColor: const Color(0xFF0A0F0C),
      ),
      home: WorkspaceScreen(telemetryService: telemetryService),
    );
  }
}