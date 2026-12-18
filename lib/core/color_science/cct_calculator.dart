import 'dart:math' as math;

class ColorTemperatureReading {
  const ColorTemperatureReading({
    required this.kelvin,
    required this.duv,
    required this.tintScale,
  });

  /// Correlated colour temperature in Kelvin, clamped to [1500, 20000].
  final double kelvin;

  /// Signed distance to the Planckian locus in CIE 1960 UCS.
  /// Positive = above locus (green shift); negative = below locus (magenta).
  final double duv;

  /// CineTemp-compatible tint scale [-5.0, +5.0].
  /// Positive = Green (G+), negative = Magenta (M-).
  final double tintScale;
}

class _PlanckNode {
  const _PlanckNode(this.mired, this.u, this.v);
  final double mired;
  final double u;
  final double v;
}

/// Colour science conversions from linear RGB, Camera2 AWB gains,
/// and iOS AVFoundation temperature/tint into Kelvin and Duv/Tint.
abstract final class CctCalculator {
  static const double minKelvin = 1500.0;
  static const double maxKelvin = 20000.0;
  static const double _c2 = 1.4388e-2; // Planck second radiation constant (m*K)

  // Standard sRGB (D65) -> CIE XYZ (2-degree) matrix.
  static const List<double> _srgbToXyz = <double>[
    0.4124564, 0.3575761, 0.1804375,
    0.2126729, 0.7151522, 0.0721750,
    0.0193339, 0.1191920, 0.9503041,
  ];

  // Precomputed Planckian locus in CIE 1960 UCS from 50 mired (20,000K) to
  // 667 mired (~1,500K) at 10-mired spacing using CIE 1931 2-deg analytic CMFs.
  static final List<_PlanckNode> _planckTable = _buildPlanckTable();

  static List<_PlanckNode> _buildPlanckTable() {
    final nodes = <_PlanckNode>[];
    for (var mired = 40.0; mired <= 700.0; mired += 10.0) {
      final t = 1e6 / mired;
      final uv = _planckianUv(t);
      nodes.add(_PlanckNode(mired, uv.$1, uv.$2));
    }
    return nodes;
  }

  // Wyman, Sloan & Shirley (2013) multi-lobe Gaussian approximation to
  // CIE 1931 2-degree colour matching functions (nanometres).
  static (double, double, double) _cie1931Cmf(double lambdaNm) {
    final t1 = (lambdaNm - 442.0) * (lambdaNm < 442.0 ? 0.0624 : 0.0374);
    final t2 = (lambdaNm - 599.8) * (lambdaNm < 599.8 ? 0.0264 : 0.0323);
    final t3 = (lambdaNm - 501.1) * (lambdaNm < 501.1 ? 0.0490 : 0.0382);
    final x = 0.362 * math.exp(-0.5 * t1 * t1) +
        1.056 * math.exp(-0.5 * t2 * t2) -
        0.065 * math.exp(-0.5 * t3 * t3);

    final y1 = (lambdaNm - 568.8) * (lambdaNm < 568.8 ? 0.0213 : 0.0247);
    final y2 = (lambdaNm - 530.9) * (lambdaNm < 530.9 ? 0.0613 : 0.0322);
    final y = 0.821 * math.exp(-0.5 * y1 * y1) +
        0.286 * math.exp(-0.5 * y2 * y2);

    final z1 = (lambdaNm - 437.0) * (lambdaNm < 437.0 ? 0.0845 : 0.0278);
    final z2 = (lambdaNm - 459.0) * (lambdaNm < 459.0 ? 0.0385 : 0.0725);
    final z = 1.217 * math.exp(-0.5 * z1 * z1) +
        0.681 * math.exp(-0.5 * z2 * z2);

    return (x, y, z);
  }

  static (double, double) _planckianUv(double kelvin) {
    var bigX = 0.0;
    var bigY = 0.0;
    var bigZ = 0.0;
    for (var nm = 380; nm <= 780; nm += 5) {
      final lambdaM = nm * 1e-9;
      final exponent = _c2 / (lambdaM * kelvin);
      // Normalised spectral exitance (c1 cancels in chromaticity ratios).
      final spd = 1.0 / (math.pow(nm / 550.0, 5.0) * (math.exp(exponent) - 1.0));
      final (cx, cy, cz) = _cie1931Cmf(nm.toDouble());
      bigX += spd * cx;
      bigY += spd * cy;
      bigZ += spd * cz;
    }
    final denom = bigX + 15.0 * bigY + 3.0 * bigZ;
    if (denom <= 1e-12) {
      return (0.2, 0.3);
    }
    return ((4.0 * bigX) / denom, (6.0 * bigY) / denom);
  }

