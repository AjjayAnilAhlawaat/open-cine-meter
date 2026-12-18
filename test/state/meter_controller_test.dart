import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/services/storage_service.dart';
import 'package:open_cine_meter/state/meter_controller.dart';

class FakeCameraMeterChannel extends CameraMeterChannel {
  final StreamController<RawTelemetryFrame> streamController =
      StreamController<RawTelemetryFrame>.broadcast();

  bool authorized = true;
  bool isSimulator = false;
  List<double> presets = <double>[0.5, 1.0, 2.0, 5.0];
  String? nextSnapshotPath;

  final List<String> calls = <String>[];
  bool? lastKeepScreenOn;
  Offset? lastSpotPoint;
  double? lastZoom;

  @override
  Stream<RawTelemetryFrame> telemetryStream() => streamController.stream;

  @override
  Future<CameraStartResult> startCamera({required CameraFacing facing}) async {
    calls.add('startCamera:${facing.wire}');
    return CameraStartResult(
      authorized: authorized,
      isSimulator: isSimulator,
      availableZoomPresets: presets,
      minZoom: presets.first,
      maxZoom: 10.0,
      deviceModel: 'iPhone 16 Pro',
      errorMessage: authorized ? null : 'Permission denied',
    );
  }

  @override
  Future<void> stopCamera() async {
    calls.add('stopCamera');
  }

  @override
  Future<double> setZoom(double zoomFactor) async {
    lastZoom = zoomFactor;
    calls.add('setZoom:$zoomFactor');
    return zoomFactor;
  }

  @override
  Future<CameraStartResult> setCameraFacing(CameraFacing facing) async {
    calls.add('setCameraFacing:${facing.wire}');
    final nextPresets =
        facing == CameraFacing.front ? <double>[1.0] : presets;
    return CameraStartResult(
      authorized: true,
      isSimulator: false,
      availableZoomPresets: nextPresets,
      minZoom: nextPresets.first,
      maxZoom: 10.0,
      deviceModel: 'iPhone 16 Pro',
    );
  }

  @override
  Future<void> setSpotPoint(double x, double y) async {
    lastSpotPoint = Offset(x, y);
    calls.add('setSpotPoint');
  }

  @override
  Future<void> clearSpotPoint() async {
    lastSpotPoint = null;
    calls.add('clearSpotPoint');
  }

  @override
  Future<String?> captureSnapshot() async {
    calls.add('captureSnapshot');
    return nextSnapshotPath;
  }

  @override
  Future<void> setKeepScreenOn(bool enabled) async {
    lastKeepScreenOn = enabled;
    calls.add('setKeepScreenOn:$enabled');
  }

  void emit({
    double kelvin = 5400.0,
    double tintScale = 0.7,
    double ev100 = 11.4,
    String? physicalCameraId,
  }) {
    streamController.add(
      RawTelemetryFrame(
        kelvin: kelvin,
        tintScale: tintScale,
        duv: tintScale * 0.004,
        ev100: ev100,
        aperture: 1.78,
        exposureSeconds: 1.0 / 120.0,
        sensorIso: 100.0,
        zoomFactor: lastZoom ?? 1.0,
        minZoom: 0.5,
        maxZoom: 10.0,
        availableZoomPresets: presets,
        source: SensorSource.iosAvFoundation,
        timestampMs: 1700000000000,
        physicalCameraId: physicalCameraId,
      ),
    );
  }

  Future<void> close() => streamController.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MeterController state machine & lifecycle', () {
    test('isolates 15Hz telemetry updates to telemetryRevision without full rebuilds', () async {
      final channel = FakeCameraMeterChannel();
      final controller = MeterController(
        channel: channel,
        storage: StorageService(),
        simulator: SimulatorSensor(autoTick: false),
      );
      addTearDown(() async {
        controller.dispose();
        await channel.close();
      });

      await controller.initialize();
      expect(controller.lifecycleState, CameraLifecycleState.live);
      expect(channel.lastKeepScreenOn, isTrue);

      var structuralNotifications = 0;
      controller.addListener(() => structuralNotifications++);

      final startRevision = controller.telemetryRevision.value;
      for (var i = 0; i < 50; i++) {
        channel.emit(kelvin: 5400.0 + i, tintScale: 0.5, ev100: 10.5);
      }
      await Future<void>.delayed(Duration.zero);

      expect(controller.telemetryRevision.value, startRevision + 50);
      expect(structuralNotifications, 0);
    });

    test('handles permission denied -> granted on resume recovery & pause/resume', () async {
      final channel = FakeCameraMeterChannel()..authorized = false;
      final controller = MeterController(
        channel: channel,
        storage: StorageService(),
        simulator: SimulatorSensor(autoTick: false),
      );
      addTearDown(() async {
        controller.dispose();
        await channel.close();
      });

      await controller.initialize();
      expect(controller.lifecycleState, CameraLifecycleState.permissionDenied);

      // User grants camera access in iOS Settings and returns to app.
      channel.authorized = true;
      await controller.handleAppResumed();
      expect(controller.lifecycleState, CameraLifecycleState.live);
      expect(channel.lastKeepScreenOn, isTrue);

      // App goes to background -> camera stops and wake-lock clears.
      await controller.handleAppPaused();
      expect(channel.calls, contains('stopCamera'));
      expect(channel.lastKeepScreenOn, isFalse);

      // App returns to foreground -> camera restarts and wake-lock restores.
      await controller.handleAppResumed();
      expect(channel.calls.where((c) => c == 'startCamera:back').length, 3);
      expect(channel.lastKeepScreenOn, isTrue);
    });

