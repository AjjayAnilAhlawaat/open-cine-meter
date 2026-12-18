import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:open_cine_meter/core/color_science/cct_calculator.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';

class CameraStartResult {
  const CameraStartResult({
    required this.authorized,
    required this.isSimulator,
    required this.availableZoomPresets,
    required this.minZoom,
    required this.maxZoom,
    required this.deviceModel,
    this.errorMessage,
  });

  final bool authorized;
  final bool isSimulator;
  final List<double> availableZoomPresets;
  final double minZoom;
  final double maxZoom;
  final String deviceModel;
  final String? errorMessage;
}

/// Platform channel bridge to native Swift (AVFoundation) and Kotlin (Camera2).
class CameraMeterChannel {
  static const String viewType = 'open_cine_meter/camera_preview';
  static const MethodChannel _methods = MethodChannel('open_cine_meter/methods');
  static const EventChannel _telemetry = EventChannel('open_cine_meter/telemetry');

  bool get _isMobilePlatform => Platform.isIOS || Platform.isAndroid;

  Stream<RawTelemetryFrame>? _telemetryStream;

  Stream<RawTelemetryFrame> telemetryStream() {
    _telemetryStream ??= _telemetry
        .receiveBroadcastStream()
        .map((dynamic event) => parseTelemetryEvent(event))
        .where((frame) => frame != null)
        .cast<RawTelemetryFrame>();
    return _telemetryStream!;
  }

