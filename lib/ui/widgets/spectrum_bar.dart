import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

/// Optical spectrum bar (Kelvin 2,000K..7,000K or Tint G+5..M-5)
/// with custom-drawn gradient track and crisp sliding circular thumb.
class SpectrumBar extends StatelessWidget {
  const SpectrumBar({
    super.key,
    required this.labels,
    required this.gradientColors,
    required this.gradientStops,
    required this.normalizedPosition,
    required this.semanticLabel,
  });

  final List<String> labels;
  final List<Color> gradientColors;
  final List<double> gradientStops;

  /// Position along the bar in [0.0, 1.0].
  final double normalizedPosition;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final clamped = normalizedPosition.clamp(0.0, 1.0);
    final duration = CineMotion.resolve(context, const Duration(milliseconds: 110));

    return Semantics(
      label: semanticLabel,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: CineSpacing.xl,
          vertical: 10,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: labels
                  .map(
                    (label) => Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: CineTypography.spectrumTick,
                        ),
                      ),
                    ),
                  )
                  .toList(growable: false),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 18,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  const thumbSize = 14.0;
                  final travel = (width - thumbSize).clamp(0.0, double.infinity);
                  final left = clamped * travel;

                  return Stack(
                    alignment: Alignment.centerLeft,
                    clipBehavior: Clip.none,
                    children: [
                      Container(
                        height: 4,
                        width: width,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(CineRadii.pill),
                          gradient: LinearGradient(
                            colors: gradientColors,
                            stops: gradientStops,
                          ),
                        ),
                      ),
                      AnimatedPositioned(
                        duration: duration,
                        curve: CineMotion.easeOut,
                        left: left,
                        child: Container(
                          width: thumbSize,
                          height: thumbSize,
                          decoration: BoxDecoration(
                            color: CineColors.thumbFill,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: CineColors.thumbBorder,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class KelvinSpectrumBar extends StatelessWidget {
  const KelvinSpectrumBar({super.key, required this.kelvin});

  final double kelvin;

  @override
  Widget build(BuildContext context) {
    // 2,000K -> 0.0, 7,000K -> 1.0 (matches CineTemp scale 2,000..7,000)
    final pos = ((kelvin - 2000.0) / 5000.0).clamp(0.0, 1.0);
    return SpectrumBar(
      labels: const <String>['2,000', '3,000', '4,000', '5,000', '6,000', '7,000'],
      gradientColors: CineColors.kelvinGradient,
      gradientStops: CineColors.kelvinStops,
      normalizedPosition: pos,
      semanticLabel: 'Kelvin spectrum bar at ${kelvin.round()}K',
    );
  }
}

class TintSpectrumBar extends StatelessWidget {
  const TintSpectrumBar({super.key, required this.tintScale});

  final double tintScale;

  @override
  Widget build(BuildContext context) {
    // Left = G+5 (+5.0), Center = 0 (0.0), Right = M-5 (-5.0)
    final pos = ((5.0 - tintScale) / 10.0).clamp(0.0, 1.0);
    return SpectrumBar(
      labels: const <String>['G+5', 'G+2.5', '0', 'M-2.5', 'M-5'],
      gradientColors: CineColors.tintGradient,
      gradientStops: CineColors.tintStops,
      normalizedPosition: pos,
      semanticLabel: 'Green to magenta tint bar at ${tintScale.toStringAsFixed(1)}',
    );
  }
}
