import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';

class DemoLightingPreset {
  const DemoLightingPreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.kelvin,
    required this.tintScale,
    required this.ev100,
    required this.backdropTop,
    required this.backdropBottom,
  });

  final String id;
  final String name;
  final String subtitle;
  final double kelvin;
  final double tintScale;
  final double ev100;
  final Color backdropTop;
  final Color backdropBottom;
}

/// Realistic animated studio presets for Simulator, Desktop tests, and Demo Mode.
class SimulatorSensor {
  SimulatorSensor({this.autoTick = true});

  final bool autoTick;

  static const List<DemoLightingPreset> presets = <DemoLightingPreset>[
    DemoLightingPreset(
      id: 'window',
      name: 'Overcast Window',
      subtitle: 'Daylight spill • slight green glass',
      kelvin: 5400.0,
      tintScale: 0.7,
      ev100: 11.4,
      backdropTop: Color(0xFF4C555E),
      backdropBottom: Color(0xFF212529),
    ),
    DemoLightingPreset(
      id: 'led',
      name: 'Neon LED Sign',
      subtitle: 'Cool practical • 7,400K spike',
      kelvin: 7400.0,
      tintScale: 0.7,
      ev100: 9.4,
      backdropTop: Color(0xFF253447),
      backdropBottom: Color(0xFF14181F),
    ),
    DemoLightingPreset(
      id: 'tungsten',
      name: 'Tungsten Key',
      subtitle: 'Fresnel 3,200K • warm studio',
      kelvin: 3200.0,
      tintScale: -0.3,
      ev100: 7.4,
      backdropTop: Color(0xFF543722),
      backdropBottom: Color(0xFF1D1510),
    ),
    DemoLightingPreset(
      id: 'fluorescent',
      name: 'Office Fluorescent',
      subtitle: 'Green spike • needs M-2.0 gel',
      kelvin: 4200.0,
      tintScale: 2.1,
      ev100: 8.5,
      backdropTop: Color(0xFF39473A),
      backdropBottom: Color(0xFF161C17),
    ),
    DemoLightingPreset(
      id: 'golden',
      name: 'Golden Hour',
      subtitle: 'Low sun • warm magenta sky',
      kelvin: 3500.0,
      tintScale: -0.6,
      ev100: 12.2,
      backdropTop: Color(0xFF66432C),
      backdropBottom: Color(0xFF241B19),
    ),
  ];

  Timer? _timer;
  int _tick = 0;
  DemoLightingPreset _activePreset = presets.first;
  double _zoom = 1.0;

  DemoLightingPreset get activePreset => _activePreset;

  void selectPreset(DemoLightingPreset preset) {
    _activePreset = preset;
  }

  void setZoom(double zoom) {
    _zoom = zoom;
  }

  RawTelemetryFrame currentFrame() {
    // Subtle natural micro-drift so the meter feels alive without jittering.
    final phase = _tick * 0.35;
    final kDrift = math.sin(phase) * 18.0;
    final tDrift = math.cos(phase * 0.7) * 0.04;
    final evDrift = math.sin(phase * 0.5) * 0.05;

    return RawTelemetryFrame(
      kelvin: (_activePreset.kelvin + kDrift).clamp(1500.0, 20000.0),
      tintScale: (_activePreset.tintScale + tDrift).clamp(-5.0, 5.0),
      duv: (_activePreset.tintScale + tDrift) * 0.004,
      ev100: _activePreset.ev100 + evDrift,
      aperture: 1.78,
      exposureSeconds: 1.0 / 120.0,
      sensorIso: 100.0,
      zoomFactor: _zoom,
      minZoom: 0.5,
      maxZoom: 6.0,
      availableZoomPresets: const <double>[0.5, 1.0, 2.0, 3.0],
      source: SensorSource.simulatorDemo,
      timestampMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void start(void Function(RawTelemetryFrame frame) onFrame) {
    stop();
    onFrame(currentFrame());
    if (!autoTick) return;
    _timer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      _tick++;
      onFrame(currentFrame());
    });
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
