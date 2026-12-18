import 'dart:convert';

enum SensorSource {
  iosAvFoundation,
  androidCamera2,
  androidPixelFallback,
  simulatorDemo;

  String get displayName {
    return switch (this) {
      SensorSource.iosAvFoundation => 'iOS AVFoundation AWB',
      SensorSource.androidCamera2 => 'Android Camera2 Gains',
      SensorSource.androidPixelFallback => 'Android Pixel Chromaticity',
      SensorSource.simulatorDemo => 'Studio Simulator',
    };
  }

  static SensorSource fromWire(String? raw) {
    return switch (raw) {
      'iosAvFoundation' => SensorSource.iosAvFoundation,
      'androidCamera2' => SensorSource.androidCamera2,
      'androidPixelFallback' => SensorSource.androidPixelFallback,
      _ => SensorSource.simulatorDemo,
    };
  }
}

enum CameraFacing {
  back,
  front;

  String get wire => name;

  CameraFacing get toggled =>
      this == CameraFacing.back ? CameraFacing.front : CameraFacing.back;
}

class RawTelemetryFrame {
  const RawTelemetryFrame({
    required this.kelvin,
    required this.tintScale,
    required this.duv,
    required this.ev100,
    required this.aperture,
    required this.exposureSeconds,
    required this.sensorIso,
    required this.zoomFactor,
    required this.minZoom,
    required this.maxZoom,
    required this.availableZoomPresets,
    required this.source,
    required this.timestampMs,
    this.exposureTargetOffset = 0.0,
    this.postRawBoost = 100,
    this.physicalCameraId,
    this.aeState,
    this.rGain,
    this.gGain,
    this.bGain,
  });

  final double kelvin;
  final double tintScale;
  final double duv;
  final double ev100;
  final double aperture;
  final double exposureSeconds;
  final double sensorIso;
  final double zoomFactor;
  final double minZoom;
  final double maxZoom;
  final List<double> availableZoomPresets;
  final SensorSource source;
  final int timestampMs;
  final double exposureTargetOffset;
  final int postRawBoost;
  final String? physicalCameraId;
  final String? aeState;
  final double? rGain;
  final double? gGain;
  final double? bGain;

  RawTelemetryFrame copyWith({
    double? kelvin,
    double? tintScale,
    double? duv,
    double? ev100,
    double? aperture,
    double? exposureSeconds,
    double? sensorIso,
    double? zoomFactor,
    double? minZoom,
    double? maxZoom,
    List<double>? availableZoomPresets,
    SensorSource? source,
    int? timestampMs,
    double? exposureTargetOffset,
    int? postRawBoost,
    String? physicalCameraId,
    String? aeState,
    double? rGain,
    double? gGain,
    double? bGain,
  }) {
    return RawTelemetryFrame(
      kelvin: kelvin ?? this.kelvin,
      tintScale: tintScale ?? this.tintScale,
      duv: duv ?? this.duv,
      ev100: ev100 ?? this.ev100,
      aperture: aperture ?? this.aperture,
      exposureSeconds: exposureSeconds ?? this.exposureSeconds,
      sensorIso: sensorIso ?? this.sensorIso,
      zoomFactor: zoomFactor ?? this.zoomFactor,
      minZoom: minZoom ?? this.minZoom,
      maxZoom: maxZoom ?? this.maxZoom,
      availableZoomPresets: availableZoomPresets ?? this.availableZoomPresets,
      source: source ?? this.source,
      timestampMs: timestampMs ?? this.timestampMs,
      exposureTargetOffset: exposureTargetOffset ?? this.exposureTargetOffset,
      postRawBoost: postRawBoost ?? this.postRawBoost,
      physicalCameraId: physicalCameraId ?? this.physicalCameraId,
      aeState: aeState ?? this.aeState,
      rGain: rGain ?? this.rGain,
      gGain: gGain ?? this.gGain,
      bGain: bGain ?? this.bGain,
    );
  }
}

