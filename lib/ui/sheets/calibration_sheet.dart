import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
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

class _CalibrationSheetBody extends StatefulWidget {
  const _CalibrationSheetBody({required this.controller});

  final MeterController controller;

  @override
  State<_CalibrationSheetBody> createState() => _CalibrationSheetBodyState();
}

class _CalibrationSheetBodyState extends State<_CalibrationSheetBody> {
  static const List<double> _aperturePresets = <double>[
    1.4,
    1.8,
    2.0,
    2.8,
    4.0,
    5.6,
    8.0,
    11.0,
    16.0,
  ];
  static const List<int> _shutterDenomPresets = <int>[
    15,
    24,
    30,
    48,
    50,
    60,
    100,
    125,
    200,
    250,
    500,
    1000,
    2000,
  ];
  static const List<int> _isoPresets = <int>[
    100,
    200,
    400,
    800,
    1600,
    3200,
    6400,
  ];
  static const List<int> _kelvinPresets = <int>[
    2700,
    3200,
    4000,
    4500,
    5000,
    5600,
    6500,
  ];

  bool _showMatchCamera = false;
  bool _matchExposure = true;
  bool _matchKelvin = false;
  double _refAperture = 2.8;
  int _refShutterDenom = 60;
  int _refIso = 400;
  int _refKelvin = 5600;
  String? _matchStatusMessage;

