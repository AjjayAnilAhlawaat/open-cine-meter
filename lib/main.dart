import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_theme.dart';
import 'package:open_cine_meter/ui/screens/meter_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(<DeviceOrientation>[
    DeviceOrientation.portraitUp,
  ]);
  SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);

  final controller = MeterController();
  await controller.initialize();

  runApp(OpenCineMeterApp(controller: controller));
}

class OpenCineMeterApp extends StatelessWidget {
  const OpenCineMeterApp({super.key, required this.controller});

  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Open Cine Meter',
      debugShowCheckedModeBanner: false,
      theme: buildCineTheme(),
      home: MeterScreen(controller: controller),
    );
  }
}
