import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';

void main() {
  group('NdCalculator', () {
    test('computes APEX EV100 accurately and handles invalid sensor inputs', () {
      // f/1.0, 1s, ISO 100 -> EV 0.0
      expect(
        NdCalculator.computeEv100(
          apertureFNumber: 1.0,
          exposureSeconds: 1.0,
          iso: 100.0,
        ),
        closeTo(0.0, 0.001),
      );

      // f/2.0, 1/100s, ISO 100 -> log2(400) ~= 8.6438
      expect(
        NdCalculator.computeEv100(
          apertureFNumber: 2.0,
          exposureSeconds: 0.01,
          iso: 100.0,
        ),
        closeTo(8.6438, 0.01),
      );

      // Invalid/zero/NaN inputs fall back safely without throwing or NaN.
      final safe = NdCalculator.computeEv100(
        apertureFNumber: 0.0,
        exposureSeconds: -1.0,
        iso: double.nan,
      );
      expect(safe.isFinite, isTrue);
    });

    test('computes CineTemp-style whole-stop ND labels for 23.98fps ISO 800 T1.4 180deg', () {
      const settings = CinemaExposureSettings(
        fps: 23.98,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
      );

      final targetEv = NdCalculator.computeEv100(
        apertureFNumber: 1.4,
        exposureSeconds: settings.targetShutterSeconds,
        iso: 800,
      );

      for (final pair in [
        (2.0, 'ND 2 (0.6)'),
        (3.0, 'ND 3 (0.9)'),
        (5.0, 'ND 5 (1.5)'),
        (7.0, 'ND 7 (2.1)'),
        (9.0, 'ND 9 (2.7)'),
      ]) {
        final rec = NdCalculator.computeNd(
          sceneEv100: targetEv + pair.$1,
          settings: settings,
        );
        expect(rec.formattedLabel, pair.$2);
      }
    });

    test('enforces exact -0.5 EV underexposure threshold', () {
      const settings = CinemaExposureSettings(
        fps: 24.0,
        iso: 800,
        tStop: 2.8,
        shutterAngleDeg: 180.0,
      );
      final targetEv = NdCalculator.computeEv100(
        apertureFNumber: 2.8,
        exposureSeconds: settings.targetShutterSeconds,
        iso: 800,
      );

      final exactZero = NdCalculator.computeNd(
        sceneEv100: targetEv,
        settings: settings,
      );
      expect(exactZero.formattedLabel, 'ND 0 (0.0)');
      expect(exactZero.isUnderexposed, isFalse);

      final slightlyUnder = NdCalculator.computeNd(
        sceneEv100: targetEv - 0.49,
        settings: settings,
      );
      expect(slightlyUnder.formattedLabel, 'ND 0 (0.0)');
      expect(slightlyUnder.isUnderexposed, isFalse);

      final trulyUnder = NdCalculator.computeNd(
        sceneEv100: targetEv - 0.51,
        settings: settings,
      );
      expect(trulyUnder.ndStops, 0.0);
      expect(trulyUnder.formattedLabel, 'ND 0 (0.0)');
      expect(trulyUnder.isUnderexposed, isTrue);
      expect(trulyUnder.underexposedStops, closeTo(0.51, 0.01));
    });

    test('handles high-brightness stress case (EV 16.5, ISO 12800, T1.0, 360deg)', () {
      const settings = CinemaExposureSettings(
        fps: 24.0,
        iso: 12800,
        tStop: 1.0,
        shutterAngleDeg: 360.0,
      );
      final rec = NdCalculator.computeNd(sceneEv100: 16.5, settings: settings);
      expect(rec.ndStops, greaterThanOrEqualTo(15.0));
      expect(rec.opticalDensity, closeTo(rec.ndStops * 0.3, 0.01));
      expect(rec.isUnderexposed, isFalse);
    });

    test('supports 1/3-stop ND precision for whole and fractional stops', () {
      const settings = CinemaExposureSettings(
        fps: 24.0,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
      );
      final targetEv = NdCalculator.computeEv100(
        apertureFNumber: 1.4,
        exposureSeconds: settings.targetShutterSeconds,
        iso: 800,
      );

      final fractional = NdCalculator.computeNd(
        sceneEv100: targetEv + 2.33,
        settings: settings,
        thirdStops: true,
      );
      expect(fractional.formattedLabel, 'ND 2.3 (0.7)');

      final wholeThirdMode = NdCalculator.computeNd(
        sceneEv100: targetEv + 2.0,
        settings: settings,
        thirdStops: true,
      );
      expect(wholeThirdMode.formattedLabel, 'ND 2 (0.6)');
    });

    test('incorporates positive and negative AE target offset into EV100', () {
      final baseEv = NdCalculator.computeEv100(
        apertureFNumber: 1.8,
        exposureSeconds: 1.0 / 120.0,
        iso: 100.0,
      );
      const settings = CinemaExposureSettings(
        fps: 24.0,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
      );
      final recBase = NdCalculator.computeNd(sceneEv100: baseEv, settings: settings);
      final recBright = NdCalculator.computeNd(
        sceneEv100: baseEv + 2.0,
        settings: settings,
      );
      expect(recBright.ndStops, closeTo(recBase.ndStops + 2.0, 0.1));
    });
  });

  group('CinemaExposureSettings', () {
    test('calculates shutter duration, formats strings, and round-trips JSON', () {
      const cine = CinemaExposureSettings(
        fps: 24.0,
        iso: 400,
        tStop: 2.0,
        shutterAngleDeg: 90.0,
      );
      // 90 / (360 * 24) = 1/96s
      expect(cine.targetShutterSeconds, closeTo(1.0 / 96.0, 1e-6));
      expect(cine.formattedFps, '24');
      expect(cine.formattedTStop, '2');
      expect(cine.formattedShutterAngle, '90°');

      const fractional = CinemaExposureSettings(
        fps: 23.98,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 172.8,
      );
      expect(fractional.formattedFps, '23.98');
      expect(fractional.formattedTStop, '1.4');
      expect(fractional.formattedShutterAngle, '172.8°');

      final roundTripped = CinemaExposureSettings.fromJson(fractional.toJson());
      expect(roundTripped.fps, fractional.fps);
      expect(roundTripped.iso, fractional.iso);
      expect(roundTripped.tStop, fractional.tStop);
      expect(roundTripped.shutterAngleDeg, fractional.shutterAngleDeg);

      // Missing JSON keys fall back to defaults cleanly.
      final defaults = CinemaExposureSettings.fromJson(const <String, dynamic>{});
      expect(defaults.fps, 23.98);
      expect(defaults.iso, 800);
      expect(defaults.tStop, 1.4);
      expect(defaults.shutterAngleDeg, 180.0);
    });
  });
}