class LensCalibrationOffset {
  const LensCalibrationOffset({
    this.kelvinOffset = 0,
    this.tintOffset = 0.0,
    this.evOffset = 0.0,
  });

  final int kelvinOffset;
  final double tintOffset;
  final double evOffset;

  bool get hasOffset =>
      kelvinOffset != 0 || tintOffset.abs() > 0.001 || evOffset.abs() > 0.001;

  LensCalibrationOffset copyWith({
    int? kelvinOffset,
    double? tintOffset,
    double? evOffset,
  }) {
    return LensCalibrationOffset(
      kelvinOffset: (kelvinOffset ?? this.kelvinOffset).clamp(-1000, 1000),
      tintOffset: (tintOffset ?? this.tintOffset).clamp(-2.5, 2.5),
      evOffset: (evOffset ?? this.evOffset).clamp(-4.0, 4.0),
    );
  }

  Map<String, dynamic> toJson() => {
        'kelvinOffset': kelvinOffset,
        'tintOffset': tintOffset,
        'evOffset': evOffset,
      };

  factory LensCalibrationOffset.fromJson(Map<String, dynamic> json) {
    return LensCalibrationOffset(
      kelvinOffset: ((json['kelvinOffset'] as num?)?.toInt() ?? 0).clamp(-1000, 1000),
      tintOffset: ((json['tintOffset'] as num?)?.toDouble() ?? 0.0).clamp(-2.5, 2.5),
      evOffset: ((json['evOffset'] as num?)?.toDouble() ?? 0.0).clamp(-4.0, 4.0),
    );
  }
}

class CalibrationSettings {
  const CalibrationSettings({
    this.kelvinOffset = 0,
    this.tintOffset = 0.0,
    this.evOffset = 0.0,
    this.kelvinRoundingStep = 100,
    this.thirdStopNd = false,
    this.smoothingEnabled = true,
    this.useSimulatorMode = false,
    this.keepScreenAwake = true,
    this.lensOffsets = const <String, LensCalibrationOffset>{},
  });

  final int kelvinOffset;
  final double tintOffset;
  final double evOffset;
  final int kelvinRoundingStep;
  final bool thirdStopNd;
  final bool smoothingEnabled;
  final bool useSimulatorMode;
  final bool keepScreenAwake;
  final Map<String, LensCalibrationOffset> lensOffsets;

  bool get hasOffset =>
      kelvinOffset != 0 ||
      tintOffset.abs() > 0.001 ||
      evOffset.abs() > 0.001 ||
      lensOffsets.values.any((o) => o.hasOffset);

  LensCalibrationOffset offsetForLens(String? lensKey) {
    if (lensKey != null && lensOffsets.containsKey(lensKey)) {
      return lensOffsets[lensKey]!;
    }
    return LensCalibrationOffset(
      kelvinOffset: kelvinOffset,
      tintOffset: tintOffset,
      evOffset: evOffset,
    );
  }

  CalibrationSettings withLensOffset(
    String? lensKey,
    LensCalibrationOffset offset,
  ) {
    if (lensKey == null || lensKey.isEmpty) {
      return copyWith(
        kelvinOffset: offset.kelvinOffset,
        tintOffset: offset.tintOffset,
        evOffset: offset.evOffset,
      );
    }
    final next = Map<String, LensCalibrationOffset>.from(lensOffsets);
    if (offset.hasOffset) {
      next[lensKey] = offset;
    } else {
      next.remove(lensKey);
    }
    return copyWith(
      lensOffsets: Map<String, LensCalibrationOffset>.unmodifiable(next),
    );
  }