    test('cycles iPhone Pro zoom presets, clamps pinch zoom, and clears spot on flip', () async {
      final channel = FakeCameraMeterChannel();
      final controller = MeterController(
        channel: channel,
        storage: StorageService(),
        simulator: SimulatorSensor(autoTick: false),
      );
      addTearDown(() async {
        controller.dispose();
        await channel.close();
      });

      await controller.initialize();
      expect(controller.formattedZoom, '1x');

      await controller.cycleZoom();
      expect(controller.formattedZoom, '2x');
      await controller.cycleZoom();
      expect(controller.formattedZoom, '5x');
      await controller.cycleZoom();
      expect(controller.zoomFactor, closeTo(0.5, 0.01));
      expect(controller.formattedZoom, '0.5x');

      // Clamps out-of-range pinch zoom.
      await controller.setZoom(99.0);
      expect(controller.zoomFactor, 10.0);

      // Set spot point (clamped from edge 0.0 -> 0.05), then flip camera clears spot.
      await controller.setSpotPoint(const Offset(0.0, 1.0));
      expect(controller.spotPoint, const Offset(0.05, 0.95));
      expect(channel.lastSpotPoint, const Offset(0.05, 0.95));

      await controller.flipCamera();
      expect(controller.facing, CameraFacing.front);
      expect(controller.spotPoint, isNull);
      expect(controller.zoomFactor, 1.0);
    });

    test('applies calibration offsets over held reading and deletes snapshot file on deleteShot', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_snap_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final snapFile = File('${tempDir.path}/snap.jpg')..writeAsBytesSync(<int>[1, 2, 3]);

      final channel = FakeCameraMeterChannel()..nextSnapshotPath = snapFile.path;
      final controller = MeterController(
        channel: channel,
        storage: StorageService(),
        simulator: SimulatorSensor(autoTick: false),
      );
      addTearDown(() async {
        controller.dispose();
        await channel.close();
      });

      await controller.initialize();
      channel.emit(kelvin: 5400.0, tintScale: 0.7, ev100: 11.4);
      await Future<void>.delayed(Duration.zero);

      // Hold reading, emit a different frame, verify held value stays locked.
      controller.toggleHold();
      channel.emit(kelvin: 3200.0, tintScale: -1.0, ev100: 8.0);
      await Future<void>.delayed(Duration.zero);
      expect(controller.displayedKelvin, closeTo(5400.0, 1.0));

      // Calibration offset still shifts displayed reading while held.
      await controller.updateCalibration(
        controller.calibration.copyWith(kelvinOffset: 300),
      );
      expect(controller.displayedKelvin, closeTo(5700.0, 1.0));

      // Capture shot -> stores snapshot path -> update note -> delete removes disk file.
      final shot = await controller.captureShot(note: 'Initial');
      expect(shot.snapshotPath, snapFile.path);
      expect(snapFile.existsSync(), isTrue);

      await controller.updateShotNote(shot.id, 'Updated note');
      expect(controller.history.first.note, 'Updated note');

      await controller.deleteShot(shot.id);
      expect(controller.history, isEmpty);
      expect(snapFile.existsSync(), isFalse);
    });

    test('isolates calibration per physical lens and computes Match Camera offsets', () async {
      final channel = FakeCameraMeterChannel();
      final controller = MeterController(
        channel: channel,
        storage: StorageService(),
        simulator: SimulatorSensor(autoTick: false),
      );
      addTearDown(() async {
        controller.dispose();
        await channel.close();
      });

      await controller.initialize();
      channel.emit(
        kelvin: 4500.0,
        tintScale: -0.5,
        ev100: 6.2,
        physicalCameraId: 'cam0/phys5',
      );
      await Future<void>.delayed(Duration.zero);

      expect(controller.activeLensKey, 'back:cam0/phys5');

      // Reference camera: f/2.8, 1/60s, ISO 100 -> EV100 = log2(2.8^2 * 60) ~= 8.88
      // Raw = 6.2 -> expected deltaEv = +2.7 EV; Kelvin target 5600 -> +1100 clamped to +1000
      final saved = await controller.matchReferenceCamera(
        refAperture: 2.8,
        refShutterSeconds: 1.0 / 60.0,
        refIso: 100,
        refKelvin: 5600.0,
      );
      expect(saved.evOffset, closeTo(2.7, 0.05));
      expect(saved.kelvinOffset, 1000);
      expect(controller.displayedEv100, closeTo(8.9, 0.05));

      // Switch to telephoto physical lens -> unaffected by phys5's offset.
      channel.emit(
        kelvin: 5200.0,
        tintScale: 0.0,
        ev100: 9.0,
        physicalCameraId: 'cam0/phys6',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeLensKey, 'back:cam0/phys6');
      expect(controller.activeLensOffset.hasOffset, isFalse);
      expect(controller.displayedEv100, closeTo(9.0, 0.05));

      // Switch to front lens -> unaffected and distinct key.
      await controller.flipCamera();
      channel.emit(
        kelvin: 5000.0,
        tintScale: -1.5,
        ev100: 5.0,
        physicalCameraId: 'cam1',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeLensKey, 'front:cam1');
      expect(controller.activeLensOffset.hasOffset, isFalse);

      // Flip back to rear phys5 -> original offset restores automatically.
      await controller.flipCamera();
      channel.emit(
        kelvin: 4500.0,
        tintScale: -0.5,
        ev100: 6.2,
        physicalCameraId: 'cam0/phys5',
      );
      await Future<void>.delayed(Duration.zero);
      expect(controller.activeLensOffset.evOffset, closeTo(2.7, 0.05));
    });
  });
}
