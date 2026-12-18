import 'package:material_ui/material_ui.dart';
import 'package:open_cine_meter/core/color_science/cct_calculator.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';
import 'package:open_cine_meter/ui/widgets/parameter_picker_tray.dart';
import 'package:open_cine_meter/ui/widgets/spectrum_bar.dart';

/// Main matte charcoal cinema instrument card matching CineTemp's ergonomic layout:
/// 1. Utility strip (Hold, History, Flip Camera)
/// 2. Hero Kelvin + Tint readout (+ collapsible Quick Compare delta)
/// 3. ND & Cinema exposure triangle bar (ND, FPS, ISO, T-STOP, Shutter Angle)
/// 4. Kelvin spectrum bar (2,000 - 7,000)
/// 5. Tint spectrum bar (G+5 - 0 - M-5)
/// 6. Bottom action bar (Quick Compare, Capture Shutter, Zoom 1x)
class InstrumentCard extends StatelessWidget {
  const InstrumentCard({
    super.key,
    required this.controller,
    required this.onOpenHistory,
    this.onCaptureFlash,
  });

  final MeterController controller;
  final VoidCallback onOpenHistory;
  final VoidCallback? onCaptureFlash;

  @override
  Widget build(BuildContext context) {
    final activeField = controller.activeParamField;
    final nd = controller.ndRecommendation;
    final compare = controller.compareResult;
    final ref = controller.compareReference;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AnimatedSize(
          duration: CineMotion.resolve(context, CineMotion.tray),
          curve: CineMotion.easeOut,
          alignment: Alignment.bottomCenter,
          child: activeField != null
              ? ParameterPickerTray(
                  field: activeField,
                  settings: controller.cinemaSettings,
                  onSelect: controller.updateCinemaSettings,
                  onClose: controller.closeParamTray,
                )
              : const SizedBox.shrink(),
        ),
        Container(
          decoration: BoxDecoration(
            color: CineColors.instrumentSurface,
            borderRadius: BorderRadius.circular(CineRadii.instrumentCard),
            border: Border.all(color: CineColors.hairline, width: 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Row 1: Utility Strip
              _UtilityStrip(
                isHeld: controller.isHeld,
                historyCount: controller.history.length,
                onToggleHold: controller.toggleHold,
                onOpenHistory: onOpenHistory,
                onFlipCamera: controller.flipCamera,
              ),
              const _Hairline(),

              // Row 2: Hero Kelvin & Tint + optional Compare Delta Strip
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: CineSpacing.lg,
                  vertical: 14,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            controller.formattedKelvin,
                            key: const Key('hero_kelvin_text'),
                            style: CineTypography.heroKelvin,
                          ),
                          const SizedBox(width: 10),
                          Text(
                            controller.formattedTint,
                            key: const Key('hero_tint_text'),
                            style: CineTypography.heroTint,
                          ),
                        ],
                      ),
                    ),
                    if (compare != null && ref != null) ...[
                      const SizedBox(height: 8),
                      _CompareDeltaStrip(
                        refKelvinText: CctCalculator.formatKelvin(
                          ref.kelvin,
                          roundingStep:
                              controller.calibration.kelvinRoundingStep,
                        ),
                        refTintText: CctCalculator.formatTint(ref.tintScale),
                        refLabel: ref.label,
                        summary: compare.matchSummary,
                        onSwap: controller.swapCompareReference,
                        onClear: controller.clearCompare,
                      ),
                    ],
                  ],
                ),
              ),
              const _Hairline(),

              // Row 3: Exposure & ND Bar
              _ExposureBar(
                ndLabel: nd.formattedLabel,
                isUnderexposed: nd.isUnderexposed,
                controller: controller,
              ),
              const _Hairline(),

              // Row 4: Kelvin Spectrum Bar
              KelvinSpectrumBar(kelvin: controller.displayedKelvin),
              const _Hairline(),

              // Row 5: Tint Spectrum Bar
              TintSpectrumBar(tintScale: controller.displayedTint),
              const _Hairline(),

              // Row 6: Action Bar
              _BottomActionBar(
                isComparing: controller.isComparing,
                zoomLabel: controller.formattedZoom,
                onToggleCompare: controller.toggleQuickCompare,
                onCapture: () {
                  onCaptureFlash?.call();
                  controller.captureShot();
                },
                onCycleZoom: controller.cycleZoom,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Hairline extends StatelessWidget {
  const _Hairline();

  @override
  Widget build(BuildContext context) {
    return Container(height: 1, color: CineColors.hairline);
  }
}

class _UtilityStrip extends StatelessWidget {
  const _UtilityStrip({
    required this.isHeld,
    required this.historyCount,
    required this.onToggleHold,
    required this.onOpenHistory,
    required this.onFlipCamera,
  });

  final bool isHeld;
  final int historyCount;
  final VoidCallback onToggleHold;
  final VoidCallback onOpenHistory;
  final VoidCallback onFlipCamera;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: Row(
        children: [
          Expanded(
            child: _IconCell(
              key: const Key('hold_button'),
              semanticLabel: isHeld ? 'Resume live reading' : 'Hold reading',
              onTap: onToggleHold,
              child: Icon(
                isHeld ? Icons.pause_circle_filled : Icons.circle_outlined,
                size: 20,
                color: isHeld ? CineColors.holdAccent : CineColors.textPrimary,
              ),
            ),
          ),
          Expanded(
            child: _IconCell(
              key: const Key('history_button'),
              semanticLabel: 'Shot history',
              onTap: onOpenHistory,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.center,
                children: [
                  const Icon(
                    Icons.access_time,
                    size: 20,
                    color: CineColors.textPrimary,
                  ),
                  if (historyCount > 0)
                    Positioned(
                      right: -10,
                      top: -5,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: CineColors.textPrimary,
                          borderRadius: BorderRadius.circular(CineRadii.pill),
                        ),
                        child: Text(
                          historyCount > 99 ? '99+' : '$historyCount',
                          style: const TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w700,
                            color: CineColors.canvas,
                            fontFeatures: CineTypography.tabular,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _IconCell(
              key: const Key('flip_camera_button'),
              semanticLabel: 'Switch camera',
              onTap: onFlipCamera,
              child: const Icon(
                Icons.cameraswitch_outlined,
                size: 20,
                color: CineColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompareDeltaStrip extends StatelessWidget {
  const _CompareDeltaStrip({
    required this.refKelvinText,
    required this.refTintText,
    required this.refLabel,
    required this.summary,
    required this.onSwap,
    required this.onClear,
  });

  final String refKelvinText;
  final String refTintText;
  final String refLabel;
  final String summary;
  final VoidCallback onSwap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const Key('compare_delta_strip'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: CineColors.traySurface,
        borderRadius: BorderRadius.circular(CineRadii.chip),
        border: Border.all(color: CineColors.hairline, width: 1),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$refLabel $refKelvinText $refTintText',
                  style: CineTypography.paramLabel.copyWith(
                    color: CineColors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  summary,
                  style: CineTypography.caption.copyWith(
                    color: CineColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: onSwap,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              child: Icon(
                Icons.refresh,
                size: 16,
                color: CineColors.textSecondary,
              ),
            ),
          ),
          GestureDetector(
            onTap: onClear,
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              child: Icon(
                Icons.close,
                size: 16,
                color: CineColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExposureBar extends StatelessWidget {
  const _ExposureBar({
    required this.ndLabel,
    required this.isUnderexposed,
    required this.controller,
  });

  final String ndLabel;
  final bool isUnderexposed;
  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    final s = controller.cinemaSettings;
    final active = controller.activeParamField;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      child: Row(
        children: [
          Expanded(
            flex: 24,
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      ndLabel,
                      key: const Key('nd_readout_text'),
                      style: CineTypography.ndReadout.copyWith(
                        color: isUnderexposed
                            ? CineColors.warnAccent
                            : CineColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const _VerticalTick(),
          Expanded(
            flex: 15,
            child: _ParamCell(
              key: const Key('param_fps'),
              label: 'FPS',
              value: s.formattedFps,
              selected: active == ExposureParamField.fps,
              onTap: () => controller.toggleParamField(ExposureParamField.fps),
            ),
          ),
          const _VerticalTick(),
          Expanded(
            flex: 13,
            child: _ParamCell(
              key: const Key('param_iso'),
              label: 'ISO',
              value: s.iso.toString(),
              selected: active == ExposureParamField.iso,
              onTap: () => controller.toggleParamField(ExposureParamField.iso),
            ),
          ),
          const _VerticalTick(),
          Expanded(
            flex: 16,
            child: _ParamCell(
              key: const Key('param_tstop'),
              label: 'T-STOP',
              value: s.formattedTStop,
              selected: active == ExposureParamField.tStop,
              onTap: () => controller.toggleParamField(ExposureParamField.tStop),
            ),
          ),
          const _VerticalTick(),
          Expanded(
            flex: 12,
            child: _ParamCell(
              key: const Key('param_shutter'),
              label: 'ANGLE',
              value: s.formattedShutterAngle,
              selected: active == ExposureParamField.shutterAngle,
              onTap: () =>
                  controller.toggleParamField(ExposureParamField.shutterAngle),
            ),
          ),
        ],
      ),
    );
  }
}

class _VerticalTick extends StatelessWidget {
  const _VerticalTick();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 22,
      margin: const EdgeInsets.symmetric(horizontal: 4),
      color: CineColors.hairline,
    );
  }
}

class _ParamCell extends StatelessWidget {
  const _ParamCell({
    super.key,
    required this.label,
    required this.value,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String value;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 3),
        decoration: BoxDecoration(
          color: selected ? CineColors.activeSurface : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: CineTypography.paramLabel),
            const SizedBox(height: 1),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, style: CineTypography.paramValue),
            ),
          ],
        ),
      ),
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.isComparing,
    required this.zoomLabel,
    required this.onToggleCompare,
    required this.onCapture,
    required this.onCycleZoom,
  });

  final bool isComparing;
  final String zoomLabel;
  final VoidCallback onToggleCompare;
  final VoidCallback onCapture;
  final VoidCallback onCycleZoom;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 66,
      child: Row(
        children: [
          Expanded(
            child: _IconCell(
              key: const Key('quick_compare_button'),
              semanticLabel: 'Quick compare',
              onTap: onToggleCompare,
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isComparing
                      ? CineColors.textPrimary
                      : Colors.transparent,
                  border: Border.all(
                    color: CineColors.textPrimary,
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  Icons.compare_arrows,
                  size: 16,
                  color: isComparing
                      ? CineColors.canvas
                      : CineColors.textPrimary,
                ),
              ),
            ),
          ),
          Container(width: 1, height: 66, color: CineColors.hairline),
          Expanded(
            child: Center(
              child: _ShutterButton(
                key: const Key('capture_shutter_button'),
                onTap: onCapture,
              ),
            ),
          ),
          Container(width: 1, height: 66, color: CineColors.hairline),
          Expanded(
            child: _IconCell(
              key: const Key('zoom_cycle_button'),
              semanticLabel: 'Cycle lens zoom',
              onTap: onCycleZoom,
              child: Text(
                zoomLabel,
                style: CineTypography.zoomReadout,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ShutterButton extends StatefulWidget {
  const _ShutterButton({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  State<_ShutterButton> createState() => _ShutterButtonState();
}

class _ShutterButtonState extends State<_ShutterButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Capture shot reading',
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) {
          setState(() => _pressed = false);
          widget.onTap();
        },
        onTapCancel: () => setState(() => _pressed = false),
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: 64,
          height: 58,
          child: Center(
            child: AnimatedScale(
              scale: _pressed ? 0.92 : 1.0,
              duration: CineMotion.resolve(context, CineMotion.press),
              curve: CineMotion.easeOut,
              child: Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: CineColors.shutterFill,
                    width: 2,
                  ),
                ),
                child: Container(
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: CineColors.shutterFill,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _IconCell extends StatelessWidget {
  const _IconCell({
    super.key,
    required this.semanticLabel,
    required this.onTap,
    required this.child,
  });

  final String semanticLabel;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: double.infinity,
          child: Center(child: child),
        ),
      ),
    );
  }
}