  CalibrationSettings copyWith({
    int? kelvinOffset,
    double? tintOffset,
    double? evOffset,
    int? kelvinRoundingStep,
    bool? thirdStopNd,
    bool? smoothingEnabled,
    bool? useSimulatorMode,
    bool? keepScreenAwake,
    Map<String, LensCalibrationOffset>? lensOffsets,
  }) {
    return CalibrationSettings(
      kelvinOffset: (kelvinOffset ?? this.kelvinOffset).clamp(-1000, 1000),
      tintOffset: (tintOffset ?? this.tintOffset).clamp(-2.5, 2.5),
      evOffset: (evOffset ?? this.evOffset).clamp(-4.0, 4.0),
      kelvinRoundingStep: kelvinRoundingStep ?? this.kelvinRoundingStep,
      thirdStopNd: thirdStopNd ?? this.thirdStopNd,
      smoothingEnabled: smoothingEnabled ?? this.smoothingEnabled,
      useSimulatorMode: useSimulatorMode ?? this.useSimulatorMode,
      keepScreenAwake: keepScreenAwake ?? this.keepScreenAwake,
      lensOffsets: lensOffsets ?? this.lensOffsets,
    );
  }

  Map<String, dynamic> toJson() => {
        'kelvinOffset': kelvinOffset,
        'tintOffset': tintOffset,
        'evOffset': evOffset,
        'kelvinRoundingStep': kelvinRoundingStep,
        'thirdStopNd': thirdStopNd,
        'smoothingEnabled': smoothingEnabled,
        'useSimulatorMode': useSimulatorMode,
        'keepScreenAwake': keepScreenAwake,
        if (lensOffsets.isNotEmpty)
          'lensOffsets': lensOffsets.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory CalibrationSettings.fromJson(Map<String, dynamic> json) {
    final parsedLensOffsets = <String, LensCalibrationOffset>{};
    final rawLensMap = json['lensOffsets'];
    if (rawLensMap is Map) {
      for (final entry in rawLensMap.entries) {
        final key = entry.key;
        final val = entry.value;
        if (key is String && val is Map) {
          parsedLensOffsets[key] =
              LensCalibrationOffset.fromJson(Map<String, dynamic>.from(val));
        }
      }
    }

    return CalibrationSettings(
      kelvinOffset: ((json['kelvinOffset'] as num?)?.toInt() ?? 0).clamp(-1000, 1000),
      tintOffset: ((json['tintOffset'] as num?)?.toDouble() ?? 0.0).clamp(-2.5, 2.5),
      evOffset: ((json['evOffset'] as num?)?.toDouble() ?? 0.0).clamp(-4.0, 4.0),
      kelvinRoundingStep: (json['kelvinRoundingStep'] as num?)?.toInt() ?? 100,
      thirdStopNd: json['thirdStopNd'] as bool? ?? false,
      smoothingEnabled: json['smoothingEnabled'] as bool? ?? true,
      useSimulatorMode: json['useSimulatorMode'] as bool? ?? false,
      keepScreenAwake: json['keepScreenAwake'] as bool? ?? true,
      lensOffsets: Map<String, LensCalibrationOffset>.unmodifiable(parsedLensOffsets),
    );
  }
}

class ShotReading {
  const ShotReading({
    required this.id,
    required this.capturedAtIso,
    required this.kelvin,
    required this.tintScale,
    required this.duv,
    required this.ev100,
    required this.ndLabel,
    required this.fps,
    required this.iso,
    required this.tStop,
    required this.shutterAngleDeg,
    required this.zoomFactor,
    required this.cameraFacing,
    this.note = '',
    this.snapshotPath,
    this.sensorAperture,
    this.sensorExposureSeconds,
    this.sensorIso,
    this.postRawBoost,
    this.exposureTargetOffset,
    this.physicalCameraId,
    this.rawEv100,
    this.sensorSource,
  });

  final String id;
  final String capturedAtIso;
  final double kelvin;
  final double tintScale;
  final double duv;
  final double ev100;
  final String ndLabel;
  final double fps;
  final int iso;
  final double tStop;
  final double shutterAngleDeg;
  final double zoomFactor;
  final String cameraFacing;
  final String note;
  final String? snapshotPath;
  final double? sensorAperture;
  final double? sensorExposureSeconds;
  final double? sensorIso;
  final int? postRawBoost;
  final double? exposureTargetOffset;
  final String? physicalCameraId;
  final double? rawEv100;
  final String? sensorSource;

