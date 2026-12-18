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

    test('maps candlelight and deep sky to clamped extrema', () {
      final candle = CctCalculator.fromLinearRgb(1.0, 0.28, 0.03);
      expect(candle.kelvin, inInclusiveRange(1500.0, 2200.0));

      final blueSky = CctCalculator.fromLinearRgb(0.45, 0.72, 1.0);
      expect(blueSky.kelvin, inInclusiveRange(10000.0, 20000.0));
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

    test('handles NaN, Infinity, zero, and negative inputs safely', () {
      for (final bad in [
        CctCalculator.fromLinearRgb(0, 0, 0),
        CctCalculator.fromLinearRgb(-1.0, double.nan, double.infinity),
        CctCalculator.fromCie1960Uv(double.nan, double.infinity),
        CctCalculator.fromCie1960Uv(0.0, 0.0),
        CctCalculator.fromCamera2Gains(
          rGain: 0,
          gEvenGain: double.nan,
          gOddGain: -2,
          bGain: double.infinity,
        ),
        CctCalculator.fromIosTemperatureAndTint(
          avTemperature: double.nan,
          avTint: double.infinity,
        ),
      ]) {
        expect(bad.kelvin.isFinite, isTrue);
        expect(bad.duv.isFinite, isTrue);
        expect(bad.tintScale.isFinite, isTrue);
        expect(
          bad.kelvin,
          inInclusiveRange(CctCalculator.minKelvin, CctCalculator.maxKelvin),
        );
        expect(bad.tintScale, inInclusiveRange(-5.0, 5.0));
      }
    });

    test('negates and clamps AVFoundation temperature and tint extremes', () {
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

      final maxGreen = CctCalculator.fromIosTemperatureAndTint(
        avTemperature: 500.0,
        avTint: -500.0,
      );
      expect(maxGreen.kelvin, 1500.0);
      expect(maxGreen.tintScale, 5.0);

      final maxMagenta = CctCalculator.fromIosTemperatureAndTint(
        avTemperature: 50000.0,
        avTint: 500.0,
      );
      expect(maxMagenta.kelvin, 20000.0);
      expect(maxMagenta.tintScale, -5.0);
    });

    test('maps Camera2 AWB gains accurately for warm, neutral, and cool lights', () {
      final neutral = CctCalculator.fromCamera2Gains(
        rGain: 1.85,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.55,
      );
      expect(neutral.kelvin, inInclusiveRange(6200.0, 6800.0));

      final warm = CctCalculator.fromCamera2Gains(
        rGain: 1.05,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 4.0,
      );
      expect(warm.kelvin, lessThan(3600.0));

      final cool = CctCalculator.fromCamera2Gains(
        rGain: 2.3,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.2,
      );
      expect(cool.kelvin, greaterThan(6800.0));
    });

    test('solves DNG ColorMatrix1/2 mired interpolation, calibration matrices, and fallbacks', () {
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
      const identity = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];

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
        calibrationMatrix1: identity,
        calibrationMatrix2: identity,
        refIlluminant1: 17,
        refIlluminant2: 21,
      );
      expect(readingA.kelvin, inInclusiveRange(2750.0, 2960.0));

      // D50 intermediate (~5003K): CIE XYZ ~ (0.9642, 1.0000, 0.8249)
      final gainsD50 = gainsForXyz(cm2, const <double>[0.9642, 1.0, 0.8249]);
      final readingD50 = CctCalculator.fromCamera2DngGains(
        rGain: gainsD50[0],
        gEvenGain: gainsD50[1],
        gOddGain: gainsD50[1],
        bGain: gainsD50[2],
        colorMatrix1: cm1,
        colorMatrix2: cm2,
        refIlluminant1: 3, // Tungsten
        refIlluminant2: 21, // D65
      );
      expect(readingD50.kelvin, inInclusiveRange(4800.0, 5250.0));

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

      // Single-matrix DNG (colorMatrix2 null) still solves accurately.
      final singleMatrix = CctCalculator.fromCamera2DngGains(
        rGain: gainsD65[0],
        gEvenGain: gainsD65[1],
        gOddGain: gainsD65[1],
        bGain: gainsD65[2],
        colorMatrix1: cm2,
        refIlluminant1: 21,
      );
      expect(singleMatrix.kelvin, inInclusiveRange(6350.0, 6650.0));

      // Exercise all EXIF illuminant codes without error.
      for (final code in [1, 2, 3, 17, 18, 19, 20, 21, 22, 23, 99]) {
        final r = CctCalculator.fromCamera2DngGains(
          rGain: gainsD50[0],
          gEvenGain: gainsD50[1],
          gOddGain: gainsD50[1],
          bGain: gainsD50[2],
          colorMatrix1: cm1,
          colorMatrix2: cm2,
          refIlluminant1: code,
          refIlluminant2: 21,
        );
        expect(r.kelvin.isFinite, isTrue);
      }

      // Wrong-length matrix and singular matrix fall back safely without NaN.
      final wrongLen = CctCalculator.fromCamera2DngGains(
        rGain: 1.85,
        gEvenGain: 1.0,
        gOddGain: 1.0,
        bGain: 1.55,
        colorMatrix1: const <double>[1, 0, 0],
      );
      expect(wrongLen.kelvin, inInclusiveRange(6200.0, 6800.0));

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

    test('formats Kelvin and Tint cleanly across rounding and edge values', () {
      expect(CctCalculator.formatKelvin(5430), '5,400K');
      expect(CctCalculator.formatKelvin(5430, roundingStep: 50), '5,450K');
      expect(CctCalculator.formatKelvin(5434, roundingStep: 10), '5,430K');
      expect(CctCalculator.formatKelvin(5430, roundingStep: 0), '5,400K');
      expect(CctCalculator.formatKelvin(5430, roundingStep: -20), '5,400K');
      expect(CctCalculator.formatKelvin(10000), '10,000K');
      expect(CctCalculator.formatKelvin(25000), '20,000K');
      expect(CctCalculator.formatKelvin(900), '1,500K');
      expect(CctCalculator.formatTint(0.72), '+0.7');
      expect(CctCalculator.formatTint(-1.24), '-1.2');
      expect(CctCalculator.formatTint(0.02), '0.0');
      expect(CctCalculator.formatTint(-0.04), '0.0');
    });
  });

  group('MeterSmoother', () {
    test('smooths minor jitter, converges monotonically, and fast-snaps on large jumps', () {
      final smoother = MeterSmoother(alpha: 0.25);

      final first = smoother.push(kelvin: 5400, tintScale: 0.5, ev100: 10.0);
      expect(first.kelvin, closeTo(5400, 1.0));

      // Small jump is smoothed.
      final small = smoother.push(kelvin: 5600, tintScale: 0.7, ev100: 10.2);
      expect(small.kelvin, greaterThan(5400));
      expect(small.kelvin, lessThan(5600));

      // Monotonic convergence over 20 frames.
      var prev = small.kelvin;
      for (var i = 0; i < 20; i++) {
        final next = smoother.push(kelvin: 5600, tintScale: 0.7, ev100: 10.2);
        expect(next.kelvin, greaterThanOrEqualTo(prev - 0.01));
        prev = next.kelvin;
      }
      expect(prev, closeTo(5600, 5.0));

      // EV-only jump (> 1.5 EV) triggers fast snap.
      final evJump = smoother.push(kelvin: 5600, tintScale: 0.7, ev100: 12.0);
      expect(evJump.ev100, closeTo(12.0, 0.01));

      // Large CCT jump (> 45 mired) snaps immediately.
      final jump = smoother.push(kelvin: 3200, tintScale: -0.4, ev100: 12.0);
      expect(jump.kelvin, closeTo(3200, 1.0));

      // Disabled passthrough returns raw reading untouched.
      final passthrough = smoother.push(
        kelvin: 6400,
        tintScale: 1.5,
        ev100: 11.1,
        enabled: false,
      );
      expect(passthrough.kelvin, 6400.0);
      expect(passthrough.tintScale, 1.5);
      expect(passthrough.ev100, 11.1);

      // Reset clears history cleanly.
      smoother.reset();
      final afterReset = smoother.push(kelvin: 4100, tintScale: 0.0, ev100: 8.5);
      expect(afterReset.kelvin, closeTo(4100, 0.1));
    });
  });
}
