import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/color_science/cct_calculator.dart';
import 'package:open_cine_meter/core/color_science/meter_smoother.dart';

void main() {
  group('CctCalculator', () {
    test('maps D65 linear white (1, 1, 1) close to 6500K neutral', () {
      final reading = CctCalculator.fromLinearRgb(1.0, 1.0, 1.0);
      expect(reading.kelvin, inInclusiveRange(6350.0, 6650.0));
      expect(reading.duv.abs(), lessThan(0.005));
      expect(reading.tintScale.abs(), lessThan(1.2));
    });

    test('maps warm tungsten linear RGB into 2600K-3300K range', () {
      final reading = CctCalculator.fromLinearRgb(1.0, 0.50, 0.16);
      expect(reading.kelvin, inInclusiveRange(2600.0, 3300.0));
    });

    test('maps cool LED linear RGB above 7000K', () {
      final reading = CctCalculator.fromLinearRgb(0.72, 0.88, 1.0);
      expect(reading.kelvin, greaterThan(7000.0));
    });

    test('detects green shift as positive Duv and positive tintScale', () {
      final reading = CctCalculator.fromLinearRgb(0.84, 1.0, 0.84);
      expect(reading.duv, greaterThan(0.004));
      expect(reading.tintScale, greaterThan(0.5));
    });

    test('detects magenta shift as negative Duv and negative tintScale', () {
      final reading = CctCalculator.fromLinearRgb(1.0, 0.78, 1.0);
      expect(reading.duv, lessThan(-0.004));
      expect(reading.tintScale, lessThan(-0.5));
    });

    test('negates AVFoundation tint so negative AV tint becomes positive G+', () {
      final greenShift = CctCalculator.fromIosTemperatureAndTint(
        avTemperature: 5400.0,
        avTint: -21.0,
      );
      expect(greenShift.kelvin, 5400.0);
      expect(greenShift.tintScale, closeTo(0.7, 0.01));

      final magentaShift = CctCalculator.fromIosTemperatureAndTint(
        avTemperature: 3200.0,
        avTint: 30.0,
      );
      expect(magentaShift.tintScale, closeTo(-1.0, 0.01));
    });

    test('maps Camera2 AWB gains accurately for warm, neutral, and cool lights', () {
      // Nominal D65 Bayer gains -> ~6500K.
      final neutral = CctCalculator.fromCamera2Gains(
        rGain: 1.85,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.55,
      );
      expect(neutral.kelvin, inInclusiveRange(6200.0, 6800.0));

      // High bGain means sensor lacked blue -> scene is warm tungsten.
      final warm = CctCalculator.fromCamera2Gains(
        rGain: 1.05,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 4.0,
      );
      expect(warm.kelvin, lessThan(3600.0));

      // High rGain means sensor lacked red -> scene is cool daylight/LED.
      final cool = CctCalculator.fromCamera2Gains(
        rGain: 2.3,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.2,
      );
      expect(cool.kelvin, greaterThan(6800.0));
    });

    test('formats Kelvin and Tint cleanly', () {
      expect(CctCalculator.formatKelvin(5430), '5,400K');
      expect(CctCalculator.formatKelvin(5430, roundingStep: 50), '5,450K');
      expect(CctCalculator.formatKelvin(7380), '7,400K');
      expect(CctCalculator.formatTint(0.72), '+0.7');
      expect(CctCalculator.formatTint(-1.24), '-1.2');
      expect(CctCalculator.formatTint(0.02), '0.0');
    });
  });

  group('MeterSmoother', () {
    test('smooths minor jitter and fast-snaps on large scene jumps', () {
      final smoother = MeterSmoother(alpha: 0.25);

      final first = smoother.push(kelvin: 5400, tintScale: 0.5, ev100: 10.0);
      expect(first.kelvin, closeTo(5400, 1.0));

      // Small jump is smoothed.
      final small = smoother.push(kelvin: 5600, tintScale: 0.7, ev100: 10.2);
      expect(small.kelvin, greaterThan(5400));
      expect(small.kelvin, lessThan(5600));

      // Large jump (> 45 mired) snaps immediately.
      final jump = smoother.push(kelvin: 3200, tintScale: -0.4, ev100: 7.0);
      expect(jump.kelvin, closeTo(3200, 1.0));
      expect(jump.ev100, closeTo(7.0, 0.01));
    });
  });
}
