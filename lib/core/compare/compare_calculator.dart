class CompareReference {
  const CompareReference({
    required this.kelvin,
    required this.tintScale,
    required this.ev100,
    this.label = 'REF',
  });

  final double kelvin;
  final double tintScale;
  final double ev100;
  final String label;
}

class CompareResult {
  const CompareResult({
    required this.deltaKelvin,
    required this.deltaMired,
    required this.deltaTint,
    required this.deltaStops,
    required this.matchSummary,
  });

  final double deltaKelvin;
  final double deltaMired;
  final double deltaTint;
  final double deltaStops;
  final String matchSummary;
}

abstract final class CompareCalculator {
  static CompareResult compare({
    required CompareReference reference,
    required double liveKelvin,
    required double liveTintScale,
    required double liveEv100,
  }) {
    final dk = liveKelvin - reference.kelvin;
    final dm = (1e6 / liveKelvin.clamp(1500.0, 20000.0)) -
        (1e6 / reference.kelvin.clamp(1500.0, 20000.0));
    final dt = liveTintScale - reference.tintScale;
    final dEv = liveEv100 - reference.ev100;

    final kRound = (dk / 50).round() * 50;
    final kText = kRound == 0
        ? '0K match'
        : kRound > 0
            ? '+${kRound}K cooler'
            : '${kRound}K warmer';

    final tintRounded = (dt * 10).round() / 10.0;
    final tintText = tintRounded.abs() < 0.05
        ? 'Tint 0.0'
        : tintRounded > 0
            ? 'G+${tintRounded.toStringAsFixed(1)}'
            : 'M-${tintRounded.abs().toStringAsFixed(1)}';

    final evRounded = (dEv * 10).round() / 10.0;
    final evSign = evRounded >= 0 ? '+' : '';
    final evText = '$evSign${evRounded.toStringAsFixed(1)} EV';

    return CompareResult(
      deltaKelvin: dk,
      deltaMired: dm,
      deltaTint: dt,
      deltaStops: dEv,
      matchSummary: '$kText  •  $tintText  •  $evText',
    );
  }
}
