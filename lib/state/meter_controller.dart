import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/color_science/cct_calculator.dart';
import 'package:open_cine_meter/core/color_science/meter_smoother.dart';
import 'package:open_cine_meter/core/compare/compare_calculator.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/services/storage_service.dart';

enum ExposureParamField { fps, iso, tStop, shutterAngle }

enum CameraLifecycleState { initializing, live, permissionDenied, demoMode }

class MeterController extends ChangeNotifier {
  MeterController({
    CameraMeterChannel? channel,
    StorageService? storage,
    SimulatorSensor? simulator,
    this._forceDemoMode = false,
  })  : _channel = channel ?? CameraMeterChannel(),
        _storage = storage ??
            StorageService(channel: channel ?? CameraMeterChannel()),
        _simulator = simulator ?? SimulatorSensor() {
    _latestRaw = _simulator.currentFrame();
    _smoothedKelvin = _latestRaw.kelvin;
    _smoothedTint = _latestRaw.tintScale;
    _smoothedEv100 = _latestRaw.ev100;
  }

  final CameraMeterChannel _channel;
  final StorageService _storage;
  final SimulatorSensor _simulator;
  final MeterSmoother _smoother = MeterSmoother();
  final bool _forceDemoMode;

  /// Increments on every live sensor telemetry frame (~15 Hz) so only
  /// telemetry widgets rebuild instead of the entire viewfinder tree.
  final ValueNotifier<int> telemetryRevision = ValueNotifier<int>(0);

  StreamSubscription<RawTelemetryFrame>? _telemetrySub;
  bool _pausedFromLive = false;

  CameraLifecycleState _lifecycleState = CameraLifecycleState.initializing;
  String? _cameraError;
  String _deviceModel = 'Camera Sensor';

  late RawTelemetryFrame _latestRaw;
  double _smoothedKelvin = 5400.0;
  double _smoothedTint = 0.7;
  double _smoothedEv100 = 11.4;

  // Held (frozen) snapshot values when Hold mode is active.
  bool _isHeld = false;
  double? _heldKelvin;
  double? _heldTint;
  double? _heldEv100;

  // Quick Compare state.
  CompareReference? _compareRef;

  // Active camera controls.
  CameraFacing _facing = CameraFacing.back;
  double _zoomFactor = 1.0;
  double _minZoom = 1.0;
  double _maxZoom = 4.0;
  List<double> _zoomPresets = const <double>[1.0];
  Offset? _spotPoint;

  // Active inline exposure picker tray.
  ExposureParamField? _activeParamField;

  // Persisted settings & history.
  CalibrationSettings _calibration = const CalibrationSettings();
  CinemaExposureSettings _cinemaSettings = const CinemaExposureSettings();
  List<ShotReading> _history = const <ShotReading>[];

  // Getters
  CameraLifecycleState get lifecycleState => _lifecycleState;
  String? get cameraError => _cameraError;
  String get deviceModel => _deviceModel;
  bool get isDemoMode => _lifecycleState == CameraLifecycleState.demoMode;
  bool get spotSupportsAwb => Platform.isAndroid;
  bool get isHeld => _isHeld;
  bool get isComparing => _compareRef != null;
  CompareReference? get compareReference => _compareRef;
  CameraFacing get facing => _facing;
  double get zoomFactor => _zoomFactor;
  double get minZoom => _minZoom;
  double get maxZoom => _maxZoom;
  List<double> get zoomPresets => _zoomPresets;
  Offset? get spotPoint => _spotPoint;
  ExposureParamField? get activeParamField => _activeParamField;
  CalibrationSettings get calibration => _calibration;
  CinemaExposureSettings get cinemaSettings => _cinemaSettings;
  List<ShotReading> get history => _history;
  RawTelemetryFrame get latestRaw => _latestRaw;
  DemoLightingPreset get activeDemoPreset => _simulator.activePreset;

