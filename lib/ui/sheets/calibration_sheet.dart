import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

Future<void> showCalibrationSheet(
  BuildContext context,
  MeterController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: CineColors.sheetSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(CineRadii.sheet)),
    ),
    builder: (_) => _CalibrationSheetBody(controller: controller),
  );
}

class _CalibrationSheetBody extends StatelessWidget {
  const _CalibrationSheetBody({required this.controller});

  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final cal = controller.calibration;
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              CineSpacing.xl,
              10,
              CineSpacing.xl,
              CineSpacing.xl,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    decoration: BoxDecoration(
                      color: CineColors.hairline,
                      borderRadius: BorderRadius.circular(CineRadii.pill),
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Calibration & Settings',
                        style: CineTypography.sheetTitle,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (cal.hasOffset)
                      TextButton(
                        onPressed: controller.resetCalibration,
                        child: const Text(
                          'Reset',
                          style: TextStyle(color: CineColors.holdAccent),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),

                // Kelvin Offset
                _SliderRow(
                  key: const Key('kelvin_offset_slider'),
                  label: 'Kelvin Offset',
                  valueLabel:
                      '${cal.kelvinOffset >= 0 ? '+' : ''}${cal.kelvinOffset}K',
                  value: cal.kelvinOffset.toDouble(),
                  min: -1000,
                  max: 1000,
                  divisions: 40,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(kelvinOffset: (v / 50).round() * 50),
                  ),
                ),

                // Tint Offset
                _SliderRow(
                  key: const Key('tint_offset_slider'),
                  label: 'Tint Offset (G+ / M-)',
                  valueLabel:
                      '${cal.tintOffset >= 0 ? '+' : ''}${cal.tintOffset.toStringAsFixed(1)}',
                  value: cal.tintOffset,
                  min: -2.5,
                  max: 2.5,
                  divisions: 50,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(tintOffset: (v * 10).round() / 10.0),
                  ),
                ),

                // EV Offset
                _SliderRow(
                  key: const Key('ev_offset_slider'),
                  label: 'Exposure Offset (EV)',
                  valueLabel:
                      '${cal.evOffset >= 0 ? '+' : ''}${cal.evOffset.toStringAsFixed(1)} EV',
                  value: cal.evOffset,
                  min: -3.0,
                  max: 3.0,
                  divisions: 60,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(evOffset: (v * 10).round() / 10.0),
                  ),
                ),

                const SizedBox(height: 12),
                Container(height: 1, color: CineColors.hairline),
                const SizedBox(height: 14),

                Text('KELVIN ROUNDING', style: CineTypography.paramLabel),
                const SizedBox(height: 8),
                Row(
                  children: [100, 50, 10]
                      .map(
                        (step) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text('${step}K'),
                            selected: cal.kelvinRoundingStep == step,
                            onSelected: (_) => controller.updateCalibration(
                              cal.copyWith(kelvinRoundingStep: step),
                            ),
                            selectedColor: CineColors.textPrimary,
                            backgroundColor: CineColors.traySurface,
                            labelStyle: TextStyle(
                              color: cal.kelvinRoundingStep == step
                                  ? CineColors.canvas
                                  : CineColors.textPrimary,
                              fontFeatures: CineTypography.tabular,
                            ),
                          ),
                        ),
                      )
                      .toList(growable: false),
                ),

                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('1/3-Stop ND Precision', style: CineTypography.body),
                  subtitle: const Text(
                    'Show fractional stops (e.g. ND 2.3) instead of whole stops',
                    style: CineTypography.caption,
                  ),
                  value: cal.thirdStopNd,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(thirdStopNd: v),
                  ),
                ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Temporal Mired Smoothing', style: CineTypography.body),
                  subtitle: const Text(
                    'Stabilise live Kelvin and EV jitter while panning',
                    style: CineTypography.caption,
                  ),
                  value: cal.smoothingEnabled,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(smoothingEnabled: v),
                  ),
                ),

                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Keep Screen Awake', style: CineTypography.body),
                  subtitle: const Text(
                    'Prevent display sleep while metering on set',
                    style: CineTypography.caption,
                  ),
                  value: cal.keepScreenAwake,
                  onChanged: (v) => controller.updateCalibration(
                    cal.copyWith(keepScreenAwake: v),
                  ),
                ),

                SwitchListTile(
                  key: const Key('demo_mode_switch'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Studio Simulator Mode', style: CineTypography.body),
                  subtitle: const Text(
                    'Use realistic preset light sources without live camera hardware',
                    style: CineTypography.caption,
                  ),
                  value: controller.isDemoMode,
                  onChanged: controller.setDemoModeEnabled,
                ),

                if (controller.isDemoMode) ...[
                  const SizedBox(height: 8),
                  Text('SIMULATED LIGHT SOURCE', style: CineTypography.paramLabel),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: SimulatorSensor.presets
                        .map(
                          (preset) => ChoiceChip(
                            key: Key('demo_preset_${preset.id}'),
                            label: Text(preset.name),
                            selected: controller.activeDemoPreset.id == preset.id,
                            onSelected: (_) => controller.selectDemoPreset(preset),
                            selectedColor: CineColors.textPrimary,
                            backgroundColor: CineColors.traySurface,
                            labelStyle: TextStyle(
                              color: controller.activeDemoPreset.id == preset.id
                                  ? CineColors.canvas
                                  : CineColors.textPrimary,
                              fontSize: 12,
                            ),
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    super.key,
    required this.label,
    required this.valueLabel,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
  });

  final String label;
  final String valueLabel;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: CineTypography.body,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Text(valueLabel, style: CineTypography.paramValue),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          onChanged: onChanged,
        ),
      ],
    );
  }
}
