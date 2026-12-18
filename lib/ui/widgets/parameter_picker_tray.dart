import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/exposure/nd_calculator.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

/// Tactile inline horizontal selector tray for FPS, ISO, T-Stop, and Shutter Angle.
class ParameterPickerTray extends StatelessWidget {
  const ParameterPickerTray({
    super.key,
    required this.field,
    required this.settings,
    required this.onSelect,
    required this.onClose,
  });

  final ExposureParamField field;
  final CinemaExposureSettings settings;
  final ValueChanged<CinemaExposureSettings> onSelect;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final (title, chips) = _buildItems();

    return Container(
      margin: const EdgeInsets.only(bottom: CineSpacing.sm),
      padding: const EdgeInsets.symmetric(
        horizontal: CineSpacing.md,
        vertical: CineSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: CineColors.instrumentSurface,
        borderRadius: BorderRadius.circular(CineRadii.instrumentCard),
        border: Border.all(color: CineColors.hairline, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title, style: CineTypography.paramLabel),
              const Spacer(),
              GestureDetector(
                onTap: onClose,
                behavior: HitTestBehavior.opaque,
                child: const SizedBox(
                  width: 32,
                  height: 28,
                  child: Icon(
                    Icons.close,
                    size: 16,
                    color: CineColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 40,
            child: ListView.separated(
              key: ValueKey<ExposureParamField>(field),
              scrollDirection: Axis.horizontal,
              itemCount: chips.length,
              separatorBuilder: (_, _) => const SizedBox(width: 6),
              itemBuilder: (context, index) {
                final item = chips[index];
                return _ParamChip(
                  label: item.label,
                  selected: item.selected,
                  onTap: item.onTap,
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  (String, List<_ChipItem>) _buildItems() {
    switch (field) {
      case ExposureParamField.fps:
        return (
          'FRAME RATE (FPS)',
          CinemaExposureSettings.fpsPresets
              .map(
                (v) => _ChipItem(
                  label: v == v.roundToDouble()
                      ? v.toStringAsFixed(0)
                      : v.toStringAsFixed(2),
                  selected: (v - settings.fps).abs() < 0.01,
                  onTap: () => onSelect(settings.copyWith(fps: v)),
                ),
              )
              .toList(growable: false),
        );
      case ExposureParamField.iso:
        return (
          'SENSOR ISO',
          CinemaExposureSettings.isoPresets
              .map(
                (v) => _ChipItem(
                  label: v.toString(),
                  selected: v == settings.iso,
                  onTap: () => onSelect(settings.copyWith(iso: v)),
                ),
              )
              .toList(growable: false),
        );
      case ExposureParamField.tStop:
        return (
          'LENS T-STOP',
          CinemaExposureSettings.tStopPresets
              .map(
                (v) => _ChipItem(
                  label: 'T${v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1)}',
                  selected: (v - settings.tStop).abs() < 0.05,
                  onTap: () => onSelect(settings.copyWith(tStop: v)),
                ),
              )
              .toList(growable: false),
        );
      case ExposureParamField.shutterAngle:
        return (
          'SHUTTER ANGLE',
          CinemaExposureSettings.shutterAnglePresets
              .map(
                (v) => _ChipItem(
                  label: v == v.roundToDouble()
                      ? '${v.toStringAsFixed(0)}°'
                      : '${v.toStringAsFixed(1)}°',
                  selected: (v - settings.shutterAngleDeg).abs() < 0.05,
                  onTap: () => onSelect(settings.copyWith(shutterAngleDeg: v)),
                ),
              )
              .toList(growable: false),
        );
    }
  }
}

class _ChipItem {
  const _ChipItem({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
}

class _ParamChip extends StatelessWidget {
  const _ParamChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? CineColors.textPrimary : CineColors.traySurface,
          borderRadius: BorderRadius.circular(CineRadii.chip),
          border: Border.all(
            color: selected ? CineColors.textPrimary : CineColors.hairline,
            width: 1,
          ),
        ),
        child: Text(
          label,
          style: CineTypography.paramValue.copyWith(
            color: selected ? CineColors.canvas : CineColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