  /// Computes CCT and Duv from linear RGB using either a provided 3x3
  /// row-major RGB->XYZ matrix or the standard sRGB D65 -> XYZ matrix.
  static ColorTemperatureReading fromLinearRgb(
    double r,
    double g,
    double b, {
    List<double>? matrix3x3,
  }) {
    final safeR = r.isFinite && r > 0 ? r : 0.0001;
    final safeG = g.isFinite && g > 0 ? g : 0.0001;
    final safeB = b.isFinite && b > 0 ? b : 0.0001;
    final m = (matrix3x3 != null && matrix3x3.length == 9)
        ? matrix3x3
        : _srgbToXyz;

    final bigX = m[0] * safeR + m[1] * safeG + m[2] * safeB;
    final bigY = m[3] * safeR + m[4] * safeG + m[5] * safeB;
    final bigZ = m[6] * safeR + m[7] * safeG + m[8] * safeB;

    final denom = bigX + 15.0 * bigY + 3.0 * bigZ;
    if (denom <= 1e-9 || !denom.isFinite) {
      return const ColorTemperatureReading(
        kelvin: 5600.0,
        duv: 0.0,
        tintScale: 0.0,
      );
    }
    final u = (4.0 * bigX) / denom;
    final v = (6.0 * bigY) / denom;
    return fromCie1960Uv(u, v);
  }

  /// Computes exact CCT and signed Duv from CIE 1960 UCS (u, v) via
  /// Planckian locus closest-point search + parabolic interpolation (Ohno 2014).
  static ColorTemperatureReading fromCie1960Uv(double u, double v) {
    if (!u.isFinite || !v.isFinite) {
      return const ColorTemperatureReading(
        kelvin: 5600.0,
        duv: 0.0,
        tintScale: 0.0,
      );
    }

    var bestIdx = 0;
    var bestDistSq = double.infinity;
    for (var i = 0; i < _planckTable.length; i++) {
      final node = _planckTable[i];
      final du = u - node.u;
      final dv = v - node.v;
      final dSq = du * du + dv * dv;
      if (dSq < bestDistSq) {
        bestDistSq = dSq;
        bestIdx = i;
      }
    }

    // Parabolic refinement over adjacent mired nodes [bestIdx - 1, bestIdx, bestIdx + 1].
    double refinedMired = _planckTable[bestIdx].mired;
    if (bestIdx > 0 && bestIdx < _planckTable.length - 1) {
      final nPrev = _planckTable[bestIdx - 1];
      final nCurr = _planckTable[bestIdx];
      final nNext = _planckTable[bestIdx + 1];

      final dPrev = _dist(u, v, nPrev.u, nPrev.v);
      final dCurr = _dist(u, v, nCurr.u, nCurr.v);
      final dNext = _dist(u, v, nNext.u, nNext.v);

      final step = nNext.mired - nCurr.mired;
      final denom = 2.0 * (dPrev - 2.0 * dCurr + dNext);
      if (denom.abs() > 1e-12) {
        final offset = ((dPrev - dNext) / denom).clamp(-1.0, 1.0);
        refinedMired = nCurr.mired + offset * step;
      }
    }

    final kelvin = (1e6 / refinedMired).clamp(minKelvin, maxKelvin);
    final (uLocus, vLocus) = _planckianUv(kelvin);
    final dist = _dist(u, v, uLocus, vLocus);

    // Determine Duv sign via normal to the warmer-pointing locus tangent:
    // since u increases monotonically as T decreases, (-ty, tx) points toward +v (green).
    final (uWarm, vWarm) = _planckianUv((kelvin - 25.0).clamp(1200.0, 22000.0));
    final tx = uWarm - uLocus;
    final ty = vWarm - vLocus;
    final cross = tx * (v - vLocus) - ty * (u - uLocus);
    final signedDuv = cross >= 0 ? dist : -dist;

    // 0.004 Duv per tint unit puts fluorescent/green-shift sources cleanly
    // in the G+1.0 .. G+3.0 range and full scale at ±0.020 Duv.
    final tintScale = (signedDuv / 0.004).clamp(-5.0, 5.0);

    return ColorTemperatureReading(
      kelvin: kelvin,
      duv: signedDuv,
      tintScale: tintScale,
    );
  }

