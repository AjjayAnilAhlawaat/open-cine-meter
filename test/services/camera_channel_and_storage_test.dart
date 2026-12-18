import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';
import 'package:open_cine_meter/services/storage_service.dart';

class _StubPathChannel extends CameraMeterChannel {
  _StubPathChannel(this.docsPath);
  final String docsPath;

  @override
  Future<String?> getDocumentsPath() async => docsPath;
}

void main() {
  group('CameraMeterChannel.parseTelemetryEvent', () {
    final channel = CameraMeterChannel();

    test('parses iOS AVFoundation payload with exposureTargetOffset and negated tint', () {
      final frame = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'iosAvFoundation',
        'avTemperature': 5400.0,
        'avTint': -21.0, // AVFoundation negative = Green -> +0.7
        'aperture': 1.8,
        'exposureSeconds': 1.0 / 120.0,
        'iso': 100.0,
        'exposureTargetOffset': -1.25,
        'zoomFactor': 2.0,
        'minZoom': 0.5,
        'maxZoom': 10.0,
        'availableZooms': <double>[0.5, 1.0, 2.0, 5.0],
        'timestampMs': 1700000000000,
      });

      expect(frame, isNotNull);
      expect(frame!.source, SensorSource.iosAvFoundation);
      expect(frame.kelvin, 5400.0);
      expect(frame.tintScale, closeTo(0.7, 0.01));
      expect(frame.exposureTargetOffset, closeTo(-1.25, 0.001));
      final baseEv = NdCalculator.computeEv100(
        apertureFNumber: 1.8,
        exposureSeconds: 1.0 / 120.0,
        iso: 100.0,
      );
      expect(frame.ev100, closeTo(baseEv - 1.25, 0.001));
      expect(frame.availableZoomPresets, <double>[0.5, 1.0, 2.0, 5.0]);
    });

    test('parses Android Camera2 DNG matrix payload', () {
      const cm1 = <double>[
        1.25, -0.35, -0.10,
        -0.30, 1.35, 0.05,
        0.02, -0.25, 1.15,
      ];
      const cm2 = <double>[
        1.30, -0.40, -0.12,
        -0.32, 1.38, 0.06,
        0.04, -0.22, 1.12,
      ];
      // D65 XYZ ~ (0.95047, 1.0, 1.08883) -> gains
      final r = cm2[0] * 0.95047 + cm2[1] * 1.0 + cm2[2] * 1.08883;
      final g = cm2[3] * 0.95047 + cm2[4] * 1.0 + cm2[5] * 1.08883;
      final b = cm2[6] * 0.95047 + cm2[7] * 1.0 + cm2[8] * 1.08883;

      final frame = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidCamera2',
        'rGain': 1.0 / r,
        'gEvenGain': 1.0 / g,
        'gOddGain': 1.0 / g,
        'bGain': 1.0 / b,
        'colorMatrix1': cm1,
        'colorMatrix2': cm2,
        'refIlluminant1': 17,
        'refIlluminant2': 21,
        'aperture': 1.7,
        'exposureSeconds': 0.01,
        'iso': 100.0,
      });

      expect(frame, isNotNull);
      expect(frame!.source, SensorSource.androidCamera2);
      expect(frame.kelvin, inInclusiveRange(6350.0, 6650.0));
    });

    test('parses Android Camera2 non-DNG gains and LEGACY pixel fallback', () {
      final legacyGains = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidCamera2',
        'rGain': 1.05,
        'gEvenGain': 1.0,
        'gOddGain': 1.0,
        'bGain': 4.0,
      });
      expect(legacyGains, isNotNull);
      expect(legacyGains!.kelvin, lessThan(3600.0));

      final pixel = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidPixelFallback',
        'linR': 1.0,
        'linG': 0.50,
        'linB': 0.16,
      });
      expect(pixel, isNotNull);
      expect(pixel!.source, SensorSource.androidPixelFallback);
      expect(pixel.kelvin, inInclusiveRange(2600.0, 3300.0));
    });

    test('returns null on non-map events and safe defaults on empty map', () {
      expect(channel.parseTelemetryEvent(null), isNull);
      expect(channel.parseTelemetryEvent('bad'), isNull);
      expect(channel.parseTelemetryEvent(42), isNull);

      final empty = channel.parseTelemetryEvent(<String, dynamic>{});
      expect(empty, isNotNull);
      expect(empty!.kelvin, 5600.0);
      expect(empty.source, SensorSource.simulatorDemo);
    });

    test('applies postRawBoost to EV100 and parses physical lens, AE state, and gains', () {
      final base = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidCamera2',
        'rGain': 1.85,
        'gEvenGain': 1.0,
        'gOddGain': 1.02,
        'bGain': 1.65,
        'aperture': 1.7,
        'exposureSeconds': 0.01,
        'iso': 100.0,
        'postRawBoost': 100,
        'physicalCameraId': 'cam0/phys2',
        'aeState': 'CONVERGED',
      })!;

      final boosted = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidCamera2',
        'rGain': 1.85,
        'gEvenGain': 1.0,
        'gOddGain': 1.02,
        'bGain': 1.65,
        'aperture': 1.7,
        'exposureSeconds': 0.01,
        'iso': 100.0,
        'postRawBoost': 200,
      })!;

      final invalidBoost = channel.parseTelemetryEvent(<String, dynamic>{
        'source': 'androidCamera2',
        'rGain': 1.85,
        'gEvenGain': 1.0,
        'gOddGain': 1.02,
        'bGain': 1.65,
        'aperture': 1.7,
        'exposureSeconds': 0.01,
        'iso': 100.0,
        'postRawBoost': 0,
      })!;

      expect(boosted.postRawBoost, 200);
      expect(boosted.ev100, closeTo(base.ev100 - 1.0, 0.001));
      expect(invalidBoost.postRawBoost, 100);
      expect(invalidBoost.ev100, closeTo(base.ev100, 0.001));

      expect(base.physicalCameraId, 'cam0/phys2');
      expect(base.aeState, 'CONVERGED');
      expect(base.rGain, closeTo(1.85, 0.001));
      expect(base.gGain, closeTo(1.01, 0.001));
      expect(base.bGain, closeTo(1.65, 0.001));
    });
  });

  group('StorageService & CalibrationSettings', () {
    test('persists and reloads calibration, cinema settings, and shot history on disk', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_test_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final writer = StorageService(channel: _StubPathChannel(tempDir.path));
      const cal = CalibrationSettings(
        kelvinOffset: 250,
        tintOffset: -0.4,
        evOffset: 0.7,
        kelvinRoundingStep: 50,
        thirdStopNd: true,
        smoothingEnabled: false,
        useSimulatorMode: true,
        keepScreenAwake: false,
      );
      const cine = CinemaExposureSettings(
        fps: 48.0,
        iso: 1600,
        tStop: 2.8,
        shutterAngleDeg: 144.0,
      );
      const shot = ShotReading(
        id: 'shot-1',
        capturedAtIso: '2026-12-18T12:00:00.000Z',
        kelvin: 5400.0,
        tintScale: 0.7,
        duv: 0.0028,
        ev100: 11.4,
        ndLabel: 'ND 7 (2.1)',
        fps: 48.0,
        iso: 1600,
        tStop: 2.8,
        shutterAngleDeg: 144.0,
        zoomFactor: 2.0,
        cameraFacing: 'back',
        note: 'North window key',
      );

      await writer.saveCalibration(cal);
      await writer.saveCinemaSettings(cine);
      await writer.saveHistory(<ShotReading>[shot]);

      final reader = StorageService(channel: _StubPathChannel(tempDir.path));
      final loaded = await reader.loadAll();

      expect(loaded.calibration.kelvinOffset, 250);
      expect(loaded.calibration.tintOffset, -0.4);
      expect(loaded.calibration.evOffset, 0.7);
      expect(loaded.calibration.kelvinRoundingStep, 50);
      expect(loaded.calibration.thirdStopNd, isTrue);
      expect(loaded.calibration.smoothingEnabled, isFalse);
      expect(loaded.calibration.useSimulatorMode, isTrue);
      expect(loaded.calibration.keepScreenAwake, isFalse);

      expect(loaded.cinemaSettings.fps, 48.0);
      expect(loaded.cinemaSettings.iso, 1600);
      expect(loaded.cinemaSettings.tStop, 2.8);
      expect(loaded.cinemaSettings.shutterAngleDeg, 144.0);

      expect(loaded.history, hasLength(1));
      expect(loaded.history.first.note, 'North window key');
      expect(loaded.history.first.ndLabel, 'ND 7 (2.1)');
    });

    test('migrates legacy iOS container UUID snapshot paths to current Documents dir and stores relative paths', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_ios_uuid_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final snapDir = Directory('${tempDir.path}/snapshots')..createSync(recursive: true);
      File('${snapDir.path}/photo1.jpg').writeAsBytesSync(<int>[1, 2, 3]);

      const legacyShot = ShotReading(
        id: 'legacy-1',
        capturedAtIso: '2026-12-18T12:35:00.000Z',
        kelvin: 5100.0,
        tintScale: -0.1,
        duv: -0.0004,
        ev100: 8.67,
        ndLabel: 'ND 5 (1.5)',
        fps: 23.98,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
        zoomFactor: 1.0,
        cameraFacing: 'back',
        snapshotPath:
            '/var/mobile/Containers/Data/Application/OLD-UUID-1234/Documents/snapshots/photo1.jpg',
      );

      File('${tempDir.path}/shot_history.json')
          .writeAsStringSync(jsonEncode(<Map<String, dynamic>>[legacyShot.toJson()]));

      final storage = StorageService(channel: _StubPathChannel(tempDir.path));
      final loaded = await storage.loadAll();

      expect(loaded.history, hasLength(1));
      expect(loaded.history.first.snapshotPath, '${tempDir.path}/snapshots/photo1.jpg');
      expect(File(loaded.history.first.snapshotPath!).existsSync(), isTrue);

      await storage.saveHistory(loaded.history);
      final persisted = jsonDecode(
        File('${tempDir.path}/shot_history.json').readAsStringSync(),
      ) as List<dynamic>;
      expect(
        (persisted.first as Map<String, dynamic>)['snapshotPath'],
        'snapshots/photo1.jpg',
      );
    });

    test('recovers cleanly from corrupted JSON files on disk', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_corrupt_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      File('${tempDir.path}/calibration.json').writeAsStringSync('{corrupt');
      File('${tempDir.path}/cinema_settings.json').writeAsStringSync('[]');
      File('${tempDir.path}/shot_history.json').writeAsStringSync('{bad}');

      final storage = StorageService(channel: _StubPathChannel(tempDir.path));
      final loaded = await storage.loadAll();

      expect(loaded.calibration.kelvinOffset, 0);
      expect(loaded.calibration.keepScreenAwake, isTrue);
      expect(loaded.cinemaSettings.fps, 23.98);
      expect(loaded.history, isEmpty);
    });

    test('clamps CalibrationSettings offsets to safe hardware bounds', () {
      const base = CalibrationSettings();
      final clampedHigh = base.copyWith(
        kelvinOffset: 5000,
        tintOffset: 10.0,
        evOffset: 9.0,
      );
      expect(clampedHigh.kelvinOffset, 1000);
      expect(clampedHigh.tintOffset, 2.5);
      expect(clampedHigh.evOffset, 4.0);

      final clampedLow = base.copyWith(
        kelvinOffset: -5000,
        tintOffset: -10.0,
        evOffset: -9.0,
      );
      expect(clampedLow.kelvinOffset, -1000);
      expect(clampedLow.tintOffset, -2.5);
      expect(clampedLow.evOffset, -4.0);
    });

    test('persists per-lens calibration offsets and loads legacy calibration cleanly', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_lens_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      final storage = StorageService(channel: _StubPathChannel(tempDir.path));
      final cal = CalibrationSettings(
        lensOffsets: const <String, LensCalibrationOffset>{
          'back:cam0/phys5': LensCalibrationOffset(
            kelvinOffset: 150,
            tintOffset: 0.4,
            evOffset: 2.3,
          ),
          'front:cam1': LensCalibrationOffset(
            kelvinOffset: -100,
            tintOffset: 1.5,
            evOffset: 0.8,
          ),
        },
      );
      await storage.saveCalibration(cal);

      final reader = StorageService(channel: _StubPathChannel(tempDir.path));
      final loaded = await reader.loadAll();
      expect(loaded.calibration.lensOffsets, hasLength(2));
      expect(
        loaded.calibration.offsetForLens('back:cam0/phys5').evOffset,
        closeTo(2.3, 0.001),
      );
      expect(
        loaded.calibration.offsetForLens('front:cam1').tintOffset,
        closeTo(1.5, 0.001),
      );
      expect(loaded.calibration.offsetForLens('back:cam0/phys6').hasOffset, isFalse);

      // Legacy JSON without lensOffsets loads cleanly.
      File('${tempDir.path}/calibration.json').writeAsStringSync(jsonEncode({
        'kelvinOffset': 200,
        'tintOffset': -0.2,
        'evOffset': 1.1,
      }));
      final legacy = await StorageService(channel: _StubPathChannel(tempDir.path)).loadAll();
      expect(legacy.calibration.lensOffsets, isEmpty);
      expect(legacy.calibration.offsetForLens('back:cam0/phys5').evOffset, closeTo(1.1, 0.001));
    });

    test('round-trips ShotReading diagnostic fields and preserves legacy JSON compatibility', () async {
      final tempDir = Directory.systemTemp.createTempSync('open_cine_meter_diag_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      const richShot = ShotReading(
        id: 'diag-1',
        capturedAtIso: '2026-12-18T14:45:00.000Z',
        kelvin: 4850.0,
        tintScale: 0.1,
        duv: 0.0004,
        ev100: 6.47,
        ndLabel: 'ND 3 (0.9)',
        fps: 23.98,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
        zoomFactor: 1.0,
        cameraFacing: 'back',
        sensorAperture: 1.7,
        sensorExposureSeconds: 1.0 / 120.0,
        sensorIso: 400.0,
        postRawBoost: 100,
        exposureTargetOffset: 0.0,
        physicalCameraId: 'cam0/phys2',
        rawEv100: 6.47,
        sensorSource: 'androidCamera2',
      );

      final storage = StorageService(channel: _StubPathChannel(tempDir.path));
      await storage.saveHistory(<ShotReading>[richShot]);

      final loadedRich = await storage.loadAll();
      expect(loadedRich.history, hasLength(1));
      final loaded = loadedRich.history.first;
      expect(loaded.sensorAperture, closeTo(1.7, 0.001));
      expect(loaded.sensorExposureSeconds, closeTo(1.0 / 120.0, 1e-5));
      expect(loaded.sensorIso, closeTo(400.0, 0.001));
      expect(loaded.postRawBoost, 100);
      expect(loaded.exposureTargetOffset, closeTo(0.0, 0.001));
      expect(loaded.physicalCameraId, 'cam0/phys2');
      expect(loaded.rawEv100, closeTo(6.47, 0.001));
      expect(loaded.sensorSource, 'androidCamera2');

      // Legacy JSON without diagnostic fields deserialises cleanly with nulls.
      File('${tempDir.path}/shot_history.json').writeAsStringSync(jsonEncode([
        {
          'id': 'legacy-only',
          'capturedAtIso': '2026-12-18T13:10:00.000Z',
          'kelvin': 4600.0,
          'tintScale': -0.2,
          'duv': -0.0008,
          'ev100': 6.5,
          'ndLabel': 'ND 3 (0.9)',
          'fps': 23.98,
          'iso': 800,
          'tStop': 1.4,
          'shutterAngleDeg': 180.0,
          'zoomFactor': 1.0,
          'cameraFacing': 'back',
          'note': '',
        }
      ]));

      final loadedLegacy = await storage.loadAll();
      expect(loadedLegacy.history, hasLength(1));
      expect(loadedLegacy.history.first.sensorAperture, isNull);
      expect(loadedLegacy.history.first.physicalCameraId, isNull);
      expect(loadedLegacy.history.first.postRawBoost, isNull);
    });
  });
}