  String? get activeLensKey {
    if (isDemoMode) return null;
    final physId = _latestRaw.physicalCameraId;
    if (physId != null && physId.isNotEmpty) {
      return '${_facing.wire}:$physId';
    }
    return '${_facing.wire}:default';
  }

  String get activeLensLabel {
    if (isDemoMode) return 'Studio Simulator';
    final prefix = _facing == CameraFacing.front ? 'Front' : 'Back';
    final physId = _latestRaw.physicalCameraId;
    if (physId != null && physId.isNotEmpty) {
      return '$prefix • $physId ($formattedZoom)';
    }
    return '$prefix Camera ($formattedZoom)';
  }

  LensCalibrationOffset get activeLensOffset =>
      _calibration.offsetForLens(activeLensKey);

  double get rawCurrentKelvin =>
      _isHeld ? (_heldKelvin ?? _smoothedKelvin) : _smoothedKelvin;

  double get rawCurrentTint =>
      _isHeld ? (_heldTint ?? _smoothedTint) : _smoothedTint;

  double get rawCurrentEv100 =>
      _isHeld ? (_heldEv100 ?? _smoothedEv100) : _smoothedEv100;

  double get displayedKelvin {
    return (rawCurrentKelvin + activeLensOffset.kelvinOffset)
        .clamp(CctCalculator.minKelvin, CctCalculator.maxKelvin);
  }

  double get displayedTint {
    return (rawCurrentTint + activeLensOffset.tintOffset).clamp(-5.0, 5.0);
  }

  double get displayedEv100 {
    return rawCurrentEv100 + activeLensOffset.evOffset;
  }

  String get formattedKelvin => CctCalculator.formatKelvin(
        displayedKelvin,
        roundingStep: _calibration.kelvinRoundingStep,
      );

  String get formattedTint => CctCalculator.formatTint(displayedTint);

  NdRecommendation get ndRecommendation => NdCalculator.computeNd(
        sceneEv100: displayedEv100,
        settings: _cinemaSettings,
        thirdStops: _calibration.thirdStopNd,
      );

  CompareResult? get compareResult {
    final ref = _compareRef;
    if (ref == null) return null;
    return CompareCalculator.compare(
      reference: ref,
      liveKelvin: displayedKelvin,
      liveTintScale: displayedTint,
      liveEv100: displayedEv100,
    );
  }

  String get formattedZoom {
    if ((_zoomFactor - _zoomFactor.round()).abs() < 0.08) {
      return '${_zoomFactor.round()}x';
    }
    return '${_zoomFactor.toStringAsFixed(1)}x';
  }

  Future<void> initialize() async {
    final persisted = await _storage.loadAll();
    _calibration = persisted.calibration;
    _cinemaSettings = persisted.cinemaSettings;
    _history = persisted.history;
    await _channel.setKeepScreenOn(_calibration.keepScreenAwake);

    if (_forceDemoMode || _calibration.useSimulatorMode) {
      _activateDemoMode();
      return;
    }

    await _startHardwareCamera();
  }

  Future<void> handleAppPaused() async {
    await _channel.setKeepScreenOn(false);
    if (isDemoMode) {
      _simulator.stop();
      return;
    }
    if (_lifecycleState == CameraLifecycleState.live) {
      _pausedFromLive = true;
      await _telemetrySub?.cancel();
      _telemetrySub = null;
      await _channel.stopCamera();
    }
  }

  Future<void> handleAppResumed() async {
    await _channel.setKeepScreenOn(_calibration.keepScreenAwake);
    if (isDemoMode) {
      _simulator.start(_onRawFrame);
      return;
    }
    if (_pausedFromLive || _lifecycleState == CameraLifecycleState.permissionDenied) {
      _pausedFromLive = false;
      await _startHardwareCamera();
    }
  }

