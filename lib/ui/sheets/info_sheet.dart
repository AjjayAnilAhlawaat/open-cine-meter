import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

Future<void> showInfoSheet(
  BuildContext context,
  MeterController controller,
) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: CineColors.sheetSurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(CineRadii.sheet)),
    ),
    builder: (_) => _InfoSheetBody(controller: controller),
  );
}

class _InfoSheetBody extends StatelessWidget {
  const _InfoSheetBody({required this.controller});

  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final raw = controller.latestRaw;
        final shutterDenom =
            raw.exposureSeconds > 0 ? (1.0 / raw.exposureSeconds).round() : 60;

        return SafeArea(
          top: false,
          child: Padding(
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
                Text('Open Cine Meter', style: CineTypography.sheetTitle),
                const SizedBox(height: 4),
                const Text(
                  'Open-source colour temperature & cinema ND exposure meter (MIT License).',
                  style: CineTypography.caption,
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(CineSpacing.md),
                  decoration: BoxDecoration(
                    color: CineColors.traySurface,
                    borderRadius: BorderRadius.circular(CineRadii.chip),
                    border: Border.all(color: CineColors.hairline, width: 1),
                  ),
                  child: Column(
                    children: [
                      _DiagRow('Sensor Source', raw.source.displayName),
                      _DiagRow('Device', controller.deviceModel),
                      _DiagRow('Raw EV100', raw.ev100.toStringAsFixed(2)),
                      _DiagRow(
                        'Lens / Shutter',
                        'f/${raw.aperture.toStringAsFixed(1)}  •  1/${shutterDenom}s  •  ISO ${raw.sensorIso.round()}',
                      ),
                      _DiagRow('Duv', raw.duv.toStringAsFixed(4)),
                      _DiagRow('Optical Zoom', controller.formattedZoom),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text('FIELD METERING TIP', style: CineTypography.paramLabel),
                const SizedBox(height: 4),
                const Text(
                  'Point at a neutral white/grey card or zoom directly onto a practical fixture. Use Tap-to-Spot on the viewfinder to isolate a window or LED tube, then tap ↔ to compare against your key light.',
                  style: CineTypography.caption,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _DiagRow extends StatelessWidget {
  const _DiagRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Text(label, style: CineTypography.caption),
          const Spacer(),
          Flexible(
            child: Text(
              value,
              style: CineTypography.paramValue.copyWith(fontSize: 13),
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
