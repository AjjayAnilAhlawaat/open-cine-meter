import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';

void main() {
  group('NdCalculator', () {
    test('computes APEX EV100 accurately', () {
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
    });

    test('computes CineTemp-style whole-stop ND labels for 23.98fps ISO 800 T1.4 180deg', () {
      const settings = CinemaExposureSettings(
        fps: 23.98,
        iso: 800,
        tStop: 1.4,
        shutterAngleDeg: 180.0,
      );

      // Target EV100 at T1.4, ~1/48s, ISO 800 is roughly 3.55 EV100.
      final targetEv = NdCalculator.computeEv100(
        apertureFNumber: 1.4,
        exposureSeconds: settings.targetShutterSeconds,
        iso: 800,
      );

      final nd2 = NdCalculator.computeNd(
        sceneEv100: targetEv + 2.0,
        settings: settings,
      );
      expect(nd2.formattedLabel, 'ND 2 (0.6)');

      final nd3 = NdCalculator.computeNd(
        sceneEv100: targetEv + 3.0,
        settings: settings,
      );
      expect(nd3.formattedLabel, 'ND 3 (0.9)');

      final nd5 = NdCalculator.computeNd(
        sceneEv100: targetEv + 5.0,
        settings: settings,
      );
      expect(nd5.formattedLabel, 'ND 5 (1.5)');

      final nd7 = NdCalculator.computeNd(
        sceneEv100: targetEv + 7.0,
        settings: settings,
      );
      expect(nd7.formattedLabel, 'ND 7 (2.1)');

      final nd9 = NdCalculator.computeNd(
        sceneEv100: targetEv + 9.0,
        settings: settings,
      );
      expect(nd9.formattedLabel, 'ND 9 (2.7)');
    });

    test('clamps underexposed scene to ND 0 (0.0) and sets flag', () {
      const settings = CinemaExposureSettings(
        fps: 24.0,
        iso: 800,
        tStop: 2.8,
        shutterAngleDeg: 180.0,
      );
      final rec = NdCalculator.computeNd(sceneEv100: 1.0, settings: settings);
      expect(rec.ndStops, 0.0);
      expect(rec.formattedLabel, 'ND 0 (0.0)');
      expect(rec.isUnderexposed, isTrue);
      expect(rec.underexposedStops, greaterThan(0.5));
    });

    test('supports 1/3-stop ND precision', () {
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
      final rec = NdCalculator.computeNd(
        sceneEv100: targetEv + 2.33,
        settings: settings,
        thirdStops: true,
      );
      expect(rec.formattedLabel, 'ND 2.3 (0.7)');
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
}