  Future<void> _startHardwareCamera() async {
    _simulator.stop();
    _lifecycleState = CameraLifecycleState.initializing;
    _cameraError = null;
    notifyListeners();

    final start = await _channel.startCamera(facing: _facing);
    _deviceModel = start.deviceModel;
    _zoomPresets = start.availableZoomPresets;
    _minZoom = start.minZoom;
    _maxZoom = start.maxZoom;

    if (start.isSimulator) {
      _activateDemoMode();
      return;
    }

    if (!start.authorized) {
      _lifecycleState = CameraLifecycleState.permissionDenied;
      _cameraError = start.errorMessage ??
          'Camera access is required to measure colour temperature and exposure.';
      notifyListeners();
      return;
    }

    _lifecycleState = CameraLifecycleState.live;
    _zoomFactor = _zoomPresets.contains(1.0) ? 1.0 : _zoomPresets.first;
    _smoother.reset();

    await _telemetrySub?.cancel();
    _telemetrySub = _channel.telemetryStream().listen(_onRawFrame);
    notifyListeners();
  }

  void _activateDemoMode() {
    _telemetrySub?.cancel();
    _telemetrySub = null;
    _lifecycleState = CameraLifecycleState.demoMode;
    _zoomPresets = const <double>[0.5, 1.0, 2.0, 3.0];
    _minZoom = 0.5;
    _maxZoom = 6.0;
    _zoomFactor = 1.0;
    _deviceModel = 'Studio Simulator';
    _smoother.reset();
    _simulator.start(_onRawFrame);
    notifyListeners();
  }

  void _onRawFrame(RawTelemetryFrame frame) {
    _latestRaw = frame;
    final smoothed = _smoother.push(
      kelvin: frame.kelvin,
      tintScale: frame.tintScale,
      ev100: frame.ev100,
      enabled: _calibration.smoothingEnabled,
    );
    _smoothedKelvin = smoothed.kelvin;
    _smoothedTint = smoothed.tintScale;
    _smoothedEv100 = smoothed.ev100;
    telemetryRevision.value++;
  }

  Future<void> setDemoModeEnabled(bool enabled) async {
    _calibration = _calibration.copyWith(useSimulatorMode: enabled);
    await _storage.saveCalibration(_calibration);
    if (enabled) {
      await _channel.stopCamera();
      _activateDemoMode();
    } else {
      await _startHardwareCamera();
    }
  }

  void selectDemoPreset(DemoLightingPreset preset) {
    _simulator.selectPreset(preset);
    _smoother.reset();
    _onRawFrame(_simulator.currentFrame());
    notifyListeners();
  }

  Future<void> retryCameraPermission() async {
    await _startHardwareCamera();
  }

  Future<void> openSystemSettings() async {
    await _channel.openAppSettings();
  }

  void toggleHold() {
    HapticFeedback.selectionClick();
    if (_isHeld) {
      _isHeld = false;
      _heldKelvin = null;
      _heldTint = null;
      _heldEv100 = null;
    } else {
      _isHeld = true;
      _heldKelvin = _smoothedKelvin;
      _heldTint = _smoothedTint;
      _heldEv100 = _smoothedEv100;
    }
    notifyListeners();
  }

  void toggleQuickCompare() {
    HapticFeedback.lightImpact();
    if (_compareRef != null) {
      _compareRef = null;
    } else {
      _compareRef = CompareReference(
        kelvin: displayedKelvin,
        tintScale: displayedTint,
        ev100: displayedEv100,
      );
    }
    notifyListeners();
  }

  void swapCompareReference() {
    HapticFeedback.selectionClick();
    _compareRef = CompareReference(
      kelvin: displayedKelvin,
      tintScale: displayedTint,
      ev100: displayedEv100,
    );
    notifyListeners();
  }

  void loadShotAsCompareRef(ShotReading shot) {
    _compareRef = CompareReference(
      kelvin: shot.kelvin,
      tintScale: shot.tintScale,
      ev100: shot.ev100,
      label: shot.note.isNotEmpty ? shot.note : 'SHOT',
    );
    notifyListeners();
  }

  void clearCompare() {
    _compareRef = null;
    notifyListeners();
  }

