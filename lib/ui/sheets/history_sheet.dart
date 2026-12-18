import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:open_cine_meter/core/color_science/cct_calculator.dart';
import 'package:open_cine_meter/core/models/meter_models.dart';
import 'package:open_cine_meter/state/meter_controller.dart';
import 'package:open_cine_meter/theme/cine_tokens.dart';

Future<void> showHistorySheet(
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
    builder: (_) => _HistorySheetBody(controller: controller),
  );
}

class _HistorySheetBody extends StatelessWidget {
  const _HistorySheetBody({required this.controller});

  final MeterController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final shots = controller.history;
        return SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.78,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 10),
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: CineColors.hairline,
                    borderRadius: BorderRadius.circular(CineRadii.pill),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    CineSpacing.xl,
                    CineSpacing.md,
                    CineSpacing.md,
                    CineSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          'Shot History',
                          style: CineTypography.sheetTitle,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${shots.length}',
                        style: CineTypography.caption,
                      ),
                      const Spacer(),
                      if (shots.isNotEmpty)
                        TextButton(
                          onPressed: controller.clearAllHistory,
                          child: const Text(
                            'Clear all',
                            style: TextStyle(color: CineColors.holdAccent),
                          ),
                        ),
                    ],
                  ),
                ),
                Container(height: 1, color: CineColors.hairline),
                if (shots.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: CineSpacing.xl,
                      vertical: 48,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.camera_outlined,
                          size: 36,
                          color: CineColors.textMuted,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'No saved readings yet',
                          style: CineTypography.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        const Text(
                          'Tap the white shutter button to log a lighting setup with Kelvin, tint, and ND metadata.',
                          textAlign: TextAlign.center,
                          style: CineTypography.caption,
                        ),
                      ],
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.all(CineSpacing.lg),
                      itemCount: shots.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final shot = shots[index];
                        return _ShotTile(
                          shot: shot,
                          roundingStep: controller.calibration.kelvinRoundingStep,
                          onCompare: () {
                            controller.loadShotAsCompareRef(shot);
                            Navigator.of(context).pop();
                          },
                          onEditNote: () => _editNote(context, shot),
                          onCopyJson: () {
                            Clipboard.setData(
                              ClipboardData(text: shot.toPrettyJson()),
                            );
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                content: Text('Copied shot JSON to clipboard'),
                                duration: Duration(seconds: 2),
                              ),
                            );
                          },
                          onDelete: () => controller.deleteShot(shot.id),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _editNote(BuildContext context, ShotReading shot) async {
    final textController = TextEditingController(text: shot.note);
    final saved = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: CineColors.sheetSurface,
          title: const Text('Shot Note', style: CineTypography.sheetTitle),
          content: TextField(
            controller: textController,
            autofocus: true,
            style: CineTypography.body,
            decoration: const InputDecoration(
              hintText: 'e.g. North window key, 1/2 CTO fill',
              hintStyle: TextStyle(color: CineColors.textMuted),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(textController.text.trim()),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
    if (saved != null) {
      await controller.updateShotNote(shot.id, saved);
    }
  }
}

class _ShotTile extends StatelessWidget {
  const _ShotTile({
    required this.shot,
    required this.roundingStep,
    required this.onCompare,
    required this.onEditNote,
    required this.onCopyJson,
    required this.onDelete,
  });

  final ShotReading shot;
  final int roundingStep;
  final VoidCallback onCompare;
  final VoidCallback onEditNote;
  final VoidCallback onCopyJson;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final kText = CctCalculator.formatKelvin(
      shot.kelvin,
      roundingStep: roundingStep,
    );
    final tText = CctCalculator.formatTint(shot.tintScale);
    final hasThumb =
        shot.snapshotPath != null && File(shot.snapshotPath!).existsSync();

    return Container(
      padding: const EdgeInsets.all(CineSpacing.md),
      decoration: BoxDecoration(
        color: CineColors.traySurface,
        borderRadius: BorderRadius.circular(CineRadii.chip),
        border: Border.all(color: CineColors.hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (hasThumb) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(
                    File(shot.snapshotPath!),
                    width: 48,
                    height: 48,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          kText,
                          style: CineTypography.sheetTitle.copyWith(
                            fontSize: 22,
                            fontFeatures: CineTypography.tabular,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(tText, style: CineTypography.paramValue),
                        const Spacer(),
                        Text(
                          _formatTimestamp(shot.capturedAtIso),
                          style: CineTypography.caption,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${shot.ndLabel}  •  ${shot.fps.toStringAsFixed(2)} fps  •  ISO ${shot.iso}  •  T${shot.tStop.toStringAsFixed(1)}  •  ${shot.zoomFactor.toStringAsFixed(1)}x',
                      style: CineTypography.caption,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (shot.note.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              shot.note,
              style: CineTypography.body.copyWith(fontSize: 13),
            ),
          ],
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    _MiniAction(label: 'Compare', onTap: onCompare),
                    _MiniAction(
                      label: shot.note.isEmpty ? 'Add note' : 'Edit note',
                      onTap: onEditNote,
                    ),
                    _MiniAction(label: 'Copy JSON', onTap: onCopyJson),
                  ],
                ),
              ),
              IconButton(
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline,
                  size: 18,
                  color: CineColors.textSecondary,
                ),
                constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
                padding: EdgeInsets.zero,
                tooltip: 'Delete shot',
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(String iso) {
    final dt = DateTime.tryParse(iso)?.toLocal();
    if (dt == null) return '';
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }
}

class _MiniAction extends StatelessWidget {
  const _MiniAction({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: CineColors.activeSurface,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: CineColors.hairline, width: 1),
        ),
        child: Text(
          label,
          style: CineTypography.caption.copyWith(color: CineColors.textPrimary),
        ),
      ),
    );
  }
}