  Future<CameraStartResult> startCamera({required CameraFacing facing}) async {
    try {
      final result = await _methods.invokeMapMethod<String, dynamic>(
        'startCamera',
        <String, dynamic>{'facing': facing.wire},
      );
      if (result == null) {
        return const CameraStartResult(
          authorized: false,
          isSimulator: false,
          availableZoomPresets: <double>[1.0],
          minZoom: 1.0,
          maxZoom: 4.0,
          deviceModel: 'Unknown',
          errorMessage: 'No response from camera bridge',
        );
      }

      final rawZooms = (result['availableZooms'] as List<dynamic>?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          <double>[1.0];

      return CameraStartResult(
        authorized: result['authorized'] as bool? ?? false,
        isSimulator: result['simulator'] as bool? ?? false,
        availableZoomPresets: rawZooms.isEmpty ? <double>[1.0] : rawZooms,
        minZoom: (result['minZoom'] as num?)?.toDouble() ?? 1.0,
        maxZoom: (result['maxZoom'] as num?)?.toDouble() ?? 4.0,
        deviceModel: result['deviceModel'] as String? ?? 'Unknown',
        errorMessage: result['error'] as String?,
      );
    } on MissingPluginException {
      return const CameraStartResult(
        authorized: false,
        isSimulator: true,
        availableZoomPresets: <double>[0.5, 1.0, 2.0, 3.0],
        minZoom: 0.5,
        maxZoom: 8.0,
        deviceModel: 'Test / Desktop Host',
      );
    } catch (e) {
      return CameraStartResult(
        authorized: false,
        isSimulator: false,
        availableZoomPresets: const <double>[1.0],
        minZoom: 1.0,
        maxZoom: 4.0,
        deviceModel: 'Unknown',
        errorMessage: e.toString(),
      );
    }
  }

  Future<void> stopCamera() async {
    if (!_isMobilePlatform) return;
    try {
      await _methods.invokeMethod<void>('stopCamera');
    } catch (_) {}
  }

  Future<double> setZoom(double zoomFactor) async {
    try {
      final actual = await _methods.invokeMethod<num>(
        'setZoom',
        <String, dynamic>{'zoomFactor': zoomFactor},
      );
      return actual?.toDouble() ?? zoomFactor;
    } catch (_) {
      return zoomFactor;
    }
  }

  Future<CameraStartResult> setCameraFacing(CameraFacing facing) async {
    try {
      final result = await _methods.invokeMapMethod<String, dynamic>(
        'setCameraFacing',
        <String, dynamic>{'facing': facing.wire},
      );
      final rawZooms = (result?['availableZooms'] as List<dynamic>?)
              ?.map((e) => (e as num).toDouble())
              .toList() ??
          <double>[1.0];
      return CameraStartResult(
        authorized: result?['authorized'] as bool? ?? true,
        isSimulator: result?['simulator'] as bool? ?? false,
        availableZoomPresets: rawZooms.isEmpty ? <double>[1.0] : rawZooms,
        minZoom: (result?['minZoom'] as num?)?.toDouble() ?? 1.0,
        maxZoom: (result?['maxZoom'] as num?)?.toDouble() ?? 4.0,
        deviceModel: result?['deviceModel'] as String? ?? 'Unknown',
      );
    } catch (_) {
      return const CameraStartResult(
        authorized: true,
        isSimulator: false,
        availableZoomPresets: <double>[1.0],
        minZoom: 1.0,
        maxZoom: 4.0,
        deviceModel: 'Unknown',
      );
    }
  }

  Future<void> setSpotPoint(double x, double y) async {
    try {
      await _methods.invokeMethod<void>(
        'setSpotPoint',
        <String, dynamic>{'x': x.clamp(0.0, 1.0), 'y': y.clamp(0.0, 1.0)},
      );
    } catch (_) {}
  }

  Future<void> clearSpotPoint() async {
    try {
      await _methods.invokeMethod<void>('clearSpotPoint');
    } catch (_) {}
  }

  Future<String?> captureSnapshot() async {
    try {
      return await _methods.invokeMethod<String>('captureSnapshot');
    } catch (_) {
      return null;
    }
  }

  Future<String?> getDocumentsPath() async {
    try {
      return await _methods.invokeMethod<String>('getDocumentsPath');
    } catch (_) {
      return null;
    }
  }

  Future<void> openAppSettings() async {
    if (!_isMobilePlatform) return;
    try {
      await _methods.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }

  Future<void> setKeepScreenOn(bool enabled) async {
    if (!_isMobilePlatform) return;
    try {
      await _methods.invokeMethod<void>(
        'setKeepScreenOn',
        <String, dynamic>{'enabled': enabled},
      );
    } catch (_) {}
  }

  RawTelemetryFrame? parseTelemetryEvent(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    final source = SensorSource.fromWire(map['source'] as String?);
    final aperture = (map['aperture'] as num?)?.toDouble() ?? 1.8;
    final exposureSeconds =
        (map['exposureSeconds'] as num?)?.toDouble() ?? (1.0 / 60.0);
    final sensorIso = (map['iso'] as num?)?.toDouble() ?? 100.0;
    final zoom = (map['zoomFactor'] as num?)?.toDouble() ?? 1.0;
    final minZoom = (map['minZoom'] as num?)?.toDouble() ?? 1.0;
    final maxZoom = (map['maxZoom'] as num?)?.toDouble() ?? 4.0;
    final presets = (map['availableZooms'] as List<dynamic>?)
            ?.map((e) => (e as num).toDouble())
            .toList() ??
        const <double>[1.0];
    final timestampMs = (map['timestampMs'] as num?)?.toInt() ??
        DateTime.now().millisecondsSinceEpoch;

    final exposureTargetOffset =
        (map['exposureTargetOffset'] as num?)?.toDouble() ?? 0.0;
    final rawBoost = (map['postRawBoost'] as num?)?.toInt() ?? 100;
    final postRawBoost = rawBoost > 0 ? rawBoost : 100;
    final effectiveIso = sensorIso * (postRawBoost / 100.0);
    final physicalCameraId = map['physicalCameraId'] as String?;
    final aeState = map['aeState'] as String?;
    final rGain = (map['rGain'] as num?)?.toDouble();
    final bGain = (map['bGain'] as num?)?.toDouble();
    final gEven = (map['gEvenGain'] as num?)?.toDouble();
    final gOdd = (map['gOddGain'] as num?)?.toDouble();
    final double? gGain = (gEven != null && gOdd != null)
        ? (gEven + gOdd) * 0.5
        : (gEven ?? gOdd);

    final ev100 = (map['ev100'] as num?)?.toDouble() ??
        (NdCalculator.computeEv100(
              apertureFNumber: aperture,
              exposureSeconds: exposureSeconds,
              iso: effectiveIso,
            ) +
            exposureTargetOffset);

    late final ColorTemperatureReading cct;
    if (source == SensorSource.iosAvFoundation &&
        map['avTemperature'] != null &&
        map['avTint'] != null) {
      cct = CctCalculator.fromIosTemperatureAndTint(
        avTemperature: (map['avTemperature'] as num).toDouble(),
        avTint: (map['avTint'] as num).toDouble(),
      );
    } else if (source == SensorSource.androidCamera2 &&
        map['rGain'] != null &&
        map['bGain'] != null) {
      final cm1 = _parseMatrix(map['colorMatrix1']);
      if (cm1 != null) {
        cct = CctCalculator.fromCamera2DngGains(
          rGain: (map['rGain'] as num).toDouble(),
          gEvenGain: (map['gEvenGain'] as num?)?.toDouble() ?? 1.0,
          gOddGain: (map['gOddGain'] as num?)?.toDouble() ?? 1.0,
          bGain: (map['bGain'] as num).toDouble(),
          colorMatrix1: cm1,
          colorMatrix2: _parseMatrix(map['colorMatrix2']),
          calibrationMatrix1: _parseMatrix(map['calibrationMatrix1']),
          calibrationMatrix2: _parseMatrix(map['calibrationMatrix2']),
          refIlluminant1: (map['refIlluminant1'] as num?)?.toInt(),
          refIlluminant2: (map['refIlluminant2'] as num?)?.toInt(),
        );
      } else {
        final transform = _parseMatrix(map['colorTransform']);
        cct = CctCalculator.fromCamera2Gains(
          rGain: (map['rGain'] as num).toDouble(),
          gEvenGain: (map['gEvenGain'] as num?)?.toDouble() ?? 1.0,
          gOddGain: (map['gOddGain'] as num?)?.toDouble() ?? 1.0,
          bGain: (map['bGain'] as num).toDouble(),
          colorTransform3x3: transform,
        );
      }
    } else if (source == SensorSource.androidPixelFallback &&
        map['linR'] != null &&
        map['linG'] != null &&
        map['linB'] != null) {
      cct = CctCalculator.fromLinearRgb(
        (map['linR'] as num).toDouble(),
        (map['linG'] as num).toDouble(),
        (map['linB'] as num).toDouble(),
      );
    } else {
      final k = (map['kelvin'] as num?)?.toDouble() ?? 5600.0;
      final t = (map['tint'] as num?)?.toDouble() ?? 0.0;
      final duv = (map['duv'] as num?)?.toDouble() ?? (t * 0.004);
      cct = ColorTemperatureReading(kelvin: k, duv: duv, tintScale: t);
    }

    return RawTelemetryFrame(
      kelvin: cct.kelvin,
      tintScale: cct.tintScale,
      duv: cct.duv,
      ev100: ev100,
      aperture: aperture,
      exposureSeconds: exposureSeconds,
      sensorIso: sensorIso,
      zoomFactor: zoom,
      minZoom: minZoom,
      maxZoom: maxZoom,
      availableZoomPresets: presets,
      source: source,
      timestampMs: timestampMs,
      exposureTargetOffset: exposureTargetOffset,
      postRawBoost: postRawBoost,
      physicalCameraId: physicalCameraId,
      aeState: aeState,
      rGain: rGain,
      gGain: gGain,
      bGain: bGain,
    );
  }

  List<double>? _parseMatrix(dynamic raw) {
    if (raw is! List || raw.length != 9) return null;
    return raw.map((e) => (e as num).toDouble()).toList(growable: false);
  }
}