  Future<ShotReading> captureShot({String note = ''}) async {
    HapticFeedback.mediumImpact();
    String? snapshotPath;
    if (!isDemoMode && _lifecycleState == CameraLifecycleState.live) {
      snapshotPath = await _channel.captureSnapshot();
    }

    final nd = ndRecommendation;
    final reading = ShotReading(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      capturedAtIso: DateTime.now().toIso8601String(),
      kelvin: displayedKelvin,
      tintScale: displayedTint,
      duv: displayedTint * 0.004,
      ev100: displayedEv100,
      ndLabel: nd.formattedLabel,
      fps: _cinemaSettings.fps,
      iso: _cinemaSettings.iso,
      tStop: _cinemaSettings.tStop,
      shutterAngleDeg: _cinemaSettings.shutterAngleDeg,
      zoomFactor: _zoomFactor,
      cameraFacing: _facing.wire,
      note: note,
      snapshotPath: snapshotPath,
      sensorAperture: _latestRaw.aperture,
      sensorExposureSeconds: _latestRaw.exposureSeconds,
      sensorIso: _latestRaw.sensorIso,
      postRawBoost: _latestRaw.postRawBoost,
      exposureTargetOffset: _latestRaw.exposureTargetOffset,
      physicalCameraId: _latestRaw.physicalCameraId,
      rawEv100: _latestRaw.ev100,
      sensorSource: _latestRaw.source.name,
    );

    _history = <ShotReading>[reading, ..._history];
    await _storage.saveHistory(_history);
    notifyListeners();
    return reading;
  }

  Future<void> updateShotNote(String id, String note) async {
    _history = _history
        .map((s) => s.id == id ? s.copyWith(note: note) : s)
        .toList();
    await _storage.saveHistory(_history);
    notifyListeners();
  }

