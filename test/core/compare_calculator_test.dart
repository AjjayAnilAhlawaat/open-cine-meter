import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/core/compare/compare_calculator.dart';

void main() {
  group('CompareCalculator', () {
    test('computes Kelvin, Mired, Tint, and EV deltas accurately', () {
      const ref = CompareReference(
        kelvin: 5400.0,
        tintScale: 0.5,
        ev100: 11.4,
      );

      final result = CompareCalculator.compare(
        reference: ref,
        liveKelvin: 6300.0,
        liveTintScale: 1.4,
        liveEv100: 9.9,
      );

      expect(result.deltaKelvin, closeTo(900.0, 0.1));
      expect(result.deltaMired, lessThan(0)); // cooler => lower mired
      expect(result.deltaTint, closeTo(0.9, 0.01));
      expect(result.deltaStops, closeTo(-1.5, 0.01));
      expect(result.matchSummary, contains('+900K cooler'));
      expect(result.matchSummary, contains('G+0.9'));
      expect(result.matchSummary, contains('-1.5 EV'));
    });

    test('reports warmer and magenta shift properly', () {
      const ref = CompareReference(
        kelvin: 5600.0,
        tintScale: 0.2,
        ev100: 9.0,
      );

      final result = CompareCalculator.compare(
        reference: ref,
        liveKelvin: 3200.0,
        liveTintScale: -0.8,
        liveEv100: 10.2,
      );

      expect(result.matchSummary, contains('-2400K warmer'));
      expect(result.matchSummary, contains('M-1.0'));
      expect(result.matchSummary, contains('+1.2 EV'));
    });
  });
}
