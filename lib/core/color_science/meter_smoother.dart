class SmoothedTelemetry {
  const SmoothedTelemetry({
    required this.kelvin,
    required this.tintScale,
    required this.ev100,
  });

  final double kelvin;
  final double tintScale;
  final double ev100;
}

/// Perceptually uniform EMA smoother operating in mired space for Kelvin,
/// with automatic fast-snap reset when panning onto a dramatically different light.
class MeterSmoother {
  MeterSmoother({this.alpha = 0.22});

  final double alpha;

  double? _mired;
  double? _tint;
  double? _ev100;

  void reset() {
    _mired = null;
    _tint = null;
    _ev100 = null;
  }

  SmoothedTelemetry push({
    required double kelvin,
    required double tintScale,
    required double ev100,
    bool enabled = true,
  }) {
    final safeK = kelvin.clamp(1500.0, 20000.0);
    final rawMired = 1e6 / safeK;

    if (!enabled || _mired == null || _tint == null || _ev100 == null) {
      _mired = rawMired;
      _tint = tintScale;
      _ev100 = ev100;
      return SmoothedTelemetry(
        kelvin: safeK,
        tintScale: tintScale,
        ev100: ev100,
      );
    }

    // Fast-snap reset when jumping between fixtures (e.g. window -> tungsten).
    if ((rawMired - _mired!).abs() > 45.0 || (ev100 - _ev100!).abs() > 1.5) {
      _mired = rawMired;
      _tint = tintScale;
      _ev100 = ev100;
      return SmoothedTelemetry(
        kelvin: safeK,
        tintScale: tintScale,
        ev100: ev100,
      );
    }

    _mired = _mired! + alpha * (rawMired - _mired!);
    _tint = _tint! + alpha * (tintScale - _tint!);
    _ev100 = _ev100! + alpha * (ev100 - _ev100!);

    return SmoothedTelemetry(
      kelvin: (1e6 / _mired!).clamp(1500.0, 20000.0),
      tintScale: _tint!.clamp(-5.0, 5.0),
      ev100: _ev100!,
    );
  }
}
