import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:open_cine_meter/main.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/services/storage_service.dart';
import 'package:open_cine_meter/state/meter_controller.dart';

void main() {
  Future<MeterController> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1179, 2556);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final controller = MeterController(
      forceDemoMode: true,
      storage: StorageService(),
      simulator: SimulatorSensor(autoTick: false),
    );
    await controller.initialize();
    addTearDown(controller.dispose);

    await tester.pumpWidget(OpenCineMeterApp(controller: controller));
    await tester.pump(const Duration(milliseconds: 200));
    return controller;
  }

  testWidgets('renders CineTemp instrument layout and updates ND on ISO change',
      (tester) async {
    await pumpApp(tester);

    expect(find.byKey(const Key('hero_kelvin_text')), findsOneWidget);
    expect(find.byKey(const Key('hero_tint_text')), findsOneWidget);
    expect(find.text('5,400K'), findsOneWidget);
    expect(find.text('2,000'), findsOneWidget);
    expect(find.text('7,000'), findsOneWidget);
    expect(find.text('G+5'), findsOneWidget);
    expect(find.text('M-5'), findsOneWidget);
    expect(find.text('FPS'), findsOneWidget);
    expect(find.text('ISO'), findsOneWidget);
    expect(find.text('T-STOP'), findsOneWidget);

    final initialNd =
        tester.widget<Text>(find.byKey(const Key('nd_readout_text'))).data;

    // Tap ISO to open parameter picker tray, then pick ISO 200 (2 stops less ND).
    await tester.tap(find.byKey(const Key('param_iso')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('200'));
    await tester.pumpAndSettle();

    final updatedNd =
        tester.widget<Text>(find.byKey(const Key('nd_readout_text'))).data;
    expect(updatedNd, isNot(equals(initialNd)));
  });

  testWidgets('Hold freezes reading and Quick Compare shows delta strip',
      (tester) async {
    final controller = await pumpApp(tester);

    // Lock Hold
    await tester.tap(find.byKey(const Key('hold_button')));
    await tester.pump();
    expect(controller.isHeld, isTrue);
    expect(find.text('HOLD'), findsOneWidget);

    // Switch simulator preset while held -> displayed Kelvin remains frozen.
    final frozenText =
        tester.widget<Text>(find.byKey(const Key('hero_kelvin_text'))).data;
    controller.selectDemoPreset(SimulatorSensor.presets[1]); // LED 7,400K
    await tester.pump();
    expect(
      tester.widget<Text>(find.byKey(const Key('hero_kelvin_text'))).data,
      frozenText,
    );

    // Resume Hold -> updates to 7,400K
    await tester.tap(find.byKey(const Key('hold_button')));
    await tester.pump();
    expect(find.text('7,400K'), findsOneWidget);

    // Activate Quick Compare at 7,400K, then switch back to 5,400K Window
    await tester.tap(find.byKey(const Key('quick_compare_button')));
    await tester.pump();
    expect(find.byKey(const Key('compare_delta_strip')), findsOneWidget);

    controller.selectDemoPreset(SimulatorSensor.presets[0]);
    await tester.pump();
    expect(find.textContaining('warmer'), findsOneWidget);
  });

  testWidgets('Capture shutter saves shot to history and Calibration offsets Kelvin',
      (tester) async {
    await pumpApp(tester);

    // Capture a shot
    await tester.tap(find.byKey(const Key('capture_shutter_button')));
    await tester.pumpAndSettle();

    // Open Shot History sheet
    await tester.tap(find.byKey(const Key('history_button')));
    await tester.pumpAndSettle();
    expect(find.text('Shot History'), findsOneWidget);
    expect(find.text('Compare'), findsOneWidget);

    // Close history sheet
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();

    // Open Settings/Calibration sheet and nudge Kelvin offset slider
    await tester.tap(find.byKey(const Key('settings_button')));
    await tester.pumpAndSettle();
    expect(find.text('Calibration & Settings'), findsOneWidget);

    final sliderFinder = find.descendant(
      of: find.byKey(const Key('kelvin_offset_slider')),
      matching: find.byType(Slider),
    );
    await tester.drag(sliderFinder, const Offset(100, 0));
    await tester.pumpAndSettle();

    // Close sheet and verify reading changed from 5,400K
    await tester.tapAt(const Offset(20, 40));
    await tester.pumpAndSettle();
    expect(find.text('5,400K'), findsNothing);
  });

  testWidgets('Tap-to-spot shows honest spot pill and lifecycle pause/resume runs cleanly',
      (tester) async {
    final controller = await pumpApp(tester);

    // Tap viewfinder upper-left to set spot point
    await tester.tapAt(const Offset(180, 180));
    await tester.pumpAndSettle();
    expect(controller.spotPoint, isNotNull);
    expect(find.textContaining('SPOT'), findsOneWidget);

    // Clear spot point by tapping pill
    await tester.tap(find.textContaining('SPOT'));
    await tester.pumpAndSettle();
    expect(controller.spotPoint, isNull);

    // Exercise pause/resume lifecycle hooks cleanly
    await controller.handleAppPaused();
    await controller.handleAppResumed();
    expect(controller.isDemoMode, isTrue);
  });
}