  Future<void> _applyMatchCamera() async {
    final controller = widget.controller;
    await controller.matchReferenceCamera(
      refAperture: _matchExposure ? _refAperture : null,
      refShutterSeconds: _matchExposure ? (1.0 / _refShutterDenom) : null,
      refIso: _matchExposure ? _refIso : null,
      refKelvin: _matchKelvin ? _refKelvin.toDouble() : null,
    );
    if (!mounted) return;
    setState(() {
      _matchStatusMessage = 'Saved for ${controller.activeLensLabel}';
      _showMatchCamera = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        controller,
        controller.telemetryRevision,
      ]),
      builder: (context, _) {
        final cal = controller.calibration;
        final offset = controller.activeLensOffset;
        final savedCount = cal.lensOffsets.length;
        final lensPillText = savedCount > 0
            ? '${controller.activeLensLabel}  •  $savedCount saved'
            : controller.activeLensLabel;

        final refEv = NdCalculator.computeEv100(
          apertureFNumber: _refAperture,
          exposureSeconds: 1.0 / _refShutterDenom,
          iso: _refIso.toDouble(),
        );
        final rawEv = controller.rawCurrentEv100;
        final deltaEv = (((refEv - rawEv) * 10.0).round() / 10.0).clamp(-4.0, 4.0);
        final deltaK = (((_refKelvin - controller.rawCurrentKelvin) / 10.0).round() * 10)
            .clamp(-1000, 1000);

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
                        onPressed: () {
                          setState(() => _matchStatusMessage = null);
                          controller.resetCalibration();
                        },
                        child: const Text(
                          'Reset',
                          style: TextStyle(color: CineColors.holdAccent),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),

                // Active Lens + Match Reference Camera toggle
                Row(
                  children: [
                    Expanded(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: CineColors.traySurface,
                          borderRadius: BorderRadius.circular(CineRadii.chip),
                          border: Border.all(color: CineColors.hairline, width: 1),
                        ),
                        child: Text(
                          lensPillText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: CineTypography.caption.copyWith(
                            color: CineColors.textPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      key: const Key('match_camera_button'),
                      onPressed: () {
                        setState(() {
                          _showMatchCamera = !_showMatchCamera;
                        });
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: _showMatchCamera
                              ? CineColors.holdAccent
                              : CineColors.hairline,
                        ),
                        foregroundColor: _showMatchCamera
                            ? CineColors.holdAccent
                            : CineColors.textPrimary,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        minimumSize: const Size(0, 34),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Match Camera'),
                    ),
                  ],
                ),

                if (_matchStatusMessage != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    _matchStatusMessage!,
                    style: CineTypography.caption.copyWith(
                      color: CineColors.holdAccent,
                    ),
                  ),
                ],

                if (_showMatchCamera) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: CineColors.traySurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(CineRadii.chip),
                      side: const BorderSide(color: CineColors.hairline, width: 1),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(CineSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                        const Text(
                          'Point both cameras at the same flat wall or grey card, then enter your camera’s exposure.',
                          style: CineTypography.caption,
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Match Exposure',
                            style: CineTypography.body,
                          ),
                          value: _matchExposure,
                          onChanged: (v) => setState(() => _matchExposure = v),
                        ),
                        if (_matchExposure) ...[
                          _PresetChipStrip<double>(
                            label: 'Aperture',
                            values: _aperturePresets,
                            selected: _refAperture,
                            format: (v) =>
                                'f/${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}',
                            onSelected: (v) => setState(() => _refAperture = v),
                          ),
                          const SizedBox(height: 6),
                          _PresetChipStrip<int>(
                            label: 'Shutter',
                            values: _shutterDenomPresets,
                            selected: _refShutterDenom,
                            format: (v) => '1/${v}s',
                            onSelected: (v) => setState(() => _refShutterDenom = v),
                          ),
                          const SizedBox(height: 6),
                          _PresetChipStrip<int>(
                            label: 'ISO',
                            values: _isoPresets,
                            selected: _refIso,
                            format: (v) => 'ISO $v',
                            onSelected: (v) => setState(() => _refIso = v),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Ref EV ${refEv.toStringAsFixed(2)}  •  Raw ${rawEv.toStringAsFixed(2)}  →  ${deltaEv >= 0 ? '+' : ''}${deltaEv.toStringAsFixed(1)} EV',
                            style: CineTypography.caption.copyWith(
                              color: CineColors.textPrimary,
                              fontFeatures: CineTypography.tabular,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text(
                            'Match Known Kelvin',
                            style: CineTypography.body,
                          ),
                          value: _matchKelvin,
                          onChanged: (v) => setState(() => _matchKelvin = v),
                        ),
                        if (_matchKelvin) ...[
                          _PresetChipStrip<int>(
                            label: 'Reference Kelvin',
                            values: _kelvinPresets,
                            selected: _refKelvin,
                            format: (v) => '${v}K',
                            onSelected: (v) => setState(() => _refKelvin = v),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Target ${_refKelvin}K  •  Raw ${controller.rawCurrentKelvin.round()}K  →  ${deltaK >= 0 ? '+' : ''}${deltaK}K',
                            style: CineTypography.caption.copyWith(
                              color: CineColors.textPrimary,
                              fontFeatures: CineTypography.tabular,
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            key: const Key('apply_match_camera_button'),
                            onPressed: (_matchExposure || _matchKelvin)
                                ? _applyMatchCamera
                                : null,
                            style: FilledButton.styleFrom(
                              backgroundColor: CineColors.textPrimary,
                              foregroundColor: CineColors.canvas,
                            ),
                            child: const Text('Apply Calibration'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],

                const SizedBox(height: 12),

                // Kelvin Offset
                _SliderRow(
                  key: const Key('kelvin_offset_slider'),
                  label: 'Kelvin Offset',
                  valueLabel:
                      '${offset.kelvinOffset >= 0 ? '+' : ''}${offset.kelvinOffset}K',
                  value: offset.kelvinOffset.toDouble(),
                  min: -1000,
                  max: 1000,
                  divisions: 40,
                  onChanged: (v) => controller.updateActiveLensOffset(
                    offset.copyWith(kelvinOffset: (v / 50).round() * 50),
                  ),
                ),

                // Tint Offset
                _SliderRow(
                  key: const Key('tint_offset_slider'),
                  label: 'Tint Offset (G+ / M-)',
                  valueLabel:
                      '${offset.tintOffset >= 0 ? '+' : ''}${offset.tintOffset.toStringAsFixed(1)}',
                  value: offset.tintOffset,
                  min: -2.5,
                  max: 2.5,
                  divisions: 50,
                  onChanged: (v) => controller.updateActiveLensOffset(
                    offset.copyWith(tintOffset: (v * 10).round() / 10.0),
                  ),
                ),

                // EV Offset
                _SliderRow(
                  key: const Key('ev_offset_slider'),
                  label: 'Exposure Offset (EV)',
                  valueLabel:
                      '${offset.evOffset >= 0 ? '+' : ''}${offset.evOffset.toStringAsFixed(1)} EV',
                  value: offset.evOffset,
                  min: -4.0,
                  max: 4.0,
                  divisions: 80,
                  onChanged: (v) => controller.updateActiveLensOffset(
                    offset.copyWith(evOffset: (v * 10).round() / 10.0),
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

class _PresetChipStrip<T> extends StatelessWidget {
  const _PresetChipStrip({
    required this.label,
    required this.values,
    required this.selected,
    required this.format,
    required this.onSelected,
  });

  final String label;
  final List<T> values;
  final T selected;
  final String Function(T) format;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label.toUpperCase(),
          style: CineTypography.paramLabel,
        ),
        const SizedBox(height: 4),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: values
                .map(
                  (v) => Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(format(v)),
                      selected: v == selected,
                      onSelected: (_) => onSelected(v),
                      selectedColor: CineColors.textPrimary,
                      backgroundColor: CineColors.sheetSurface,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                      labelStyle: TextStyle(
                        color: v == selected
                            ? CineColors.canvas
                            : CineColors.textPrimary,
                        fontSize: 12,
                        fontFeatures: CineTypography.tabular,
                      ),
                    ),
                  ),
                )
                .toList(growable: false),
          ),
        ),
      ],
    );
  }
}
