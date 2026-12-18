import 'dart:convert';
import 'dart:io';

import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';

class PersistedAppState {
  const PersistedAppState({
    required this.calibration,
    required this.cinemaSettings,
    required this.history,
  });

  final CalibrationSettings calibration;
  final CinemaExposureSettings cinemaSettings;
  final List<ShotReading> history;
}

/// Offline JSON persistence backed by the native app documents directory,
/// with automatic in-memory fallback for widget/unit tests.
class StorageService {
  StorageService({this._channel});

  final CameraMeterChannel? _channel;
  Directory? _dir;
  bool _initialized = false;

  PersistedAppState _memoryCache = const PersistedAppState(
    calibration: CalibrationSettings(),
    cinemaSettings: CinemaExposureSettings(),
    history: <ShotReading>[],
  );

  Future<void> _ensureInitialized() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final path = await _channel?.getDocumentsPath();
      if (path != null && path.isNotEmpty) {
        final dir = Directory(path);
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        _dir = dir;
      }
    } catch (_) {
      _dir = null;
    }
  }

  Future<PersistedAppState> loadAll() async {
    await _ensureInitialized();
    final dir = _dir;
    if (dir == null) return _memoryCache;

    var calibration = const CalibrationSettings();
    var cinema = const CinemaExposureSettings();
    var history = <ShotReading>[];

    try {
      final calFile = File('${dir.path}/calibration.json');
      if (await calFile.exists()) {
        final raw = jsonDecode(await calFile.readAsString());
        if (raw is Map<String, dynamic>) {
          calibration = CalibrationSettings.fromJson(raw);
        }
      }
    } catch (_) {}

    try {
      final cinemaFile = File('${dir.path}/cinema_settings.json');
      if (await cinemaFile.exists()) {
        final raw = jsonDecode(await cinemaFile.readAsString());
        if (raw is Map<String, dynamic>) {
          cinema = CinemaExposureSettings.fromJson(raw);
        }
      }
    } catch (_) {}

    try {
      final histFile = File('${dir.path}/shot_history.json');
      if (await histFile.exists()) {
        final raw = jsonDecode(await histFile.readAsString());
        if (raw is List) {
          history = raw
              .whereType<Map<String, dynamic>>()
              .map(ShotReading.fromJson)
              .map(
                (shot) => shot.copyWith(
                  snapshotPath: _resolveSnapshotPath(shot.snapshotPath, dir.path),
                ),
              )
              .toList();
        }
      }
    } catch (_) {}

    _memoryCache = PersistedAppState(
      calibration: calibration,
      cinemaSettings: cinema,
      history: history,
    );
    return _memoryCache;
  }

  Future<void> saveCalibration(CalibrationSettings settings) async {
    _memoryCache = PersistedAppState(
      calibration: settings,
      cinemaSettings: _memoryCache.cinemaSettings,
      history: _memoryCache.history,
    );
    await _ensureInitialized();
    final dir = _dir;
    if (dir == null) return;
    try {
      await File('${dir.path}/calibration.json')
          .writeAsString(jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  Future<void> saveCinemaSettings(CinemaExposureSettings settings) async {
    _memoryCache = PersistedAppState(
      calibration: _memoryCache.calibration,
      cinemaSettings: settings,
      history: _memoryCache.history,
    );
    await _ensureInitialized();
    final dir = _dir;
    if (dir == null) return;
    try {
      await File('${dir.path}/cinema_settings.json')
          .writeAsString(jsonEncode(settings.toJson()));
    } catch (_) {}
  }

  Future<void> saveHistory(List<ShotReading> history) async {
    _memoryCache = PersistedAppState(
      calibration: _memoryCache.calibration,
      cinemaSettings: _memoryCache.cinemaSettings,
      history: List<ShotReading>.unmodifiable(history),
    );
    await _ensureInitialized();
    final dir = _dir;
    if (dir == null) return;
    try {
      final payload = history
          .map(
            (s) => s
                .copyWith(snapshotPath: _toRelativeSnapshotPath(s.snapshotPath))
                .toJson(),
          )
          .toList();
      await File('${dir.path}/shot_history.json')
          .writeAsString(jsonEncode(payload));
    } catch (_) {}
  }

  static String? _toRelativeSnapshotPath(String? path) {
    if (path == null || path.isEmpty) return path;
    if (path.startsWith('snapshots/')) return path;
    const marker = '/snapshots/';
    final idx = path.lastIndexOf(marker);
    if (idx >= 0) {
      return 'snapshots/${path.substring(idx + marker.length)}';
    }
    return path;
  }

  static String? _resolveSnapshotPath(String? storedPath, String docsDirPath) {
    if (storedPath == null || storedPath.isEmpty) return storedPath;
    if (storedPath.startsWith('snapshots/')) {
      return '$docsDirPath/$storedPath';
    }
    const marker = '/snapshots/';
    final idx = storedPath.lastIndexOf(marker);
    if (idx >= 0) {
      return '$docsDirPath/snapshots/${storedPath.substring(idx + marker.length)}';
    }
    return storedPath;
  }
}
