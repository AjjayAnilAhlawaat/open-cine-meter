import 'dart:math' as math;

class CinemaExposureSettings {
  const CinemaExposureSettings({
    this.fps = 23.98,
    this.iso = 800,
    this.tStop = 1.4,
    this.shutterAngleDeg = 180.0,
  });

  final double fps;
  final int iso;
  final double tStop;
  final double shutterAngleDeg;

  static const List<double> fpsPresets = <double>[
    23.98,
    24.0,
    25.0,
    29.97,
    30.0,
    48.0,
    50.0,
    60.0,
    120.0,
  ];

  static const List<int> isoPresets = <int>[
    100,
    160,
    200,
    320,
    400,
    500,
    640,
    800,
    1000,
    1250,
    1600,
    2500,
    3200,
    6400,
    12800,
  ];

  static const List<double> tStopPresets = <double>[
    1.0,
    1.2,
    1.4,
    1.8,
    2.0,
    2.2,
    2.8,
    3.2,
    4.0,
    4.5,
    5.6,
    6.3,
    8.0,
    11.0,
    16.0,
    22.0,
  ];

  static const List<double> shutterAnglePresets = <double>[
    45.0,
    90.0,
    144.0,
    172.8,
    180.0,
    270.0,
    360.0,
  ];

  double get targetShutterSeconds => shutterAngleDeg / (360.0 * fps);

  String get formattedFps =>
      fps == fps.roundToDouble() ? fps.toStringAsFixed(0) : fps.toStringAsFixed(2);

  String get formattedTStop =>
      tStop == tStop.roundToDouble() ? tStop.toStringAsFixed(0) : tStop.toStringAsFixed(1);

  String get formattedShutterAngle => shutterAngleDeg == shutterAngleDeg.roundToDouble()
      ? '${shutterAngleDeg.toStringAsFixed(0)}°'
      : '${shutterAngleDeg.toStringAsFixed(1)}°';

  CinemaExposureSettings copyWith({
    double? fps,
    int? iso,
    double? tStop,
    double? shutterAngleDeg,
  }) {
    return CinemaExposureSettings(
      fps: fps ?? this.fps,
      iso: iso ?? this.iso,
      tStop: tStop ?? this.tStop,
      shutterAngleDeg: shutterAngleDeg ?? this.shutterAngleDeg,
    );
  }

  Map<String, dynamic> toJson() => {
        'fps': fps,
        'iso': iso,
        'tStop': tStop,
        'shutterAngleDeg': shutterAngleDeg,
      };

  factory CinemaExposureSettings.fromJson(Map<String, dynamic> json) {
    return CinemaExposureSettings(
      fps: (json['fps'] as num?)?.toDouble() ?? 23.98,
      iso: (json['iso'] as num?)?.toInt() ?? 800,
      tStop: (json['tStop'] as num?)?.toDouble() ?? 1.4,
      shutterAngleDeg: (json['shutterAngleDeg'] as num?)?.toDouble() ?? 180.0,
    );
  }
}

class NdRecommendation {
  const NdRecommendation({
    required this.sceneEv100,
    required this.targetEv100,
    required this.rawStopsDelta,
    required this.ndStops,
    required this.opticalDensity,
    required this.isUnderexposed,
    required this.underexposedStops,
    required this.formattedLabel,
  });

  final double sceneEv100;
  final double targetEv100;
  final double rawStopsDelta;
  final double ndStops;
  final double opticalDensity;
  final bool isUnderexposed;
  final double underexposedStops;
  final String formattedLabel;
}

abstract final class NdCalculator {
  static double _log2(double x) => math.log(x) / math.ln2;

  /// Computes standard scene EV at ISO 100 from aperture (N),
  /// shutter duration (t in seconds), and sensor ISO.
  static double computeEv100({
    required double apertureFNumber,
    required double exposureSeconds,
    required double iso,
  }) {
    final safeN = (apertureFNumber.isFinite && apertureFNumber > 0.5)
        ? apertureFNumber
        : 1.8;
    final safeT = (exposureSeconds.isFinite && exposureSeconds > 1e-6)
        ? exposureSeconds
        : (1.0 / 60.0);
    final safeIso = (iso.isFinite && iso >= 10.0) ? iso : 100.0;

    return _log2((safeN * safeN) / safeT) - _log2(safeIso / 100.0);
  }

  /// Computes recommended cinema ND filter stops and optical density (0.3/stop)
  /// to match [sceneEv100] with the cinema camera [settings].
  static NdRecommendation computeNd({
    required double sceneEv100,
    required CinemaExposureSettings settings,
    bool thirdStops = false,
  }) {
    final targetEv100 = computeEv100(
      apertureFNumber: settings.tStop,
      exposureSeconds: settings.targetShutterSeconds,
      iso: settings.iso.toDouble(),
    );

    final rawDelta = sceneEv100 - targetEv100;
    final isUnder = rawDelta < -0.5;
    final underStops = isUnder ? -rawDelta : 0.0;

    if (rawDelta <= 0.0) {
      return NdRecommendation(
        sceneEv100: sceneEv100,
        targetEv100: targetEv100,
        rawStopsDelta: rawDelta,
        ndStops: 0.0,
        opticalDensity: 0.0,
        isUnderexposed: isUnder,
        underexposedStops: underStops,
        formattedLabel: 'ND 0 (0.0)',
      );
    }

    if (thirdStops) {
      final roundedThirds = (rawDelta * 3.0).round() / 3.0;
      final density = roundedThirds * 0.3;
      final stopText = (roundedThirds - roundedThirds.round()).abs() < 0.05
          ? roundedThirds.round().toString()
          : roundedThirds.toStringAsFixed(1);
      return NdRecommendation(
        sceneEv100: sceneEv100,
        targetEv100: targetEv100,
        rawStopsDelta: rawDelta,
        ndStops: roundedThirds,
        opticalDensity: density,
        isUnderexposed: false,
        underexposedStops: 0.0,
        formattedLabel: 'ND $stopText (${density.toStringAsFixed(1)})',
      );
    }

    final wholeStops = rawDelta.round().toDouble();
    final density = wholeStops * 0.3;
    return NdRecommendation(
      sceneEv100: sceneEv100,
      targetEv100: targetEv100,
      rawStopsDelta: rawDelta,
      ndStops: wholeStops,
      opticalDensity: density,
      isUnderexposed: false,
      underexposedStops: 0.0,
      formattedLabel: 'ND ${wholeStops.toInt()} (${density.toStringAsFixed(1)})',
    );
  }
}
