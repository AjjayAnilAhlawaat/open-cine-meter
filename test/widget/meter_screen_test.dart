import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/main.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/services/storage_service.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/ui/widgets/parameter_picker_tray.dart';

class _DeniedPermissionChannel extends CameraMeterChannel {
  @override
  Future<CameraStartResult> startCamera({required CameraFacing facing}) async {
    return const CameraStartResult(
      authorized: false,
      isSimulator: false,
      availableZoomPresets: <double>[1.0],
      minZoom: 1.0,
      maxZoom: 4.0,
      deviceModel: 'iPhone 16 Pro',
      errorMessage: 'Camera permission denied in iOS Settings',
    );
  }
}

void main() {
  Future<MeterController> pumpApp(
    WidgetTester tester, {
    Size logicalSize = const Size(393, 852),
    double textScale = 1.0,
    bool forceDemoMode = true,
    CameraMeterChannel? channel,
  }) async {
    tester.view.physicalSize = logicalSize * 3.0;
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = MeterController(
      channel: channel,
      forceDemoMode: forceDemoMode,
      storage: StorageService(),
      simulator: SimulatorSensor(autoTick: false),
    );
    await controller.initialize();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(
          size: logicalSize,
          textScaler: TextScaler.linear(textScale),
        ),
        child: OpenCineMeterApp(controller: controller),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    return controller;
  }

  testWidgets('renders cleanly across SE, 16 Pro, and Pro Max with 1.25x Dynamic Type',
      (tester) async {
    for (final size in const <Size>[
      Size(375, 667), // iPhone SE (narrow + short)
      Size(393, 852), // iPhone 16 Pro
      Size(430, 932), // Pro Max
    ]) {
      await pumpApp(tester, logicalSize: size, textScale: 1.25);
      expect(find.byKey(const Key('hero_kelvin_text')), findsOneWidget);
      expect(find.byKey(const Key('nd_readout_text')), findsOneWidget);
      expect(find.byKey(const Key('capture_shutter_button')), findsOneWidget);
    }
  });

  testWidgets('exercises all 4 exposure parameter trays and closes cleanly',
      (tester) async {
    final controller = await pumpApp(tester);

    // FPS tray (scroll horizontally to '60')
    await tester.tap(find.byKey(const Key('param_fps')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('60'),
      120.0,
      scrollable: find.descendant(
        of: find.byType(ParameterPickerTray),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.text('60'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('60'));
    await tester.pumpAndSettle();
    expect(controller.cinemaSettings.fps, 60.0);

    // ISO tray
    await tester.tap(find.byKey(const Key('param_iso')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('200'));
    await tester.pumpAndSettle();
    expect(controller.cinemaSettings.iso, 200);

    // T-STOP tray (scroll horizontally to 'T2.8')
    await tester.tap(find.byKey(const Key('param_tstop')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('T2.8'),
      120.0,
      scrollable: find.descendant(
        of: find.byType(ParameterPickerTray),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.text('T2.8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('T2.8'));
    await tester.pumpAndSettle();
    expect(controller.cinemaSettings.tStop, 2.8);

    // Shutter Angle tray + close via X button
    await tester.tap(find.byKey(const Key('param_shutter')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('90°').last);
    await tester.pumpAndSettle();
    expect(controller.cinemaSettings.shutterAngleDeg, 90.0);

    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('SHUTTER ANGLE'), findsNothing);
  });

  testWidgets('Hold freezes reading and Quick Compare shows delta strip',
      (tester) async {
    final controller = await pumpApp(tester);

    await tester.tap(find.byKey(const Key('hold_button')));
    await tester.pump();
    expect(controller.isHeld, isTrue);
    expect(find.text('HOLD'), findsOneWidget);

    final frozenText =
        tester.widget<Text>(find.byKey(const Key('hero_kelvin_text'))).data;
    controller.selectDemoPreset(SimulatorSensor.presets[1]); // LED 7,400K
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('hero_kelvin_text'))).data,
      frozenText,
    );

    await tester.tap(find.byKey(const Key('hold_button')));
    await tester.pump();
    expect(find.text('7,400K'), findsOneWidget);

    await tester.tap(find.byKey(const Key('quick_compare_button')));
    await tester.pump();
    expect(find.byKey(const Key('compare_delta_strip')), findsOneWidget);

    controller.selectDemoPreset(SimulatorSensor.presets[0]);
    await tester.pump();
    expect(find.textContaining('warmer'), findsOneWidget);
  });

  testWidgets('Shot History supports capture, compare, note edit, delete, and clear all',
      (tester) async {
    final controller = await pumpApp(tester);

    // Capture 2 shots under different presets
    await tester.tap(find.byKey(const Key('capture_shutter_button')));
    await tester.pumpAndSettle();

    controller.selectDemoPreset(SimulatorSensor.presets[2]); // Tungsten 3,200K
    await tester.pump();
    await tester.tap(find.byKey(const Key('capture_shutter_button')));
    await tester.pumpAndSettle();
    expect(controller.history, hasLength(2));

    // Open Shot History -> tap Compare on first item (auto-pops sheet)
    await tester.tap(find.byKey(const Key('history_button')));
    await tester.pumpAndSettle();
    expect(find.text('Shot History'), findsOneWidget);
    await tester.tap(find.text('Compare').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('compare_delta_strip')), findsOneWidget);

    // Re-open Shot History -> Edit note -> Delete one -> Clear all -> Empty state
    await tester.tap(find.byKey(const Key('history_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add note').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Window key');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Window key'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    expect(controller.history, hasLength(1));

    await tester.tap(find.text('Clear all'));
    await tester.pumpAndSettle();
    expect(find.text('No saved readings yet'), findsOneWidget);
  });

  testWidgets('Calibration toggles, rounding chips, reset, and Info sheet diagnostics work',
      (tester) async {
    final controller = await pumpApp(tester);

    // Open Info sheet and verify reflected-metering note + AE Offset row
    await tester.tap(find.byKey(const Key('info_button')));
    await tester.pumpAndSettle();
    expect(find.text('Sensor Source'), findsOneWidget);
    expect(find.text('AE Offset'), findsOneWidget);
    expect(find.textContaining('18% middle-grey'), findsOneWidget);
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();

    // Open Calibration sheet and test chips, switches, slider, and reset
    await tester.tap(find.byKey(const Key('settings_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('50K'));
    await tester.pumpAndSettle();
    expect(controller.calibration.kelvinRoundingStep, 50);

    await tester.tap(find.text('1/3-Stop ND Precision'));
    await tester.pumpAndSettle();
    expect(controller.calibration.thirdStopNd, isTrue);

    await tester.tap(find.text('Keep Screen Awake'));
    await tester.pumpAndSettle();
    expect(controller.calibration.keepScreenAwake, isFalse);

    final sliderFinder = find.descendant(
      of: find.byKey(const Key('kelvin_offset_slider')),
      matching: find.byType(Slider),
    );
    await tester.drag(sliderFinder, const Offset(100, 0));
    await tester.pumpAndSettle();
    expect(controller.calibration.hasOffset, isTrue);

    await tester.tap(find.text('Reset'));
    await tester.pumpAndSettle();
    expect(controller.calibration.hasOffset, isFalse);
  });

  testWidgets('Permission denied screen recovers via Demo Mode button',
      (tester) async {
    final controller = await pumpApp(
      tester,
      forceDemoMode: false,
      channel: _DeniedPermissionChannel(),
    );

    expect(controller.lifecycleState, CameraLifecycleState.permissionDenied);
    expect(find.text('Camera Access Needed'), findsOneWidget);
    expect(find.text('Demo Mode'), findsOneWidget);

    await tester.tap(find.text('Demo Mode'));
    await tester.pumpAndSettle();
    expect(controller.isDemoMode, isTrue);
    expect(find.text('Camera Access Needed'), findsNothing);
  });

  testWidgets('Tap-to-spot shows honest spot pill and lifecycle pause/resume runs cleanly',
      (tester) async {
    final controller = await pumpApp(tester);

    await tester.tapAt(const Offset(180, 180));
    await tester.pumpAndSettle();
    expect(controller.spotPoint, isNotNull);
    expect(find.textContaining('SPOT'), findsOneWidget);

    await tester.tap(find.textContaining('SPOT'));
    await tester.pumpAndSettle();
    expect(controller.spotPoint, isNull);

    await controller.handleAppPaused();
    await controller.handleAppResumed();
    expect(controller.isDemoMode, isTrue);
  });

  testWidgets('Match Reference Camera flow calculates and saves calibration cleanly',
      (tester) async {
    final controller = await pumpApp(tester);

    await tester.tap(find.byKey(const Key('settings_button')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('match_camera_button')));
    await tester.pumpAndSettle();

    expect(find.text('Match Exposure'), findsOneWidget);
    expect(find.byKey(const Key('apply_match_camera_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('apply_match_camera_button')));
    await tester.pumpAndSettle();

    expect(controller.calibration.hasOffset, isTrue);
    expect(controller.activeLensOffset.hasOffset, isTrue);
    expect(find.textContaining('Saved for'), findsOneWidget);
  });
}