  ShotReading copyWith({
    String? note,
    String? snapshotPath,
  }) {
    return ShotReading(
      id: id,
      capturedAtIso: capturedAtIso,
      kelvin: kelvin,
      tintScale: tintScale,
      duv: duv,
      ev100: ev100,
      ndLabel: ndLabel,
      fps: fps,
      iso: iso,
      tStop: tStop,
      shutterAngleDeg: shutterAngleDeg,
      zoomFactor: zoomFactor,
      cameraFacing: cameraFacing,
      note: note ?? this.note,
      snapshotPath: snapshotPath ?? this.snapshotPath,
      sensorAperture: sensorAperture,
      sensorExposureSeconds: sensorExposureSeconds,
      sensorIso: sensorIso,
      postRawBoost: postRawBoost,
      exposureTargetOffset: exposureTargetOffset,
      physicalCameraId: physicalCameraId,
      rawEv100: rawEv100,
      sensorSource: sensorSource,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'capturedAtIso': capturedAtIso,
        'kelvin': kelvin,
        'tintScale': tintScale,
        'duv': duv,
        'ev100': ev100,
        'ndLabel': ndLabel,
        'fps': fps,
        'iso': iso,
        'tStop': tStop,
        'shutterAngleDeg': shutterAngleDeg,
        'zoomFactor': zoomFactor,
        'cameraFacing': cameraFacing,
        'note': note,
        'snapshotPath': snapshotPath,
        if (sensorAperture != null) 'sensorAperture': sensorAperture,
        if (sensorExposureSeconds != null)
          'sensorExposureSeconds': sensorExposureSeconds,
        if (sensorIso != null) 'sensorIso': sensorIso,
        if (postRawBoost != null) 'postRawBoost': postRawBoost,
        if (exposureTargetOffset != null)
          'exposureTargetOffset': exposureTargetOffset,
        if (physicalCameraId != null) 'physicalCameraId': physicalCameraId,
        if (rawEv100 != null) 'rawEv100': rawEv100,
        if (sensorSource != null) 'sensorSource': sensorSource,
      };

  String toPrettyJson() => const JsonEncoder.withIndent('  ').convert(toJson());

  factory ShotReading.fromJson(Map<String, dynamic> json) {
    return ShotReading(
      id: json['id'] as String? ?? '',
      capturedAtIso: json['capturedAtIso'] as String? ?? '',
      kelvin: (json['kelvin'] as num?)?.toDouble() ?? 5600.0,
      tintScale: (json['tintScale'] as num?)?.toDouble() ?? 0.0,
      duv: (json['duv'] as num?)?.toDouble() ?? 0.0,
      ev100: (json['ev100'] as num?)?.toDouble() ?? 10.0,
      ndLabel: json['ndLabel'] as String? ?? 'ND 0 (0.0)',
      fps: (json['fps'] as num?)?.toDouble() ?? 23.98,
      iso: (json['iso'] as num?)?.toInt() ?? 800,
      tStop: (json['tStop'] as num?)?.toDouble() ?? 1.4,
      shutterAngleDeg: (json['shutterAngleDeg'] as num?)?.toDouble() ?? 180.0,
      zoomFactor: (json['zoomFactor'] as num?)?.toDouble() ?? 1.0,
      cameraFacing: json['cameraFacing'] as String? ?? 'back',
      note: json['note'] as String? ?? '',
      snapshotPath: json['snapshotPath'] as String?,
      sensorAperture: (json['sensorAperture'] as num?)?.toDouble(),
      sensorExposureSeconds:
          (json['sensorExposureSeconds'] as num?)?.toDouble(),
      sensorIso: (json['sensorIso'] as num?)?.toDouble(),
      postRawBoost: (json['postRawBoost'] as num?)?.toInt(),
      exposureTargetOffset:
          (json['exposureTargetOffset'] as num?)?.toDouble(),
      physicalCameraId: json['physicalCameraId'] as String?,
      rawEv100: (json['rawEv100'] as num?)?.toDouble(),
      sensorSource: json['sensorSource'] as String?,
    );
  }
}
