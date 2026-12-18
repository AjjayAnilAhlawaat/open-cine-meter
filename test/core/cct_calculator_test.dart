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

    test('solves DNG ColorMatrix1/2 mired interpolation accurately', () {
      // Realistic DNG XYZ->Camera matrices (rows = R, G, B sensor sensitivity).
      // Standard A (2856K) and D65 (6504K) calibrated matrices.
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

      List<double> gainsForXyz(List<double> cm, List<double> xyz) {
        final r = cm[0] * xyz[0] + cm[1] * xyz[1] + cm[2] * xyz[2];
        final g = cm[3] * xyz[0] + cm[4] * xyz[1] + cm[5] * xyz[2];
        final b = cm[6] * xyz[0] + cm[7] * xyz[1] + cm[8] * xyz[2];
        return <double>[1.0 / r, 1.0 / g, 1.0 / b];
      }

      // Illuminant A (2856K): CIE XYZ ~ (1.0985, 1.0000, 0.3558)
      final gainsA = gainsForXyz(cm1, const <double>[1.0985, 1.0, 0.3558]);
      final readingA = CctCalculator.fromCamera2DngGains(
        rGain: gainsA[0],
        gEvenGain: gainsA[1],
        gOddGain: gainsA[1],
        bGain: gainsA[2],
        colorMatrix1: cm1,
        colorMatrix2: cm2,
        refIlluminant1: 17,
        refIlluminant2: 21,
      );
      expect(readingA.kelvin, inInclusiveRange(2750.0, 2960.0));

      // D65 (6504K): CIE XYZ ~ (0.95047, 1.0000, 1.08883)
      final gainsD65 = gainsForXyz(cm2, const <double>[0.95047, 1.0, 1.08883]);
      final readingD65 = CctCalculator.fromCamera2DngGains(
        rGain: gainsD65[0],
        gEvenGain: gainsD65[1],
        gOddGain: gainsD65[1],
        bGain: gainsD65[2],
        colorMatrix1: cm1,
        colorMatrix2: cm2,
        refIlluminant1: 17,
        refIlluminant2: 21,
      );
      expect(readingD65.kelvin, inInclusiveRange(6350.0, 6650.0));

      // Singular matrix falls back safely without NaN.
      final singular = CctCalculator.fromCamera2DngGains(
        rGain: 1.85,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.55,
        colorMatrix1: const <double>[1, 0, 0, 0, 0, 0, 0, 0, 0],
      );
      expect(singular.kelvin.isFinite, isTrue);
      expect(singular.kelvin, inInclusiveRange(6200.0, 6800.0));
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
