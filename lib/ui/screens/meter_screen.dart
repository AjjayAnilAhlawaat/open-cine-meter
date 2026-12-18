import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:open_cine_meter/services/camera_meter_channel.dart';
import 'package:open_cine_meter/services/simulator_sensor.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';
import 'package:open_cine_meter/ui/sheets/calibration_sheet.dart';
import 'package:open_cine_meter/ui/sheets/history_sheet.dart';
import 'package:open_cine_meter/ui/sheets/info_sheet.dart';
import 'package:open_cine_meter/ui/widgets/instrument_card.dart';

class MeterScreen extends StatefulWidget {
  const MeterScreen({
    super.key,
    required this.controller,
  });

  final MeterController controller;

  @override
  State<MeterScreen> createState() => _MeterScreenState();
}

class _MeterScreenState extends State<MeterScreen>
    with WidgetsBindingObserver {
  double _pinchBaseZoom = 1.0;
  bool _shutterFlashVisible = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      widget.controller.handleAppPaused();
    } else if (state == AppLifecycleState.resumed) {
      widget.controller.handleAppResumed();
    }
  }

  void _triggerShutterFlash() {
    setState(() => _shutterFlashVisible = true);
    Future<void>.delayed(const Duration(milliseconds: 110), () {
      if (mounted) {
        setState(() => _shutterFlashVisible = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final spot = ctrl.spotPoint;

        return Scaffold(
          backgroundColor: CineColors.canvas,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Live Camera Viewfinder or Demo Simulator Backdrop
              _ViewfinderLayer(controller: ctrl),

              // 2. Gesture Layer (Tap-to-Spot + Pinch-to-Zoom)
              Positioned.fill(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    return GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      onTapUp: (details) {
                        if (ctrl.activeParamField != null) {
                          ctrl.closeParamTray();
                          return;
                        }
                        if (ctrl.lifecycleState ==
                                CameraLifecycleState.live ||
                            ctrl.isDemoMode) {
                          final nx =
                              details.localPosition.dx / constraints.maxWidth;
                          final ny =
                              details.localPosition.dy / constraints.maxHeight;
                          ctrl.setSpotPoint(Offset(nx, ny));
                        }
                      },
                      onScaleStart: (_) {
                        _pinchBaseZoom = ctrl.zoomFactor;
                      },
                      onScaleUpdate: (details) {
                        if (details.pointerCount >= 2 ||
                            (details.scale - 1.0).abs() > 0.04) {
                          ctrl.setZoom(_pinchBaseZoom * details.scale);
                        }
                      },
                    );
                  },
                ),
              ),

              // 3. Spot Metering Crosshair Reticle
              if (spot != null)
                Positioned.fill(
                  child: IgnorePointer(
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final px = spot.dx * constraints.maxWidth;
                        final py = spot.dy * constraints.maxHeight;
                        return Stack(
                          children: [
                            Positioned(
                              left: px - 24,
                              top: py - 24,
                              child: const _SpotReticle(),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),

              // 4. Top Gradient Scrim + Floating Header Icons
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: Container(
                  padding: EdgeInsets.only(
                    top: MediaQuery.paddingOf(context).top + 6,
                    left: CineSpacing.md,
                    right: CineSpacing.md,
                    bottom: 18,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        CineColors.overlayScrim.withValues(alpha: 0.45),
                        Colors.transparent,
                      ],
                    ),
                  ),
                  child: Row(
                    children: [
                      _HeaderIconButton(
                        key: const Key('info_button'),
                        semanticLabel: 'Sensor diagnostics and info',
                        icon: Icons.info_outline,
                        onTap: () => showInfoSheet(context, ctrl),
                      ),
                      Expanded(
                        child: Center(
                          child: ctrl.isHeld
                              ? _StatusPill(
                                  label: 'HOLD',
                                  color: CineColors.holdAccent,
                                  onTap: ctrl.toggleHold,
                                )
                              : spot != null
                                  ? _StatusPill(
                                      label: ctrl.spotSupportsAwb
                                          ? 'SPOT AE/AWB • RESET'
                                          : 'SPOT AE • RESET',
                                      color: CineColors.textPrimary,
                                      onTap: ctrl.clearSpotPoint,
                                    )
                                  : ctrl.isDemoMode
                                      ? _StatusPill(
                                          label:
                                              'DEMO • ${ctrl.activeDemoPreset.name.toUpperCase()}',
                                          color: CineColors.textSecondary,
                                          onTap: () => _cycleDemoPreset(ctrl),
                                        )
                                      : const SizedBox.shrink(),
                        ),
                      ),
                      _HeaderIconButton(
                        key: const Key('settings_button'),
                        semanticLabel: 'Calibration and settings',
                        icon: Icons.settings_outlined,
                        showBadge: ctrl.activeLensOffset.hasOffset,
                        onTap: () => showCalibrationSheet(context, ctrl),
                      ),
                    ],
                  ),
                ),
              ),

              // 5. Permission Denied Recovery Card (anchored in upper viewfinder
              // so InstrumentCard never overlaps its CTA buttons)
              if (ctrl.lifecycleState == CameraLifecycleState.permissionDenied)
                Positioned(
                  top: MediaQuery.paddingOf(context).top + 70,
                  left: 24,
                  right: 24,
                  child: Container(
                      padding: const EdgeInsets.all(CineSpacing.xl),
                      decoration: BoxDecoration(
                        color: CineColors.instrumentSurface,
                        borderRadius: BorderRadius.circular(CineRadii.instrumentCard),
                        border: Border.all(color: CineColors.hairline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.videocam_off_outlined,
                            size: 36,
                            color: CineColors.textPrimary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Camera Access Needed',
                            style: CineTypography.sheetTitle,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            ctrl.cameraError ??
                                'Allow camera access to read live Kelvin, tint, and exposure.',
                            textAlign: TextAlign.center,
                            style: CineTypography.caption,
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => ctrl.setDemoModeEnabled(true),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: CineColors.textPrimary,
                                    side: const BorderSide(
                                      color: CineColors.hairline,
                                    ),
                                  ),
                                  child: const Text('Demo Mode'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton(
                                  onPressed: ctrl.openSystemSettings,
                                  style: FilledButton.styleFrom(
                                    backgroundColor: CineColors.textPrimary,
                                    foregroundColor: CineColors.canvas,
                                  ),
                                  child: const Text('Settings'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                ),

              // 6. Subtle Shutter Flash Feedback
              IgnorePointer(
                child: AnimatedOpacity(
                  opacity: _shutterFlashVisible ? 0.24 : 0.0,
                  duration: CineMotion.resolve(context, CineMotion.press),
                  curve: CineMotion.easeOut,
                  child: const ColoredBox(color: CineColors.shutterFill),
                ),
              ),

              // 7. Floating Bottom Instrument Card (scoped 15 Hz telemetry rebuilds)
              Positioned(
                left: 18,
                right: 18,
                bottom: MediaQuery.paddingOf(context).bottom + 14,
                child: ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[
                    ctrl,
                    ctrl.telemetryRevision,
                  ]),
                  builder: (context, _) {
                    return InstrumentCard(
                      controller: ctrl,
                      onOpenHistory: () => showHistorySheet(context, ctrl),
                      onCaptureFlash: _triggerShutterFlash,
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _cycleDemoPreset(MeterController ctrl) {
    const presets = SimulatorSensor.presets;
    final idx = presets.indexWhere((p) => p.id == ctrl.activeDemoPreset.id);
    final next = presets[(idx + 1) % presets.length];
    ctrl.selectDemoPreset(next);
  }
}

class _ViewfinderLayer extends StatelessWidget {
  const _ViewfinderLayer({required this.controller});

  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    if (controller.isDemoMode) {
      final preset = controller.activeDemoPreset;
      return AnimatedContainer(
        duration: CineMotion.resolve(context, const Duration(milliseconds: 280)),
        curve: CineMotion.easeOut,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [preset.backdropTop, preset.backdropBottom],
          ),
        ),
        child: SafeArea(
          child: Align(
            alignment: const Alignment(0, -0.45),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.wb_incandescent_outlined,
                  size: 38,
                  color: CineColors.textPrimary.withValues(alpha: 0.45),
                ),
                const SizedBox(height: 8),
                Text(
                  preset.name,
                  style: CineTypography.sheetTitle.copyWith(
                    color: CineColors.textPrimary.withValues(alpha: 0.72),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  preset.subtitle,
                  style: CineTypography.caption.copyWith(
                    color: CineColors.textSecondary.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (controller.lifecycleState != CameraLifecycleState.live) {
      return const ColoredBox(color: CineColors.canvas);
    }

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return const UiKitView(
        viewType: CameraMeterChannel.viewType,
        creationParamsCodec: StandardMessageCodec(),
      );
    }

    if (defaultTargetPlatform == TargetPlatform.android) {
      return const AndroidView(
        viewType: CameraMeterChannel.viewType,
        creationParamsCodec: StandardMessageCodec(),
      );
    }

    return const ColoredBox(color: CineColors.canvas);
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    super.key,
    required this.semanticLabel,
    required this.icon,
    required this.onTap,
    this.showBadge = false,
  });

  final String semanticLabel;
  final IconData icon;
  final VoidCallback onTap;
  final bool showBadge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          width: CineSpacing.minTapTarget,
          height: CineSpacing.minTapTarget,
          child: Center(
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  size: 24,
                  color: CineColors.textPrimary,
                ),
                if (showBadge)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        color: CineColors.holdAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({
    required this.label,
    required this.color,
    required this.onTap,
  });

  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: CineColors.instrumentSurface,
          borderRadius: BorderRadius.circular(CineRadii.pill),
          border: Border.all(color: CineColors.hairline, width: 1),
        ),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: CineTypography.paramLabel.copyWith(color: color),
        ),
      ),
    );
  }
}

class _SpotReticle extends StatelessWidget {
  const _SpotReticle();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: CineColors.textPrimary, width: 1.5),
      ),
      child: Center(
        child: Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            shape: BoxShape.circle,
            color: CineColors.textPrimary,
          ),
        ),
      ),
    );
  }
}