  static double _dist(double u1, double v1, double u2, double v2) {
    final du = u1 - u2;
    final dv = v1 - v2;
    return math.sqrt(du * du + dv * dv);
  }

  /// Computes Kelvin & Tint from Android Camera2 AWB `COLOR_CORRECTION_GAINS`.
  /// Camera gains multiply sensor RGB to neutralise the light source, so the
  /// illuminant's raw white point is proportional to the inverse gains.
  static ColorTemperatureReading fromCamera2Gains({
    required double rGain,
    required double gEvenGain,
    required double gOddGain,
    required double bGain,
    List<double>? colorTransform3x3,
  }) {
    final safeR = (rGain.isFinite && rGain > 0.05) ? rGain : 1.0;
    final gAvg = ((gEvenGain + gOddGain) * 0.5);
    final safeG = (gAvg.isFinite && gAvg > 0.05) ? gAvg : 1.0;
    final safeB = (bGain.isFinite && bGain > 0.05) ? bGain : 1.0;

    final invR = 1.0 / safeR;
    final invG = 1.0 / safeG;
    final invB = 1.0 / safeB;
    final peak = math.max(invR, math.max(invG, invB));

    // Camera2 COLOR_CORRECTION_TRANSFORM maps camera RGB -> sRGB; we convert
    // the white-balanced inverse gain into linear sRGB first if a valid 3x3
    // transform is present, then into CIE XYZ via the sRGB->XYZ matrix.
    var linR = invR / peak;
    var linG = invG / peak;
    var linB = invB / peak;

    if (colorTransform3x3 != null && colorTransform3x3.length == 9) {
      final m = colorTransform3x3;
      final tr = m[0] * linR + m[1] * linG + m[2] * linB;
      final tg = m[3] * linR + m[4] * linG + m[5] * linB;
      final tb = m[6] * linR + m[7] * linG + m[8] * linB;
      if (tr > 0 && tg > 0 && tb > 0 && tr.isFinite && tg.isFinite && tb.isFinite) {
        linR = tr;
        linG = tg;
        linB = tb;
      }
    } else {
      // Nominal Bayer D65 reference gains when COLOR_CORRECTION_TRANSFORM is absent.
      linR *= 1.85;
      linB *= 1.55;
    }

    return fromLinearRgb(linR, linG, linB);
  }

  /// Converts Apple AVFoundation `temperatureAndTintValues` into our reading.
  /// CRITICAL SIGN CONVENTION:
  /// AVFoundation `tint` is positive for Magenta and negative for Green
  /// (-150..+150). CineTemp's UI displays positive tint (+0.7) for Green (G+)
  /// and negative tint for Magenta (M-), so we negate `avTint`.
  static ColorTemperatureReading fromIosTemperatureAndTint({
    required double avTemperature,
    required double avTint,
  }) {
    final safeTemp =
        avTemperature.isFinite ? avTemperature.clamp(minKelvin, maxKelvin) : 5600.0;
    final safeAvTint = avTint.isFinite ? avTint : 0.0;
    final tintScale = (-safeAvTint / 30.0).clamp(-5.0, 5.0);
    final duv = tintScale * 0.004;
    return ColorTemperatureReading(
      kelvin: safeTemp,
      duv: duv,
      tintScale: tintScale,
    );
  }

  /// Rounds Kelvin to [roundingStep] and formats with thousands comma, e.g. `5,400K`.
  static String formatKelvin(double kelvin, {int roundingStep = 100}) {
    final step = roundingStep <= 0 ? 100 : roundingStep;
    final rounded = ((kelvin / step).round() * step)
        .clamp(minKelvin.toInt(), maxKelvin.toInt());
    final digits = rounded.toString();
    if (digits.length <= 3) return '${digits}K';
    final split = digits.length - 3;
    return '${digits.substring(0, split)},${digits.substring(split)}K';
  }

  /// Formats tint scale with explicit sign for non-zero values, e.g. `+0.7`, `-1.2`, `0.0`.
  static String formatTint(double tintScale) {
    final rounded = (tintScale * 10).round() / 10.0;
    if (rounded.abs() < 0.05) return '0.0';
    final sign = rounded > 0 ? '+' : '-';
    return '$sign${rounded.abs().toStringAsFixed(1)}';
  }
}