  Future<void> deleteShot(String id) async {
    final target = _history.where((s) => s.id == id).firstOrNull;
    if (target?.snapshotPath != null) {
      try {
        final file = File(target!.snapshotPath!);
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
    _history = _history.where((s) => s.id != id).toList();
    await _storage.saveHistory(_history);
    notifyListeners();
  }

  Future<void> clearAllHistory() async {
    for (final shot in _history) {
      if (shot.snapshotPath != null) {
        try {
          final file = File(shot.snapshotPath!);
          if (await file.exists()) await file.delete();
        } catch (_) {}
      }
    }
    _history = const <ShotReading>[];
    await _storage.saveHistory(_history);
    notifyListeners();
  }

  Future<void> cycleZoom() async {
    HapticFeedback.selectionClick();
    if (_zoomPresets.isEmpty) return;
    var nextIndex = 0;
    for (var i = 0; i < _zoomPresets.length; i++) {
      if ((_zoomPresets[i] - _zoomFactor).abs() < 0.12) {
        nextIndex = (i + 1) % _zoomPresets.length;
        break;
      }
    }
    await setZoom(_zoomPresets[nextIndex]);
  }

  Future<void> setZoom(double targetZoom) async {
    final clamped = targetZoom.clamp(_minZoom, _maxZoom);
    if (isDemoMode) {
      _zoomFactor = clamped;
      _simulator.setZoom(clamped);
      notifyListeners();
      return;
    }
    final actual = await _channel.setZoom(clamped);
    _zoomFactor = actual;
    notifyListeners();
  }

  Future<void> flipCamera() async {
    HapticFeedback.selectionClick();
    _facing = _facing.toggled;
    _spotPoint = null;
    _smoother.reset();

    if (isDemoMode) {
      _zoomPresets = _facing == CameraFacing.front
          ? const <double>[1.0]
          : const <double>[0.5, 1.0, 2.0, 3.0];
      _zoomFactor = 1.0;
      notifyListeners();
      return;
    }

    final result = await _channel.setCameraFacing(_facing);
    _zoomPresets = result.availableZoomPresets;
    _minZoom = result.minZoom;
    _maxZoom = result.maxZoom;
    _zoomFactor = _zoomPresets.contains(1.0) ? 1.0 : _zoomPresets.first;
    notifyListeners();
  }

  Future<void> setSpotPoint(Offset normalized) async {
    HapticFeedback.selectionClick();
    final clamped = Offset(
      normalized.dx.clamp(0.05, 0.95),
      normalized.dy.clamp(0.05, 0.95),
    );
    _spotPoint = clamped;
    if (!isDemoMode) {
      await _channel.setSpotPoint(clamped.dx, clamped.dy);
    }
    notifyListeners();
  }

  Future<void> clearSpotPoint() async {
    _spotPoint = null;
    if (!isDemoMode) {
      await _channel.clearSpotPoint();
    }
    notifyListeners();
  }

  void toggleParamField(ExposureParamField field) {
    HapticFeedback.selectionClick();
    _activeParamField = _activeParamField == field ? null : field;
    notifyListeners();
  }

  void closeParamTray() {
    if (_activeParamField != null) {
      _activeParamField = null;
      notifyListeners();
    }
  }

  Future<void> updateCinemaSettings(CinemaExposureSettings next) async {
    HapticFeedback.selectionClick();
    _cinemaSettings = next;
    await _storage.saveCinemaSettings(next);
    notifyListeners();
  }

  Future<void> updateCalibration(CalibrationSettings next) async {
    final wakeChanged = next.keepScreenAwake != _calibration.keepScreenAwake;
    _calibration = next;
    await _storage.saveCalibration(next);
    if (wakeChanged) {
      await _channel.setKeepScreenOn(next.keepScreenAwake);
    }
    notifyListeners();
  }

  Future<void> updateActiveLensOffset(LensCalibrationOffset next) async {
    await updateCalibration(_calibration.withLensOffset(activeLensKey, next));
  }

  Future<void> resetActiveLensCalibration() async {
    HapticFeedback.selectionClick();
    var next = _calibration.withLensOffset(
      activeLensKey,
      const LensCalibrationOffset(),
    );
    if (next.offsetForLens(activeLensKey).hasOffset) {
      next = next.copyWith(kelvinOffset: 0, tintOffset: 0.0, evOffset: 0.0);
    }
    await updateCalibration(next);
  }

  Future<LensCalibrationOffset> matchReferenceCamera({
    double? refAperture,
    double? refShutterSeconds,
    int? refIso,
    double? refKelvin,
    double? refTint,
  }) async {
    var next = activeLensOffset;
    if (refAperture != null && refShutterSeconds != null && refIso != null) {
      final targetEv = NdCalculator.computeEv100(
        apertureFNumber: refAperture,
        exposureSeconds: refShutterSeconds,
        iso: refIso.toDouble(),
      );
      final deltaEv = ((targetEv - rawCurrentEv100) * 10.0).round() / 10.0;
      next = next.copyWith(evOffset: deltaEv);
    }
    if (refKelvin != null) {
      final deltaK = ((refKelvin - rawCurrentKelvin) / 10.0).round() * 10;
      next = next.copyWith(kelvinOffset: deltaK);
    }
    if (refTint != null) {
      final deltaTint = ((refTint - rawCurrentTint) * 10.0).round() / 10.0;
      next = next.copyWith(tintOffset: deltaTint);
    }
    HapticFeedback.mediumImpact();
    await updateActiveLensOffset(next);
    return activeLensOffset;
  }

  Future<void> resetCalibration() async {
    HapticFeedback.selectionClick();
    _calibration = CalibrationSettings(
      kelvinRoundingStep: _calibration.kelvinRoundingStep,
      thirdStopNd: _calibration.thirdStopNd,
      smoothingEnabled: _calibration.smoothingEnabled,
      useSimulatorMode: _calibration.useSimulatorMode,
      keepScreenAwake: _calibration.keepScreenAwake,
    );
    await _storage.saveCalibration(_calibration);
    notifyListeners();
  }

  @override
  void dispose() {
    _telemetrySub?.cancel();
    _simulator.stop();
    _channel.setKeepScreenOn(false);
    _channel.stopCamera();
    telemetryRevision.dispose();
    super.dispose();
  }
}
